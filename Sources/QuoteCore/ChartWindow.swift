/// 图上横着看哪一段。单位是根（日 K）或分钟（分时）。
/// 记的是右边藏了多少，不记起点：盘中多出一根新 K 线时，最新的那根仍然贴着右边。
public struct ChartWindow: Sendable, Equatable {
    /// 图上放得下多少
    public private(set) var count: Double
    /// 右边没露出来的
    public private(set) var hidden = 0.0
    private let normal: Double
    private let limits: ClosedRange<Double>

    /// 分时，平时是一整天
    public static func minute(_ market: Market) -> ChartWindow {
        let day = Double(market.clock.dayMinutes)
        return ChartWindow(normal: day, limits: 30...day)
    }
    /// 平时 60 天，最多约一年
    public static let day = ChartWindow(normal: 60, limits: 20...240)

    init(normal: Double, limits: ClosedRange<Double>) {
        count = normal; self.normal = normal; self.limits = limits
    }

    public var isNormal: Bool { count == normal && hidden == 0 }

    /// 图最左边对应第几根。数据不够铺满时从 0 开始，右边留空。
    public func start(total: Int) -> Double { max(0, Double(total) - hidden - count) }

    /// 露出来的下标，两头只露一半的也算
    public func visible(total: Int) -> Range<Int> {
        let start = start(total: total), low = min(total, Int(start.rounded(.down)))
        return low..<max(low, min(total, Int((start + count).rounded(.up))))
    }

    /// - factor: 大于 1 拉长，小于 1 缩短
    /// - fraction: 哪个位置不动，0 是最左边，1 是最右边
    public mutating func zoom(by factor: Double, at fraction: Double, total: Int) {
        guard factor > 0, factor.isFinite else { return }
        let all = Double(total), anchor = start(total: total) + fraction * count
        // 数据本来就不满一屏时，再缩短只会多出空白
        count = min(max(count / factor, limits.lowerBound), min(limits.upperBound, max(normal, all)))
        hidden = clamp(all - anchor - (1 - fraction) * count, all)
    }

    /// 正数往以前看
    public mutating func pan(by units: Double, total: Int) { hidden = clamp(hidden + units, Double(total)) }

    public mutating func reset() { count = normal; hidden = 0 }

    /// 长短不变，回到最新
    public mutating func showLatest() { hidden = 0 }

    private func clamp(_ value: Double, _ all: Double) -> Double { min(max(0, value), max(0, all - count)) }
}
