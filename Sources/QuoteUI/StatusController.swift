import AppKit
import QuoteCore
import QuoteData
import SwiftUI

/// 菜单栏那一项，以及它下面的气泡和面板。
@MainActor
final class StatusController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let actions: PanelActions
    private let statusItem: NSStatusItem = {
        // 新图标默认排在最左边，刘海屏上容易被挤没。第一次运行时先占一个靠右的位置（紧挨系统图标），
        // 之后用户按住 ⌘ 拖动，系统会自己记住新位置
        let key = "NSStatusItem Preferred Position Item-0"
        if UserDefaults.standard.object(forKey: key) == nil { UserDefaults.standard.set(290.0, forKey: key) }
        return NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    }()
    private let ticker = TickerView()
    private var panel: FloatingPanel?
    private var bubble: FloatingPanel?
    private var toast: FloatingPanel?
    private var panelHeight: CGFloat = 520

    private var index = 0
    private var rotation: Timer?
    private var leaveTimer: Timer?
    private var hoverTimer: Timer?
    private var outsideSince: Date?
    private var clickMonitor: Any?
    private var isHovering = false
    private var isMenuOpen = false

    init(model: AppModel, actions: PanelActions) {
        self.model = model
        self.actions = actions
        super.init()
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.addSubview(ticker)
        button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        for (name, open) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isMenuOpen = open; self?.outsideSince = nil }
            }
        }
        applyPreferences()
    }

    // MARK: 菜单栏内容

    /// 样式、轮播间隔、快捷键、隐藏状态变了之后重新布置
    func applyPreferences() {
        guard let button = statusItem.button else { return }
        rotation?.invalidate()
        panel?.isCapturable = !model.saved.preferences.hidesFromCapture
        let hidden = model.isHidden || model.barItems.isEmpty
        ticker.isHidden = hidden
        button.image = hidden ? TickerImage.neutral : nil
        if hidden {
            statusItem.length = 28
            button.setAccessibilityLabel("工具")
            return
        }
        redraw()
        startRotation()
    }

    private func startRotation() {
        rotation?.invalidate(); rotation = nil
        let seconds = model.saved.preferences.rotateSeconds
        guard seconds > 0 else { return }
        let timer = Timer(timeInterval: Double(seconds), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rotate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        rotation = timer
    }

    private var current: Symbol? {
        let items = model.barItems
        return items.isEmpty ? nil : items[index % items.count].symbol
    }

    private func image() -> NSImage? {
        let items = model.barItems
        guard !items.isEmpty else { return nil }
        let item = items[index % items.count], loud = model.saved.preferences.isLoud
        let title = { [model] (item: WatchItem) in loud ? model.name(item.symbol) : item.alias }
        let width = TickerImage.width(titles: items.map(title), loud: loud)
        fitItem(width)
        return TickerImage.make(title: title(item), quote: model.quotes[item.symbol], series: model.minutes[item.symbol], loud: loud, width: width)
    }

    private func fitItem(_ width: CGFloat) {
        guard let button = statusItem.button, ticker.frame.width != width || statusItem.length != width else { return }
        statusItem.length = width // 系统自己会在两边留空
        ticker.frame = NSRect(x: 0, y: ((button.bounds.height - TickerImage.height) / 2).rounded(), width: width, height: TickerImage.height)
        ticker.autoresizingMask = [.minYMargin, .maxYMargin]
    }

    /// 行情来了，原地重画当前这一只
    func redraw() {
        guard !ticker.isHidden, let image = image() else { return }
        ticker.show(image)
        describe()
        ticker.alphaValue = model.isStale ? 0.45 : 1
    }

    private func describe() {
        guard let symbol = current, let quote = model.quotes[symbol] else { return }
        statusItem.button?.setAccessibilityLabel("\(model.name(symbol)) \(Format.fixed(quote.price, quote.digits)) \(Format.signed(quote.percent, 2, "%"))")
    }

    private func rotate() {
        // 鼠标停在上面、面板开着的时候不换，免得看着看着跳走
        guard !isHovering, !model.isPanelOpen else { return }
        turn(1)
    }

    /// 快捷键换上一只、下一只。是自己按的，所以悬浮和面板开着时也换；换完重新计时，免得马上又被轮播换走
    func step(_ offset: Int) {
        guard !model.isHidden else { return }
        turn(offset)
        startRotation()
        if bubble != nil, let symbol = current { bubble?.orderOut(nil); showBubble(symbol) }
    }

    private func turn(_ offset: Int) {
        let count = model.barItems.count
        guard count > 1 else { return }
        index = ((index + offset) % count + count) % count
        if let image = image() { ticker.slide(to: image, up: offset > 0) }
        describe()
    }

    // MARK: 鼠标

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true || model.isHidden { return showMenu() }
        model.isPanelOpen ? closePanel() : openPanel()
    }

    // 选择子必须写明：这个类不是 NSResponder，不写会变成 mouseEnteredWith:，系统就找不到它
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        isHovering = true
        // 停留 0.2 秒才弹，鼠标只是路过时不露出来
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hoverSettled() } }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    /// 等的这一会儿里可能已经点开了面板、菜单，或者按了隐藏
    private func hoverSettled() {
        guard isHovering, !isMenuOpen, !model.isHidden, !model.isPanelOpen, let symbol = current else { return }
        showBubble(symbol)
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        isHovering = false
        hoverTimer?.invalidate(); hoverTimer = nil
        bubble?.orderOut(nil)
        bubble = nil
    }

    private var anchor: NSRect {
        guard let button = statusItem.button, let window = button.window else { return .zero }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func showBubble(_ symbol: Symbol) {
        let view = BubbleView(model: model, symbol: symbol)
        let window = FloatingPanel(radius: 9, acceptsInput: false, content: view)
        window.isCapturable = !model.saved.preferences.hidesFromCapture
        window.place(under: anchor, size: NSHostingView(rootView: view).fittingSize, gap: 5)
        window.orderFrontRegardless()
        bubble = window
    }

    /// 系统通知用不了时的替代：菜单栏下面停 8 秒
    func showToast(_ text: String) {
        toast?.orderOut(nil)
        let view = Text(text).text(12.5, .medium).padding(.horizontal, 13).padding(.vertical, 8).background(Theme.panel).fixedSize()
        let window = FloatingPanel(radius: 9, acceptsInput: false, content: view)
        window.isCapturable = !model.saved.preferences.hidesFromCapture
        window.place(under: anchor, size: NSHostingView(rootView: view).fittingSize, gap: 5)
        window.orderFrontRegardless()
        toast = window
        Task { [weak self, weak window] in
            try? await Task.sleep(for: .seconds(8))
            window?.orderOut(nil)
            if self?.toast === window { self?.toast = nil }
        }
    }

    // MARK: 面板

    func openPanel() {
        guard !model.isHidden else { return }
        bubble?.orderOut(nil); bubble = nil
        let window = panel ?? makePanel()
        panel = window
        window.isCapturable = !model.saved.preferences.hidesFromCapture
        model.prepareToOpen()
        model.isPanelOpen = true
        window.place(under: anchor, size: NSSize(width: Theme.width, height: panelHeight), gap: 5)
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; window.animator().alphaValue = 1 }
        actions.refresh()
        outsideSince = nil
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { if self?.model.isPinned == false { self?.closePanel() } }
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkMouse() } }
        RunLoop.main.add(timer, forMode: .common)
        leaveTimer = timer
    }

    func closePanel() {
        guard model.isPanelOpen else { return }
        model.isPanelOpen = false
        leaveTimer?.invalidate(); leaveTimer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel?.orderOut(nil)
        model.resetAfterClose()
    }

    private func makePanel() -> FloatingPanel {
        let view = PanelView(model: model, actions: actions) { [weak self] height in self?.resize(height) }
        let window = FloatingPanel(radius: 18, acceptsInput: true, content: view)
        window.cancel = { [weak self] in
            guard let self else { return }
            // Esc 先退回列表，再按一次才收起
            if model.route != .list { model.route = .list } else { closePanel() }
        }
        return window
    }

    private func resize(_ height: CGFloat) {
        guard height > 0, height != panelHeight else { return }
        panelHeight = height
        guard model.isPanelOpen, let panel else { return }
        panel.place(under: anchor, size: NSSize(width: Theme.width, height: height), gap: 5)
    }

    /// 鼠标离开面板约 1 秒就收起。钉住、正在输入、右键菜单开着时不收。
    private func checkMouse() {
        guard let panel, !model.isPinned, !model.isEditing, !isMenuOpen else { outsideSince = nil; return }
        let mouse = NSEvent.mouseLocation
        // 图标和面板之间的缝也算在里面
        let safe = panel.frame.insetBy(dx: -6, dy: -6).contains(mouse) || anchor.insetBy(dx: -2, dy: -8).contains(mouse)
        if safe { outsideSince = nil; return }
        let since = outsideSince ?? Date()
        outsideSince = since
        if Date().timeIntervalSince(since) >= 1 { closePanel() }
    }

    // MARK: 隐藏和菜单

    func toggleHidden() {
        model.isHidden.toggle()
        if model.isHidden {
            model.isPinned = false
            closePanel()
            bubble?.orderOut(nil); bubble = nil
            toast?.orderOut(nil); toast = nil
        }
        applyPreferences()
    }

    private func showMenu() {
        closePanel()
        bubble?.orderOut(nil); bubble = nil
        let menu = NSMenu(), options = model.saved.preferences
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add((model.isHidden ? "恢复显示" : "隐藏") + "　" + options.hotKey.label, #selector(menuHide))
        if !model.isHidden {
            add(options.isLoud ? "隐蔽样式" : "正常样式", #selector(menuStyle))
            add("设置", #selector(menuSettings))
        }
        menu.addItem(.separator())
        add("退出", #selector(menuQuit))
        // 交给系统弹。自己算坐标会忽高忽低，顶到菜单栏时第一项还会被折成滚动箭头
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    /// 用完就摘掉，不然左键点击也会弹菜单，打不开面板
    func menuDidClose(_ menu: NSMenu) { statusItem.menu = nil }

    @objc private func menuHide() { toggleHidden() }
    @objc private func menuStyle() { model.update { $0.preferences.isLoud.toggle() } }
    @objc private func menuSettings() { model.route = .settings; openPanel() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
