import QuoteCore
import SwiftUI

/// 鼠标放到菜单栏上弹出的小气泡：现价、涨跌幅、大盘、量价、均价、成交量、涨跌家数、量能。
/// 停住才弹，所以菜单栏是灰色样式时它也有颜色
struct BubbleView: View {
    let model: AppModel
    let symbol: Symbol

    var body: some View {
        let quote = model.quotes[symbol], color = Theme.trend(quote?.percent ?? 0), note = model.volumeNote(symbol)
        VStack(spacing: 4) {
            HStack(spacing: 7) {
                Text(quote.map { Format.fixed($0.price, $0.digits) } ?? "—").text(12.5, .semibold, color)
                Text(quote.map { $0.isSuspended ? "停牌" : Format.signed($0.percent, 2, "%") } ?? "").text(12, .regular, color)
                Spacer(minLength: 0)
                let benchmark = symbol.market.benchmark
                if symbol != benchmark.symbol, let market = model.quotes[benchmark.symbol] {
                    HStack(spacing: 3) {
                        Text(benchmark.name).text(11, .regular, Theme.ink3)
                        Text(Format.signed(market.percent, 2, "%")).text(11, .regular, Theme.trend(market.percent))
                    }.fixedSize()
                }
            }
            if let quote, let series = model.minutes[symbol], !series.points.isEmpty {
                PriceVolumeChart(series: series, quote: quote)
                if !symbol.isIndex, !quote.isSuspended {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(Theme.average).frame(width: 9, height: 1.5)
                        Text("均价 " + Format.fixed(series.averages.last ?? 0, quote.digits)).text(11, .regular, Theme.ink2)
                        Spacer()
                        Text(quote.volumeText).text(11, .regular, Theme.ink2)
                    }
                }
            }
            if symbol.isIndex, symbol.market != .mainland, let quote {
                Text(quote.volumeText).text(11, .regular, Theme.ink2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if symbol.isIndex, symbol.market == .mainland {
                HStack {
                    Text("涨 " + (model.breadth.map { String($0.up) } ?? "—")).text(11, .regular, Theme.up)
                    Spacer()
                    Text("跌 " + (model.breadth.map { String($0.down) } ?? "—")).text(11, .regular, Theme.down)
                }
            }
            HStack {
                Text(note.yesterday).text(11, .regular, Theme.ink2)
                Spacer()
                Text(note.average).text(11, .regular, Theme.ink2)
            }
            if model.isStale { Text(model.statusText).text(11, .regular, Theme.average).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(width: PriceVolumeChart.size.width)
        .padding(.horizontal, 11).padding(.top, 7).padding(.bottom, 8)
        .background(Theme.panel)
        .fixedSize()
    }
}
