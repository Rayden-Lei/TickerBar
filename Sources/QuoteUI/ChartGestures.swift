import AppKit
import SwiftUI

/// 图上的手势：滚轮上下或双指捏合是拉长缩短，左右滑或按住拖是看前后，双击还原。
/// 用在和面板一样宽的图上，所以窗口里的横坐标就是图里的横坐标。
struct ChartGestures: ViewModifier {
    /// 鼠标在图上的横坐标
    @Binding var cursor: CGFloat?
    /// 倍数，以及鼠标在图宽的几分之几
    let zoom: (Double, Double) -> Void
    /// 往右移了图宽的几分之几
    let pan: (Double) -> Void
    let reset: () -> Void
    @Local private var monitor: Any? = nil
    @Local private var swipe = Swipe()

    /// 一次滑动只认一个方向，免得斜着滑时又缩放又移动
    private final class Swipe { var isSideways: Bool? }

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: reset)
            .onContinuousHover { phase in
                if case .active(let spot) = phase, spot.x < ChartLayout.left + ChartLayout.width + 6 { cursor = spot.x } else { cursor = nil }
            }
            // SwiftUI 在 macOS 上收不到滚轮，只能这样接
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .leftMouseDragged]) { handle($0) ? nil : $0 }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }

    /// 返回 true 表示已经处理，不再往下传
    private func handle(_ event: NSEvent) -> Bool {
        guard let cursor, event.window is FloatingPanel else { return false }
        let fraction = min(1, max(0, (cursor - ChartLayout.left) / ChartLayout.width))
        switch event.type {
        case .magnify: zoom(1 + event.magnification, fraction)
        case .leftMouseDragged:
            pan(event.deltaX / ChartLayout.width)
            self.cursor = event.locationInWindow.x
        default:
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY
            if event.phase == .began || event.phase == .mayBegin || event.phase.isEmpty && event.momentumPhase.isEmpty { swipe.isSideways = nil }
            if swipe.isSideways == nil, x != 0 || y != 0 { swipe.isSideways = abs(x) > abs(y) }
            if swipe.isSideways == true {
                pan(x * (event.hasPreciseScrollingDeltas ? 1 : 10) / ChartLayout.width)
            } else if event.momentumPhase.isEmpty { // 松手后的惯性不算，不然会缩过头
                zoom(exp(event.hasPreciseScrollingDeltas ? y * 0.01 : min(4, max(-4, y)) * 0.12), fraction)
            }
        }
        return true
    }
}
