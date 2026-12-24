import AppKit
import SwiftUI

/// 颜色和样稿一致。红绿压暗过，红涨绿跌，两色色弱也能分清。
enum Theme {
    static let ink = pair(0x1f1e1b, 0xf1f1f3)
    static let ink2 = pair(0x5f5e59, 0xadafb6)
    static let ink3 = pair(0x706e68, 0x92949c)
    static let line = pair(0x1f1e1b, 0xffffff, 0.10, 0.10)
    static let fill = pair(0x1f1e1b, 0xffffff, 0.055, 0.07)
    static let fill2 = pair(0x1f1e1b, 0xffffff, 0.10, 0.13)
    static let key = pair(0xffffff, 0xffffff, 1, 0.16)
    static let up = pair(0xc4362b, 0xf0665a)
    static let down = pair(0x007a64, 0x2aa693)
    static let average = pair(0xa96d17, 0xc98a2b)
    static let blue = pair(0x2f6fde, 0x5b8def)
    static let violet = pair(0x8b4fc0, 0xb58ae6)
    /// 日 K 均线依次用的颜色
    static let dayLines = [average, blue, ink3, violet]
    static let panel = pair(0xfbfaf8, 0x1d1e22, 0.80, 0.78)
    static let width: CGFloat = 336

    static func trend(_ value: Double) -> Color { value > 0 ? up : value < 0 ? down : ink2 }
    static func trend(_ value: Decimal) -> Color { trend(value.double) }

    private static func pair(_ light: UInt32, _ dark: UInt32, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

extension View {
    func text(_ size: CGFloat, _ weight: Font.Weight = .regular, _ color: Color = Theme.ink) -> some View {
        font(.system(size: size, weight: weight)).monospacedDigit().foregroundStyle(color)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// 鼠标移上去垫一层底色。用在按钮外面时，按钮的 label 里要自己写 `.contentShape`，
/// 不然空白处只变色、点了没反应
struct HoverFill: ViewModifier {
    var radius: CGFloat
    var active = false
    @Local private var hovering = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(hovering ? Theme.fill2.opacity(0.8) : active ? Theme.fill : .clear))
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct IconButton: View {
    let icon: String, label: String
    var active = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12.5, weight: .regular)).foregroundStyle(active ? Theme.ink : Theme.ink2).frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(HoverFill(radius: 8, active: active)).help(label).accessibilityLabel(label)
    }
}

struct Segmented<Value: Hashable>: View {
    let items: [(Value, String)]
    let selection: Value
    var inset: CGFloat = 13
    let choose: (Value) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { value, title in
                let on = value == selection
                Button { choose(value) } label: {
                    Text(title).text(12.5, on ? .semibold : .regular, on ? Theme.ink : Theme.ink2)
                        .padding(.horizontal, inset).padding(.vertical, 3.5)
                        .background { if on { RoundedRectangle(cornerRadius: 7).fill(Theme.key).shadow(color: .black.opacity(0.10), radius: 1, y: 1) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(RoundedRectangle(cornerRadius: 9).fill(Theme.fill))
    }
}

struct Pill: View {
    let title: String
    var isMain = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(isMain ? ButtonInk.inverse : Theme.ink)
                .padding(.horizontal, 11).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8).fill(isMain ? Theme.ink : Theme.fill2))
        }.buttonStyle(.plain)
    }
}

enum ButtonInk {
    /// 深色按钮上的字：浅色模式白字，深色模式黑字
    static let inverse = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : .white })
}

/// 小开关。系统开关在没激活的窗口里会变灰，看不出开没开，所以自己画
struct Switch: View {
    let label: String
    let isOn: Bool
    let change: (Bool) -> Void
    var body: some View {
        Button { change(!isOn) } label: {
            Capsule().fill(isOn ? Theme.ink2 : Theme.fill2).frame(width: 30, height: 18)
                .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1, y: 1).padding(2) }
                .animation(.easeOut(duration: 0.18), value: isOn)
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(isOn ? "开" : "关")
    }
}

/// 全选光标所在的输入框
@MainActor func selectFocusedText() {
    Task {
        // 鼠标松开时系统会重新放光标，要等松开之后再全选
        while NSEvent.pressedMouseButtons != 0 { try? await Task.sleep(for: .milliseconds(15)) }
        try? await Task.sleep(for: .milliseconds(30))
        NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
    }
}

/// 输入框。`submit` 是按回车
struct Field: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    var submit: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !title.isEmpty { Text(title).text(12, .regular, Theme.ink3) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.ink3))
                .textFieldStyle(.plain).text(13).onSubmit(submit)
                .padding(.horizontal, 9).padding(.vertical, 5.5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
                .accessibilityLabel(title.isEmpty ? prompt : title)
        }
    }
}
