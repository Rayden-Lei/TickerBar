import AppKit
import SwiftUI

/// 菜单栏下面的浮动窗口：不出现在 Dock，不抢走当前程序的焦点，但能接收键盘输入。
final class FloatingPanel: NSPanel {
    private let allowsKey: Bool
    var cancel: () -> Void = {}

    init(radius: CGFloat, acceptsInput: Bool, content: some View) {
        allowsKey = acceptsInput
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = !acceptsInput
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.mask(radius)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.cornerRadius = radius
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        glass.addSubview(host)
        contentView = glass
    }

    /// 截屏和共享屏幕时拍不拍得到。菜单栏上那一项不受它控制
    var isCapturable: Bool {
        get { sharingType != .none }
        set { sharingType = newValue ? .readOnly : .none }
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    // MARK: 输入框之间用 Tab 切换

    /// 面板里能打字的格子，从上到下、从左到右
    var textFields: [(field: NSTextField, frame: NSRect)] {
        func find(_ view: NSView) -> [NSTextField] { ((view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + view.subviews.flatMap(find) }
        // 窗口坐标越往下越小；同一行的高低可能差一两个点
        return (contentView.map(find) ?? []).map { ($0, $0.convert($0.bounds, to: nil)) }
            .sorted { abs($0.frame.midY - $1.frame.midY) > 8 ? $0.frame.midY > $1.frame.midY : $0.frame.minX < $1.frame.minX }
    }

    /// 这种不激活程序的面板里，SwiftUI 会截走 Tab 却不往下走，所以在它之前自己跳到下一格。Shift-Tab 往回。
    override func sendEvent(_ event: NSEvent) {
        let isTab = event.type == .keyDown && event.keyCode == 48 && event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        // 输入法正在选字时，Tab 归输入法
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if isTab, !isComposing, moveFocus(by: event.modifierFlags.contains(.shift) ? -1 : 1) { return }
        super.sendEvent(event)
    }

    private func moveFocus(by step: Int) -> Bool {
        let fields = textFields.map(\.field)
        guard let now = fields.firstIndex(where: { $0.currentEditor() != nil }) else { return false }
        return makeFirstResponder(fields[(now + step + fields.count) % fields.count])
    }

    override func cancelOperation(_ sender: Any?) { cancel() }

    private static func mask(_ radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// 顶边固定在菜单栏下面，左右居中对齐图标，超出屏幕就往里挪
    func place(under anchor: NSRect, size: NSSize, gap: CGFloat) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) }) ?? NSScreen.main else { return }
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
        setFrame(NSRect(x: x.rounded(), y: (anchor.minY - gap - size.height).rounded(), width: size.width, height: size.height), display: true)
        invalidateShadow()
    }
}
