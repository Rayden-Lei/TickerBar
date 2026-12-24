import QuoteCore
import SwiftUI

/// 分时线共用的坐标：横轴默认一整天，纵轴撑满，昨收线一定在范围里。
/// 拉长时纵轴不变，左右移动时线不会上下跳。
struct MinuteScale {
    let size: CGSize, pad: CGFloat, low: Double, high: Double
    private let start: Double, count: Double

    init(_ series: MinuteSeries?, prevClose: Double, size: CGSize, pad: CGFloat, market: Market, window: ChartWindow? = nil) {
        let window = window ?? .minute(market)
        start = window.start(total: market.clock.dayMinutes); count = window.count
        let prices = (series?.points.map(\.price) ?? []) + [prevClose]
        low = prices.min()!; high = prices.max()!
        self.size = size; self.pad = pad
    }

    func x(_ minute: Int) -> CGFloat { (Double(minute) - start) / count * size.width }
    func y(_ price: Double) -> CGFloat {
        guard high > low else { return size.height / 2 }
        return pad + (high - price) / (high - low) * (size.height - pad * 2)
    }

    func path(_ points: [MinutePoint], _ value: (Int) -> Double) -> Path {
        Path { path in
            for (index, point) in points.enumerated() {
                let spot = CGPoint(x: x(point.minute), y: y(value(index)))
                index == 0 ? path.move(to: spot) : path.addLine(to: spot)
            }
        }
    }
}

