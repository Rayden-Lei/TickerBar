import AppKit
import Carbon.HIToolbox
import QuoteData

extension HotKey {
    /// 至少带一个 ⌃ ⌥ ⌘，否则会抢走正常打字
    init?(event: NSEvent) {
        let flags = event.modifierFlags, parts: [(NSEvent.ModifierFlags, Int, String)] = [
            (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
        ]
        let used = parts.filter { flags.contains($0.0) }
        guard !flags.isDisjoint(with: [.control, .option, .command]), let key = Self.keyName(event) else { return nil }
        self.init(code: UInt32(event.keyCode), modifiers: UInt32(used.map(\.1).reduce(0, |)), label: used.map(\.2).joined() + key)
    }

    /// 方向键、F1 这些没有对应的字，直接显示会是乱码
    private static func keyName(_ event: NSEvent) -> String? {
        let names = [
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Space: "空格", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        ]
        if let name = names[Int(event.keyCode)] { return name }
        guard let text = event.charactersIgnoringModifiers?.uppercased(), let first = text.unicodeScalars.first else { return nil }
        if (NSF1FunctionKey...NSF35FunctionKey).contains(Int(first.value)) { return "F\(Int(first.value) - NSF1FunctionKey + 1)" }
        return text
    }
}

/// 全局快捷键。用系统的热键接口，不需要辅助功能权限。
@MainActor
final class HotKeyCenter {
    private var active: [HotKeyAction: (key: HotKey, reference: EventHotKeyRef)] = [:]
    private var handler: EventHandlerRef?
    static var pressed: (HotKeyAction) -> Void = { _ in }

    /// 换成新的组合，返回没换成的原因。没换成就还用原来的。
    /// 别的程序也登记了同一组键时系统不会报错，按下去两边都会响应，这里查不出来。
    func register(_ key: HotKey, for action: HotKeyAction) -> String? {
        if active.contains(where: { $0.key != action && $0.value.key.matches(key) }) { return "\(key.label) 已经用了" }
        let previous = active[action]
        if let previous, previous.key.matches(key) { return nil }
        installHandler()
        guard let reference = add(key, action) else { return "\(key.label) 用不了" }
        if let previous { UnregisterEventHotKey(previous.reference) }
        active[action] = (key, reference)
        return nil
    }

    private func add(_ key: HotKey, _ action: HotKeyAction) -> EventHotKeyRef? {
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x544B4252), id: action.rawValue)
        return RegisterEventHotKey(key.code, key.modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr ? reference : nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let action = HotKeyAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { HotKeyCenter.pressed(action) }
            return noErr
        }, 1, &kind, nil, &handler)
    }
}
