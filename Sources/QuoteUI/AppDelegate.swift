import AppKit
import Observation
import QuoteCore
import QuoteData
import ServiceManagement

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
    private lazy var refresher = Refresher(model: model)
    private let notifier = Notifier()
    private let hotKeys = HotKeyCenter()
    private var status: StatusController?
    /// 设了急涨跌提醒的那几只，最近几分钟的价格
    private var trails: [Symbol: PriceTrail] = [:]

    public init(store: StateStore = StateStore()) { model = AppModel(store: store) }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // 重复打开时只留先开的那个，免得菜单栏上出现两份、提醒响两次
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = Self.editMenu()

        var actions = PanelActions()
        actions.refresh = { [weak self] in self?.refresher.wake() }
        actions.search = { [weak self] text in await self?.refresher.search(text) ?? .success([]) }
        actions.setHotKey = { [weak self] key, action in self?.hotKeys.register(key, for: action) }
        actions.testAlert = { [weak self] in self?.testAlert() }
        actions.askToNotify = { [weak self] in self?.notifier.askPermission() }
        actions.launchesAtLogin = { SMAppService.mainApp.status == .enabled }
        actions.setLaunchAtLogin = { on in
            do {
                try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                return SMAppService.mainApp.status == .requiresApproval ? "要去系统设置的登录项里允许" : nil
            } catch { return "没设上：\(error.localizedDescription)" }
        }

        let status = StatusController(model: model, actions: actions)
        self.status = status
        notifier.prepare()
        notifier.fallback = { [weak status] in status?.showToast($0) }
        HotKeyCenter.pressed = { [weak self] in self?.hotKeyPressed($0) }
        for action in HotKeyAction.allCases {
            if let problem = hotKeys.register(model.saved.preferences[keyPath: action.path], for: action) { model.notice = problem }
        }

        refresher.onQuotes = { [weak self] in self?.quotesArrived() }
        refresher.start()
        watchPreferences()
        watchDrawing()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresher.wake() }
        }
    }

    private func hotKeyPressed(_ action: HotKeyAction) {
        // 正在录新的组合键：已经登记过的组合会被系统截走，录制那边收不到，要转交过去
        if let recorder = model.recorder { return recorder(model.saved.preferences[keyPath: action.path]) }
        switch action {
        case .hide: status?.toggleHidden()
        case .previous: status?.step(-1)
        case .next: status?.step(1)
        }
    }

    private func quotesArrived() {
        let now = Date()
        for symbol in Set(model.saved.alerts.filter { $0.isOn && $0.kind == .swing }.map(\.symbol)) {
            if let quote = model.quotes[symbol] { trails[symbol, default: PriceTrail()].add(quote, at: now) }
        }
        let due = model.saved.alerts.compactMap { alert -> (alert: PriceAlert, quote: Quote, swing: Double?)? in
            let swing = alert.kind == .swing ? trails[alert.symbol]?.swing(since: alert.firedAt, now: now) : nil
            guard let quote = model.quotes[alert.symbol], alert.shouldFire(quote: quote, swing: swing, now: now) else { return nil }
            return (alert, quote, swing)
        }
        guard !due.isEmpty else { return }
        // 先记下已经响过再发，免得存盘失败时每 3 秒响一次
        model.update { state in
            for item in due {
                guard let index = state.alerts.firstIndex(where: { $0.id == item.alert.id }) else { continue }
                state.alerts[index].markFired(quote: item.quote, swing: item.swing, now: now)
            }
        }
        for item in due { send(item.quote, item.alert.message(quote: item.quote, swing: item.swing)) }
    }

    /// 通知里默认只写代号，不写股票名
    private func send(_ quote: Quote, _ text: String) {
        let symbol = quote.symbol, name = model.saved.preferences.isLoud ? model.name(symbol) : model.item(symbol)?.alias ?? symbol.code
        notifier.send(title: "\(name) \(Format.fixed(quote.price, quote.digits))", body: text)
    }

    private func testAlert() {
        guard let symbol = model.barItems.first?.symbol, let quote = model.quotes[symbol] else { return notifier.send(title: "测试", body: "提醒能用") }
        send(quote, PriceAlert(symbol: symbol, kind: .rise, price: quote.price).message(quote: quote))
    }

    /// 样式、轮播或菜单栏项目变了，重新布置菜单栏
    private func watchPreferences() {
        withObservationTracking {
            _ = (model.saved.preferences, model.saved.watch)
        } onChange: { [weak self] in
            Task { @MainActor in self?.status?.applyPreferences(); self?.refresher.wake(); self?.watchPreferences() }
        }
    }

    /// 报价、分时变了就重画菜单栏
    private func watchDrawing() {
        withObservationTracking {
            _ = (model.quotes, model.minutes, model.isStale)
        } onChange: { [weak self] in
            Task { @MainActor in self?.status?.redraw(); self?.watchDrawing() }
        }
    }

    /// 没有 Dock 图标的程序也要有编辑菜单，输入框里的复制粘贴快捷键才能用
    private static func editMenu() -> NSMenu {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "编辑")
        for (title, action, key) in [("剪切", #selector(NSText.cut(_:)), "x"), ("拷贝", #selector(NSText.copy(_:)), "c"), ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        item.submenu = edit
        main.addItem(item)
        return main
    }
}