extension GraphicsContext {
    /// 昨收以上画涨色，以下画跌色，中间垫一层淡淡的底
    func drawTrend(_ series: MinuteSeries, prevClose: Double, scale: MinuteScale, width: CGFloat, wash: Double, baseline: Double) {
        guard let last = series.points.last, let first = series.points.first else { return }
        let base = scale.y(prevClose), line = scale.path(series.points) { series.points[$0].price }
        var area = line
        area.addLine(to: CGPoint(x: scale.x(last.minute), y: base))
        area.addLine(to: CGPoint(x: scale.x(first.minute), y: base))
        area.closeSubpath()
        for (rect, color) in [(CGRect(x: -2, y: -4, width: scale.size.width + 4, height: base + 4), Theme.up),
                              (CGRect(x: -2, y: base, width: scale.size.width + 4, height: scale.size.height - base + 4), Theme.down)] {
            drawLayer { layer in
                layer.clip(to: Path(rect))
                layer.fill(area, with: .color(color.opacity(wash)))
                layer.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
        var rule = Path()
        rule.move(to: CGPoint(x: 0, y: base)); rule.addLine(to: CGPoint(x: scale.size.width, y: base))
        stroke(rule, with: .color(Theme.ink3.opacity(baseline)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
    }

    /// 零轴写 0，最高最低写涨跌幅；离零轴太近的不写，免得叠在一起
    func drawPercentAxis(_ scale: MinuteScale, prevClose: Double, size: CGFloat, at x: CGFloat, anchor: UnitPoint) {
        guard prevClose > 0 else { return }
        for value in [prevClose, scale.high, scale.low] where value == prevClose || abs(scale.y(value) - scale.y(prevClose)) >= size + 1 {
            let text = value == prevClose ? "0" : Format.signed((value / prevClose - 1) * 100, 1, "%")
            draw(Text(text).font(.system(size: size)).monospacedDigit().foregroundStyle(Theme.ink3), at: CGPoint(x: x, y: scale.y(value)), anchor: anchor)
        }
    }

    func label(_ text: String, at point: CGPoint, anchor: UnitPoint) {
        draw(Text(text).font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.ink3), at: point, anchor: anchor)
    }
}

/// 列表里的小走势
struct TrendChart: View {
    let series: MinuteSeries?
    let prevClose: Double
    let market: Market
    var pad: CGFloat = 3, width: CGFloat = 1.5
    var body: some View {
        Canvas { context, size in
            guard let series else { return }
            context.drawTrend(series, prevClose: prevClose, scale: MinuteScale(series, prevClose: prevClose, size: size, pad: pad, market: market), width: width, wash: 0.11, baseline: 0.5)
        }.accessibilityHidden(true)
    }
}

/// 一根量柱，高度严格按比例。曾经把特别大的几根截顶，结果其余的显得高好几倍，和同花顺对不上
func drawVolumeLine(_ context: GraphicsContext, x: CGFloat, bottom: CGFloat, height: CGFloat, ratio: Double, width: CGFloat, color: Color) {
    guard ratio > 0 else { return }
    let tall = max(0.5, height * ratio)
    context.fill(Path(CGRect(x: x, y: bottom - tall, width: width, height: tall)), with: .color(color))
}

/// 量柱画满对应多少量，就是当天最大的一根。
/// 港美股例外：收盘竞价全算在最后一分钟，常常占全天两三成，按它画别的就全看不见了，所以不算它，它自己画到顶为止。
func volumePeak(_ bars: [VolumeBar], _ market: Market) -> Double {
    let isClosing = { (bar: VolumeBar) in market != .mainland && bar.minute == market.clock.dayMinutes }
    let peak = bars.filter { !isClosing($0) }.map(\.volume).max() ?? bars.map(\.volume).max() ?? 0
    return max(peak, 1)
}

/// 悬浮气泡里的量价小图：上面价格线、均价线和昨收零轴，右边标涨跌幅；下面每分钟一根量
struct PriceVolumeChart: View {
    let series: MinuteSeries
    let quote: Quote
    private static let plot: CGFloat = 160, axis: CGFloat = 40, price: CGFloat = 54, volume: CGFloat = 24
    static let size = CGSize(width: plot + axis, height: price + 6 + volume)

    var body: some View {
        Canvas { context, size in
            let prev = quote.prevClose.double, points = series.points
            let scale = MinuteScale(series, prevClose: prev, size: CGSize(width: Self.plot, height: Self.price), pad: 5, market: quote.symbol.market)
            context.drawTrend(series, prevClose: prev, scale: scale, width: 1, wash: 0.09, baseline: 0.75)
            // 指数的额除以量不是点位，没有均价线
            if !quote.symbol.isIndex {
                let averages = series.averages
                context.stroke(scale.path(points) { min(scale.high, max(scale.low, averages[$0])) }, with: .color(Theme.average), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
            if let last = points.last {
                context.fill(Path(ellipseIn: CGRect(x: scale.x(last.minute) - 1.8, y: scale.y(last.price) - 1.8, width: 3.6, height: 3.6)), with: .color(Theme.trend(quote.percent)))
            }
            context.drawPercentAxis(scale, prevClose: prev, size: 10, at: Self.size.width, anchor: .trailing)

            let open = quote.open > 0 ? quote.open.double : prev, bars = series.volumeBars(open: open), peak = volumePeak(bars, quote.symbol.market)
            for bar in bars {
                let tint = bar.rising > 0 ? Theme.up.opacity(0.9) : bar.rising < 0 ? Theme.down.opacity(0.9) : Theme.ink3.opacity(0.5)
                drawVolumeLine(context, x: scale.x(bar.minute) - 0.25, bottom: size.height, height: Self.volume, ratio: min(1, bar.volume / peak), width: 0.5, color: tint)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height).accessibilityHidden(true)
    }
}

/// 图下面那块画量还是 MACD，分时和日 K 共用
struct SubPlot {
    let rect: CGRect
    let step: CGFloat, barWidth: CGFloat
    let x: (Int) -> CGFloat

    func volume(_ context: GraphicsContext, _ bars: [(index: Int, value: Double, rising: Int)], peak: Double, opacity: Double) {
        for bar in bars {
            let color = bar.rising > 0 ? Theme.up : bar.rising < 0 ? Theme.down : Theme.ink3
            drawVolumeLine(context, x: x(bar.index) - barWidth / 2, bottom: rect.maxY, height: rect.height, ratio: min(1, bar.value / peak), width: barWidth, color: color.opacity(opacity))
        }
    }

    func macd(_ context: GraphicsContext, _ macd: Indicator.MACD, _ indices: [Int]) {
        let peak = max(indices.flatMap { [abs(macd.dif[$0]), abs(macd.dea[$0]), abs(macd.bars[$0])] }.max() ?? 0, .leastNonzeroMagnitude)
        func y(_ value: Double) -> CGFloat { rect.midY - value / peak * rect.height / 2 }
        for index in indices {
            let value = macd.bars[index], top = min(y(value), rect.midY)
            context.fill(Path(CGRect(x: x(index) - barWidth / 2, y: top, width: barWidth, height: max(0.5, abs(y(value) - rect.midY)))), with: .color((value >= 0 ? Theme.up : Theme.down).opacity(0.75)))
        }
        for (values, color) in [(macd.dif, Theme.average), (macd.dea, Theme.blue)] {
            var line = Path()
            for (order, index) in indices.enumerated() {
                let spot = CGPoint(x: x(index), y: y(values[index]))
                order == 0 ? line.move(to: spot) : line.addLine(to: spot)
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
        }
    }
}

enum ChartLayout {
    static let left: CGFloat = 16, right: CGFloat = 54, price: CGFloat = 132, gap: CGFloat = 11, sub: CGFloat = 38, axis: CGFloat = 18
    static let height = price + gap + sub + axis
    static let width = Theme.width - left - right
    static let subRect = CGRect(x: left, y: price + gap, width: width, height: sub)

    /// 拉长后只画图框里的，左右各放宽一点，免得线头被切
    static func clipped(_ context: GraphicsContext) -> GraphicsContext {
        var inner = context
        inner.clip(to: Path(CGRect(x: left - 1, y: 0, width: width + 2, height: height)))
        return inner
    }

    /// 价格和量（或 MACD）之间的分界线
    static func divider(_ context: GraphicsContext) {
        context.fill(Path(CGRect(x: left, y: price + gap / 2 - 0.5, width: width, height: 1)), with: .color(Theme.line))
    }

    static func hair(_ context: GraphicsContext, _ x: CGFloat) {
        context.fill(Path(CGRect(x: x - 0.25, y: 4, width: 0.5, height: price + gap + sub - 4)), with: .color(Theme.ink2))
    }
}

/// 当天分时。`picked` 是鼠标指着的那一分钟
struct MinuteChart: View {
    let quote: Quote
    let series: MinuteSeries
    let sub: SubChart
    let window: ChartWindow
    let picked: Int?

    /// 横坐标对应哪一个点
    static func index(_ points: [MinutePoint], at x: CGFloat, _ window: ChartWindow, _ market: Market) -> Int? {
        let minute = window.start(total: market.clock.dayMinutes) + (x - ChartLayout.left) / ChartLayout.width * window.count
        return points.indices.min { abs(Double(points[$0].minute) - minute) < abs(Double(points[$1].minute) - minute) }
    }

    var body: some View {
        let points = series.points, prev = quote.prevClose.double, averages = series.averages, market = quote.symbol.market, clock = market.clock
        let scale = MinuteScale(series, prevClose: prev, size: CGSize(width: ChartLayout.width, height: ChartLayout.price), pad: 8, market: market, window: window)
        let start = window.start(total: clock.dayMinutes), end = start + window.count
        let shown = points.indices.filter { Double(points[$0].minute) >= start - 1 && Double(points[$0].minute) <= end + 1 }
        Canvas { context, _ in
            let inner = ChartLayout.clipped(context)
            ChartLayout.divider(context)
            var plot = inner
            plot.translateBy(x: ChartLayout.left, y: 0)
            plot.drawTrend(series, prevClose: prev, scale: scale, width: 1.2, wash: 0.09, baseline: 0.75)
            // 指数的额除以量不是点位，没有均价线
            if !quote.symbol.isIndex {
                plot.stroke(scale.path(points) { min(scale.high, max(scale.low, averages[$0])) }, with: .color(Theme.average), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
            if let last = points.last, Double(last.minute) <= end, Double(last.minute) >= start {
                context.fill(Path(ellipseIn: CGRect(x: ChartLayout.left + scale.x(last.minute) - 2.6, y: scale.y(last.price) - 2.6, width: 5.2, height: 5.2)), with: .color(Theme.trend(quote.percent)))
            }
            // 量平时是半个点的细线，拉长后跟着粗一点
            let step = ChartLayout.width / window.count
            let below = SubPlot(rect: ChartLayout.subRect, step: step, barWidth: min(2, max(0.5, step * 0.35))) { ChartLayout.left + scale.x(points[$0].minute) }
            switch sub {
            case .volume:
                let bars = series.volumeBars(open: quote.open > 0 ? quote.open.double : prev)
                below.volume(inner, shown.map { ($0, bars[$0].volume, bars[$0].rising) }, peak: volumePeak(shown.map { bars[$0] }, market), opacity: 0.85)
            case .macd: below.macd(inner, Indicator.macd(points.map(\.price)), shown)
            }
            let edge = ChartLayout.left + ChartLayout.width
            if scale.high > scale.low {
                for value in [scale.high, (scale.high + scale.low) / 2, scale.low] {
                    context.label(Format.compact(value, quote.digits), at: CGPoint(x: edge + 7, y: scale.y(value)), anchor: .leading)
                }
            }
            let time = { (minute: Double) in clock.label(minute: Int(minute.rounded())) }, floor = ChartLayout.height - 3
            // 美股按美东时间，和国内软件一样
            context.label((market == .america ? "美东 " : "") + time(start), at: CGPoint(x: ChartLayout.left, y: floor), anchor: .bottomLeading)
            if window.isNormal, let lunch = clock.lunch {
                context.label(lunch.label, at: CGPoint(x: ChartLayout.left + scale.x(lunch.minute), y: floor), anchor: .bottom)
            } else {
                context.label(time((start + end) / 2), at: CGPoint(x: ChartLayout.left + ChartLayout.width / 2, y: floor), anchor: .bottom)
            }
            context.label(time(end), at: CGPoint(x: edge, y: floor), anchor: .bottomTrailing)
            if let picked, points.indices.contains(picked) { ChartLayout.hair(inner, ChartLayout.left + scale.x(points[picked].minute)) }
        }
        .frame(width: Theme.width, height: ChartLayout.height)
        .accessibilityLabel("\(quote.shortName)分时图")
    }
}

/// 日 K，平时是最近 60 个交易日。`picked` 是鼠标指着的那一天在 `bars` 里的下标
struct DayChart: View {
    let quote: Quote
    let bars: [DayBar]
    /// 均线天数
    let averages: [Int]
    let sub: SubChart
    let window: ChartWindow
    let picked: Int?

    static func index(total: Int, at x: CGFloat, _ window: ChartWindow) -> Int? {
        let visible = window.visible(total: total)
        guard !visible.isEmpty else { return nil }
        let index = window.start(total: total) + (x - ChartLayout.left) / ChartLayout.width * window.count
        return min(visible.upperBound - 1, max(visible.lowerBound, Int(index.rounded(.down))))
    }

    var body: some View {
        let start = window.start(total: bars.count), visible = window.visible(total: bars.count), step = ChartLayout.width / window.count
        let closes = bars.map(\.close)
        let lines = zip(averages, Theme.dayLines).map { (Indicator.movingAverage(closes, $0), $1) }
        let values = bars[visible].flatMap { [$0.high, $0.low] } + lines.flatMap { $0.0[visible].compactMap { $0 } }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let y = { (value: Double) -> CGFloat in high > low ? 7 + (high - value) / (high - low) * (ChartLayout.price - 14) : ChartLayout.price / 2 }
        let x = { (index: Int) -> CGFloat in ChartLayout.left + step * (Double(index) - start + 0.5) }
        // 60 天时实体 3 点、影线 1 点
        let bodyWidth = min(11, max(0.7, step * 0.68)), wick = min(1, max(0.5, step * 0.3))
        Canvas { context, _ in
            let inner = ChartLayout.clipped(context)
            ChartLayout.divider(context)
            for index in visible {
                let bar = bars[index], color = GraphicsContext.Shading.color(bar.close >= bar.open ? Theme.up : Theme.down)
                inner.fill(Path(CGRect(x: x(index) - wick / 2, y: y(bar.high), width: wick, height: max(1, y(bar.low) - y(bar.high)))), with: color)
                let top = y(max(bar.open, bar.close))
                inner.fill(Path(roundedRect: CGRect(x: x(index) - bodyWidth / 2, y: top, width: bodyWidth, height: max(1, y(min(bar.open, bar.close)) - top)), cornerRadius: min(0.6, bodyWidth / 4)), with: color)
            }
            for (line, color) in lines {
                var path = Path(), started = false
                for index in visible {
                    guard let value = line[index] else { continue }
                    let spot = CGPoint(x: x(index), y: y(value))
                    started ? path.addLine(to: spot) : path.move(to: spot)
                    started = true
                }
                inner.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
            let below = SubPlot(rect: ChartLayout.subRect, step: step, barWidth: bodyWidth, x: x)
            switch sub {
            case .volume: below.volume(inner, visible.map { ($0, bars[$0].volume, bars[$0].close >= bars[$0].open ? 1 : -1) }, peak: max(bars[visible].map(\.volume).max() ?? 1, 1), opacity: 0.6)
            case .macd: below.macd(inner, Indicator.macd(closes), Array(visible))
            }
            let edge = ChartLayout.left + ChartLayout.width
            if high > low {
                for value in [high, (high + low) / 2, low] { context.label(Format.compact(value, quote.digits), at: CGPoint(x: edge + 7, y: y(value)), anchor: .leading) }
            }
            drawDates(context, visible, x)
            if let picked, visible.contains(picked) { ChartLayout.hair(inner, x(picked)) }
        }
        .frame(width: Theme.width, height: ChartLayout.height)
        .accessibilityLabel("\(quote.shortName)日 K 线")
    }

    /// 天数多时在每月第一天标月份，挤不下就隔着标；只看一个多月时月份太少，改标两头的日期
    private func drawDates(_ context: GraphicsContext, _ visible: Range<Int>, _ x: (Int) -> CGFloat) {
        let floor = ChartLayout.height - 3, edge = ChartLayout.left + ChartLayout.width
        if window.count < 45 {
            guard let first = visible.first, let last = visible.last else { return }
            context.label(Format.shortDay(bars[first].day), at: CGPoint(x: ChartLayout.left, y: floor), anchor: .bottomLeading)
            if last - first > 5 { context.label(Format.shortDay(bars[last].day), at: CGPoint(x: min(edge, x(last) + 6), y: floor), anchor: .bottomTrailing) }
            return
        }
        var previous = -CGFloat.infinity
        for index in visible.dropFirst() where bars[index].day.prefix(6) != bars[index - 1].day.prefix(6) {
            let spot = x(index)
            guard spot > ChartLayout.left + 14, spot < edge - 14, spot - previous >= 36 else { continue }
            context.label("\(Int(bars[index].day.dropFirst(4).prefix(2)) ?? 0) 月", at: CGPoint(x: spot, y: floor), anchor: .bottom)
            previous = spot
        }
    }
}
