import Foundation
import QuoteCore
import QuoteData
import QuoteUI

// swift run DevTool live 代码…          用真实接口跑一遍数据层
// swift run DevTool shots 数据目录 输出目录  把每个页面渲染成图片
setvbuf(stdout, nil, _IOLBF, 0) // 被中途掐断时也能看到已经跑完的
let args = Array(CommandLine.arguments.dropFirst())
let feed = MarketFeed()
let symbols = args.dropFirst().compactMap { Symbol($0) }
let clock = ContinuousClock()

func timed<T: Sendable>(_ name: String, _ work: () async throws -> T, _ show: (T) -> String) async {
    let start = clock.now
    do {
        let value = try await work()
        let cost = (clock.now - start) / .milliseconds(1)
        print("✔ \(name) \(Int(cost))ms  \(show(value))")
    } catch { print("✘ \(name)  \(error)") }
}

nonisolated func worldLine(_ quotes: [WorldQuote]) -> String { quotes.map { "\($0.name) \($0.price) \(Format.signed($0.percent, 2, "%"))" }.joined(separator: "  ") }

func change(_ now: Double, _ base: Double?) -> String { base.map { Format.signed((now / $0 - 1) * 100, 0, "%") } ?? "—" }

switch args.first {
case "live":
    let quotes = (try? await feed.quotes(symbols + Symbol.indices)) ?? [:]
    await timed("报价", { try await feed.quotes(symbols + Symbol.indices) }) { "\($0.count) 只" }
    for symbol in symbols {
        guard let quote = quotes[symbol] else { print("✘ \(symbol.id) 没有报价"); continue }
        print("— \(quote.shortName) \(Format.fixed(quote.price, quote.digits)) \(Format.signed(quote.percent, 2, "%")) \(Format.money(quote.amount)) \(quote.day) \(quote.clock)")
        await timed("  分时", { try await feed.minutes(symbol) }) { "\($0.day) \($0.points.count) 点 均价 \(Format.fixed($0.averages.last ?? 0, 3)) 每单位 \(Int($0.sharesPerUnit)) 股" }
        await timed("  日 K", { try await feed.dayBars(symbol) }) { bars in
            let macd = Indicator.macd(bars.map(\.close))
            return "\(bars.count) 天 末日 \(bars.last?.day ?? "") MACD \(Format.fixed(macd.dif.last ?? 0, 3)) \(Format.fixed(macd.dea.last ?? 0, 3)) \(Format.fixed(macd.bars.last ?? 0, 3))"
        }
        await timed("  量能", { try await feed.volumeHistory(symbol) }) { history in
            let base = history.baseline(before: quote.day, minute: symbol.market.clock.sessionProgress(quote.clock) ?? 0)
            return "\(history.days.count) 天 较昨 \(change(quote.volume, base?.yesterday)) \(history.averageDays)日 \(change(quote.volume, base?.average))"
        }
    }
    await timed("涨跌家数", { try await feed.breadth() }) { "涨 \($0.up) 平 \($0.flat) 跌 \($0.down)" }
    let day = quotes[.shanghai]?.day ?? ""
    await timed("涨跌停", { try await feed.limits(day: day) }) { "\($0.up) / \($0.down)" }
    await timed("两市量能", { try await feed.marketAmountHistory() }) { history in
        let now = (quotes[.shanghai]?.amount ?? 0) + (quotes[.shenzhen]?.amount ?? 0)
        let base = history.baseline(before: day, minute: 240)
        return "\(history.days.count) 天 今天 \(Format.money(now)) 较昨 \(Format.signedMoney(now - (base?.yesterday ?? 0))) 5日 \(Format.signedMoney(now - (base?.average ?? 0)))"
    }
    await timed("全球", { try await feed.worldQuotes() }, worldLine)
    await timed("搜索 腾讯", { try await feed.search("腾讯") }) { $0.prefix(4).map(\.name).joined(separator: " ") }
    await timed("搜索 payh", { try await feed.search("payh") }) { $0.map(\.name).joined(separator: " ") }
    await timed("搜索 科创50", { try await feed.search("科创50") }) { $0.prefix(4).map(\.name).joined(separator: " ") }
case "shots" where args.count == 3:
    #if DEBUG
    try await Snapshots.render(state: URL(filePath: args[1]), to: URL(filePath: args[2]))
    #endif
default:
    print("用法：DevTool live sz000001 sh510300 | DevTool shots 数据目录 输出目录")
}
