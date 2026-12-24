import AppKit
import QuoteCore
import QuoteData
import SwiftUI

struct SettingsPage: View {
    @Bindable var model: AppModel
    let actions: PanelActions
    /// 正在给哪一项录新的组合键
    @Local private var recording: HotKeyAction? = nil
    @Local private var monitor: Any? = nil
    @Local private var launches = false
    @Local private var problem = ""
    @Local private var rates = ["", "", ""]
    @Local private var days = ["", "", "", ""]
    /// 光标在第几个均线格子里
    @FocusState private var focusedDay: Int?

    var body: some View {
        let options = model.saved.preferences
        VStack(spacing: 0) {
            PageHeader(title: "设置", back: { model.route = .list }) { EmptyView() }
            VStack(spacing: 11) {
                line("样式") { Segmented(items: [(false, "隐蔽"), (true, "正常")], selection: options.isLoud) { on in model.update { $0.preferences.isLoud = on } } }
                line("轮播") { Segmented(items: [0, 3, 5, 10].map { ($0, $0 == 0 ? "关" : "\($0) 秒") }, selection: options.rotateSeconds) { value in model.update { $0.preferences.rotateSeconds = value } } }
                line("上一只 / 下一只") { keyPill(.previous, "上一只"); keyPill(.next, "下一只") }
                line("一键隐藏") { keyPill(.hide, "一键隐藏") }
                line("日 K 均线") { averages }
                line("开机启动") {
                    Switch(label: "开机启动", isOn: launches) { on in problem = actions.setLaunchAtLogin(on) ?? ""; launches = actions.launchesAtLogin() }
                }
                line("截屏拍不到") { Switch(label: "截屏拍不到", isOn: options.hidesFromCapture) { on in model.update { $0.preferences.hidesFromCapture = on } } }
                line("提醒") { Pill(title: "试一下", action: actions.testAlert) }
                Hairline()
                HStack(spacing: 9) { rate(0, "股票 万分之"); rate(1, "基金 万分之"); rate(2, "最低（元）") }
                if !problem.isEmpty { Text(problem).text(12, .regular, Theme.up).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
        }
        .onAppear {
            launches = actions.launchesAtLogin()
            days = (0..<4).map { $0 < options.dayLines.count ? "\(options.dayLines[$0])" : "" }
            let saved = options.rates
            rates = [saved.stock * 10000, saved.fund * 10000, saved.minimum].map { "\($0)" }
        }
        .onDisappear { stop() }
    }

    private func line(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title).text(13).fixedSize()
            Spacer(minLength: 8)
            content()
        }
    }

    private func keyPill(_ action: HotKeyAction, _ name: String) -> some View {
        let isOn = recording == action
        return Pill(title: isOn ? "按新的组合键" : model.saved.preferences[keyPath: action.path].label) { isOn ? stop() : record(action) }.accessibilityLabel(name)
    }

    /// 四个格子，空着就是不画。填错的变红、不保存，图上还是原来的。
    /// 不在这里截断输入：截断只改得了存的值，格子里显示的还是原样，两边会对不上
    private var averages: some View {
        HStack(spacing: 5) {
            ForEach(0..<4, id: \.self) { index in
                let isWrong = Preferences.dayLines(from: [days[index]]) == nil
                TextField("", text: Binding(get: { days[index] }, set: { days[index] = $0.trimmingCharacters(in: .whitespaces); saveDays() }), prompt: Text("—").foregroundStyle(Theme.ink3))
                    .textFieldStyle(.plain).text(12.5, .regular, isWrong ? Theme.up : Theme.ink)
                    .multilineTextAlignment(.center).frame(width: 40, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.fill))
                    .overlay(alignment: .bottom) { Capsule().fill(Theme.dayLines[index]).frame(width: 16, height: 2).padding(.bottom, 2) }
                    .focused($focusedDay, equals: index).accessibilityLabel("第 \(index + 1) 条均线天数")
            }
        }
        // 点进格子就全选，直接打新数字；不然光标落在数字中间，退格只删一位
        .onChange(of: focusedDay) { _, now in
            if now != nil { selectFocusedText() }
        }
    }

    private func saveDays() {
        guard let lines = Preferences.dayLines(from: days) else { return }
        model.update { $0.preferences.dayLines = lines }
    }

    private func rate(_ index: Int, _ title: String) -> some View {
        Field(title: title, text: Binding(get: { rates[index] }, set: { rates[index] = $0; saveRates() }))
    }

    private func saveRates() {
        let values = rates.compactMap { Decimal(plain: $0) }
        guard values.count == 3, values.allSatisfy({ $0 >= 0 && $0 <= 100 }) else { problem = "佣金要填数字"; return }
        problem = ""
        model.update { $0.preferences.rates.stock = values[0] / 10000; $0.preferences.rates.fund = values[1] / 10000; $0.preferences.rates.minimum = values[2] }
    }

    private func record(_ action: HotKeyAction) {
        stop()
        recording = action; problem = ""
        model.recorder = { accept($0, for: action) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil } // Esc
            guard let key = HotKey(event: event) else { problem = "要带上 ⌃ ⌥ 或 ⌘"; return nil }
            accept(key, for: action)
            return nil
        }
    }

    private func accept(_ key: HotKey, for action: HotKeyAction) {
        problem = actions.setHotKey(key, action) ?? ""
        if problem.isEmpty { model.update { $0.preferences[keyPath: action.path] = key } }
        stop()
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = nil; model.recorder = nil
    }
}
