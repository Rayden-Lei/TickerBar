import QuoteCore
import QuoteData
import SwiftUI

/// 全球页的上半部分：六个港美指数（点一下换下面的走势）、走势图、其他国家指数和黄金原油汇率
struct WorldHead: View {
    @Bindable var model: AppModel
    let actions: PanelActions
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(Symbol.worldIndices, id: \.self) { symbol in
                    let quote = model.quotes[symbol], on = symbol == model.indexShown
                    Button { model.indexShown = symbol; actions.refresh() } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(model.name(symbol)).text(12, on ? .semibold : .regular, on ? Theme.ink : Theme.ink3)
                                Text(quote.map { Format.signed($0.percent, 2, "%") } ?? "").text(11, .medium, Theme.trend(quote?.percent ?? 0))
                            }.fixedSize()
                            Text(quote.map { Format.fixed($0.price, 2) } ?? "—").text(13.5, .semibold)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8).padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).modifier(HoverFill(radius: 9))
                    .contextMenu { BarToggle(model: model, symbol: symbol) }
                }
            }
            .padding(.horizontal, 8)
            IndexTrend(model: model, actions: actions).padding(.bottom, 7)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(model.world) { quote in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 5) {
                            Text(quote.name).text(11.5, .regular, Theme.ink3)
                            Text(Format.signed(quote.percent, 2, "%")).text(11, .regular, Theme.trend(quote.percent))
                        }.fixedSize()
                        Text(quote.price).text(12, .regular, Theme.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 10)
        }
    }
}

/// 首页那条大走势：右边标涨跌幅，下面标时间。鼠标放上去时下面那行换成那一分钟的点位和涨跌，点一下看分时和日 K
struct IndexTrend: View {
    @Bindable var model: AppModel
    let actions: PanelActions
    @Local private var cursor: CGFloat? = nil
    private static let height: CGFloat = 68

    var body: some View {
        let symbol = model.indexShown, series = model.minutes[symbol], prev = model.quotes[symbol]?.prevClose.double ?? 0, points = series?.points ?? []
        let window = ChartWindow.minute(symbol.market), picked = cursor.flatMap { MinuteChart.index(points, at: $0, window, symbol.market) }
        Button { model.route = .stock(symbol); actions.refresh() } label: {
            VStack(spacing: 0) {
                Canvas { context, _ in
                    guard let series, prev > 0 else { return }
                    let scale = MinuteScale(series, prevClose: prev, size: CGSize(width: ChartLayout.width, height: Self.height), pad: 7, market: symbol.market)
                    var plot = context
                    plot.translateBy(x: ChartLayout.left, y: 0)
                    plot.drawTrend(series, prevClose: prev, scale: scale, width: 1.5, wash: 0.15, baseline: 0.75)
                    plot.drawPercentAxis(scale, prevClose: prev, size: 11, at: ChartLayout.width + 7, anchor: .leading)
                    if let picked {
                        let spot = CGPoint(x: scale.x(points[picked].minute), y: scale.y(points[picked].price))
                        plot.fill(Path(CGRect(x: spot.x - 0.25, y: 2, width: 0.5, height: Self.height - 4)), with: .color(Theme.ink2))
                        plot.fill(Path(ellipseIn: CGRect(x: spot.x - 2.2, y: spot.y - 2.2, width: 4.4, height: 4.4)), with: .color(Theme.trend(points[picked].price - prev)))
                    }
                }
                .frame(height: Self.height)
                ruler(symbol.market.clock, picked.map { points[$0] }, prev).frame(width: ChartLayout.width, height: 15).padding(.leading, ChartLayout.left).padding(.trailing, ChartLayout.right)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("看分时和日 K").accessibilityLabel("\(model.name(symbol))走势")
        .onContinuousHover { phase in
            if case .active(let spot) = phase, spot.x < ChartLayout.left + ChartLayout.width + 6 { cursor = spot.x } else { cursor = nil }
        }
    }

    @ViewBuilder private func ruler(_ clock: MarketClock, _ point: MinutePoint?, _ prev: Double) -> some View {
        HStack(spacing: 8) {
            if let point {
                // 没有昨收（报价缺失）时不算涨跌幅，免得显示 +inf%
                let move = prev > 0 ? (point.price / prev - 1) * 100 : nil
                Text(clock.label(minute: point.minute)).text(11, .semibold)
                Text(Format.fixed(point.price, 2)).text(11, .medium, move.map { Theme.trend($0) } ?? Theme.ink)
                if let move { Text(Format.signed(move, 2, "%")).text(11, .medium, Theme.trend(move)) }
                Spacer(minLength: 0)
            } else {
                Text(clock.label(minute: 0)).text(11, .regular, Theme.ink3)
                Spacer(minLength: 0)
                Text(clock.lunch?.label ?? clock.label(minute: clock.dayMinutes / 2)).text(11, .regular, Theme.ink3)
                Spacer(minLength: 0)
                Text(clock.label(minute: clock.dayMinutes)).text(11, .regular, Theme.ink3)
            }
        }
    }
}
