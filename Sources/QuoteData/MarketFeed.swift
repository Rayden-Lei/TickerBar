import Foundation
import QuoteCore

public struct Breadth: Sendable, Equatable {
    public var up = 0, flat = 0, down = 0
    public init(up: Int = 0, flat: Int = 0, down: Int = 0) { self.up = up; self.flat = flat; self.down = down }
}

public struct LimitCount: Sendable, Equatable {
    public let up, down: Int
    public init(up: Int, down: Int) { self.up = up; self.down = down }
}

public struct SearchHit: Sendable, Equatable, Identifiable {
    public let symbol: Symbol
    public let name: String
    public var id: Symbol { symbol }
    public init(symbol: Symbol, name: String) { self.symbol = symbol; self.name = name }
}

/// 没有走势图、只看价格和涨跌的：其他国家的指数、黄金、原油、汇率
public struct WorldQuote: Sendable, Equatable, Identifiable {
    public let name, price: String
    public let percent: Double
    public var id: String { name }
}

/// 全部行情来源都在这里，换接口只改这个文件。都是免费公开接口，没有任何承诺。
public struct MarketFeed: Sendable {
    private let http = HTTP()
    public init() {}

    // MARK: 腾讯

    /// 一次请求带多只，避免逐只发请求。
    public func quotes(_ symbols: [Symbol]) async throws -> [Symbol: Quote] {
        guard !symbols.isEmpty else { return [:] }
        let text = try await http.gbkText("https://qt.gtimg.cn/q=" + symbols.map(\.quoteID).joined(separator: ","))
        let result = QuoteParser.parse(text)
        guard !result.isEmpty else { throw FeedError.malformed("报价") }
        return result
    }

    public func minutes(_ symbol: Symbol) async throws -> MinuteSeries {
        let page = symbol.market == .america ? "UsMinute" : "minute"
        let root = try await http.json("https://web.ifzq.gtimg.cn/appstock/app/\(page)/query", ["code": symbol.id])
        guard let node = (root["data"] as? [String: Any])?[symbol.id] as? [String: Any], let data = node["data"] as? [String: Any],
              let day = data["date"] as? String, let rows = data["data"] as? [String] else { throw FeedError.malformed("分时") }
        return MinuteSeries(day: day, points: MinutePoint.parse(rows, of: symbol))
    }

    /// 前复权日 K。取 320 天，看一年还能剩下算均线和 MACD 的。
    /// 三个市场的地址不能混用：美股用 A 股的地址也有数据，但是没复权。
    public func dayBars(_ symbol: Symbol, count: Int = 320) async throws -> [DayBar] {
        let page = switch symbol.market { case .mainland: "fqkline"; case .hongKong: "hkfqkline"; case .america: "usfqkline" }
        let root = try await http.json("https://web.ifzq.gtimg.cn/appstock/app/\(page)/get", ["param": "\(symbol.id),day,,,\(count),qfq"])
        guard let node = (root["data"] as? [String: Any])?[symbol.id] as? [String: Any],
              let rows = (node["qfqday"] ?? node["day"]) as? [[Any]] else { throw FeedError.malformed("日 K") }
        return rows.compactMap { row in
            guard row.count >= 6, let day = row[0] as? String else { return nil }
            let numbers = row[1...5].compactMap { ($0 as? String).flatMap(Double.init) }
            guard numbers.count == 5 else { return nil }
            return DayBar(day: day.replacingOccurrences(of: "-", with: ""), open: numbers[0], close: numbers[1], high: numbers[2], low: numbers[3], volume: numbers[4])
        }
    }

    /// 前几天同一时间的成交量，比量能用。A 股取六七天的 5 分钟线；港美股没有，用连今天在内的五日分时。
    public func volumeHistory(_ symbol: Symbol) async throws -> VolumeHistory {
        guard symbol.market == .mainland else { return try await recentMinutes(symbol) }
        let root = try await http.json("https://ifzq.gtimg.cn/appstock/app/kline/mkline", ["param": "\(symbol.id),m5,,320"])
        guard let node = (root["data"] as? [String: Any])?[symbol.id] as? [String: Any], let rows = node["m5"] as? [[Any]] else { throw FeedError.malformed("5 分钟线") }
        return Self.history(rows.compactMap { row in
            guard row.count >= 6, let time = row[0] as? String, time.count == 12, let volume = (row[5] as? String).flatMap(Double.init) else { return nil }
            return (String(time.prefix(8)), String(time.suffix(4)), volume)
        })
    }

    private func recentMinutes(_ symbol: Symbol) async throws -> VolumeHistory {
        let page = symbol.market == .america ? "dayus" : "day"
        let root = try await http.json("https://web.ifzq.gtimg.cn/appstock/app/\(page)/query", ["code": symbol.id])
        guard let node = (root["data"] as? [String: Any])?[symbol.id] as? [String: Any], let days = node["data"] as? [[String: Any]] else { throw FeedError.malformed("五日分时") }
        return Self.history(symbol, days.compactMap { day in
            guard let date = day["date"] as? String, let rows = day["data"] as? [String] else { return nil }
            return (date, rows)
        })
    }

    /// 分时里的量是累计的，相邻两分钟相减得到每分钟的量
    static func history(_ symbol: Symbol, _ days: [(day: String, rows: [String])]) -> VolumeHistory {
        let bars = days.map { day, rows in
            var last = 0.0
            return (day, MinutePoint.parse(rows, of: symbol).map { point in
                defer { last = point.volume }
                return VolumeHistory.Bar(minute: point.minute, value: max(0, point.volume - last))
            })
        }
        return VolumeHistory(days: Dictionary(bars, uniquingKeysWith: { $1 }), span: 1, averageDays: 4)
    }

    /// 全球页下半部分。报价格式有三种：指数、期货、汇率
    private static let world: [(key: String, name: String, digits: Int)] = [
        ("gzN225", "日经225", 2), ("gzKS11", "韩国综合", 2), ("gzTWII", "台湾加权", 2),
        ("gzGDAXI", "德国DAX", 2), ("gzFTSE", "英国富时", 2), ("gzFCHI", "法国CAC", 2),
        ("hf_GC", "纽约黄金", 2), ("hf_CL", "纽约原油", 2), ("whUSDCNY", "美元汇率", 4),
    ]

    public func worldQuotes() async throws -> [WorldQuote] {
        let result = Self.parseWorld(try await http.gbkText("https://qt.gtimg.cn/q=" + Self.world.map(\.key).joined(separator: ",")))
        guard !result.isEmpty else { throw FeedError.malformed("全球指数") }
        return result
    }

    /// 缺哪个就不显示哪个
    static func parseWorld(_ text: String) -> [WorldQuote] {
        var lines: [String: String] = [:]
        for line in text.split(separator: ";") {
            guard let mark = line.range(of: "v_"), let equal = line.range(of: "=\"", range: mark.upperBound..<line.endIndex) else { continue }
            lines[String(line[mark.upperBound..<equal.lowerBound])] = String(line[equal.upperBound...].prefix { $0 != "\"" })
        }
        return world.compactMap { key, name, digits in
            guard let line = lines[key] else { return nil }
            let isFuture = key.hasPrefix("hf_")
            let parts = line.split(separator: isFuture ? "," : "~", omittingEmptySubsequences: false).map(String.init)
            let (priceAt, percentAt) = isFuture ? (0, 1) : key.hasPrefix("wh") ? (3, 13) : (3, 5)
            guard parts.count > percentAt, let price = Double(parts[priceAt]), price > 0, let percent = Double(parts[percentAt]) else { return nil }
            return WorldQuote(name: name, price: Format.fixed(price, digits), percent: percent)
        }
    }

    public func search(_ text: String) async throws -> [SearchHit] {
        let word = text.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return [] }
        let data = try await http.data("https://smartbox.gtimg.cn/s3/", ["v": "2", "t": "all", "q": word])
        return Self.parseSearch(String(decoding: data, as: UTF8.self))
    }

    /// `v_hint="sz~000001~\u5e73…~payh~GP-A^sh~…"`，没有结果是 `N`。只留沪深、港股、美股的股票、场内基金、指数。
    static func parseSearch(_ text: String) -> [SearchHit] {
        guard let start = text.range(of: "=\""), let body = text[start.upperBound...].split(separator: "\"").first, body != "N" else { return [] }
        return body.split(separator: "^").compactMap { item in
            let parts = item.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 5, let symbol = Symbol(parts[0] + parts[1]), isListed(parts[4]),
                  let name = try? JSONDecoder().decode(String.self, from: Data("\"\(parts[2])\"".utf8)) else { return nil }
            return SearchHit(symbol: symbol, name: name)
        }
    }

    /// GP 股票，ZS 指数，FJ 是场内 REITs。跨境基金的类型是 `QDII-ETF`、`QDII-LOF`，所以不能只看开头
    private static func isListed(_ kind: String) -> Bool {
        kind.hasPrefix("GP") || kind.contains("ETF") || kind.contains("LOF") || kind == "ZS" || kind == "FJ"
    }

    // MARK: 东方财富

    /// 沪深两市涨跌家数。主站偶尔限流，换备用域名再试一次。
    public func breadth() async throws -> Breadth {
        let query = ["fltt": "2", "secids": "1.000001,0.399001", "fields": "f104,f105,f106"]
        let root: [String: Any]
        do { root = try await http.json("https://push2.eastmoney.com/api/qt/ulist.np/get", query) }
        catch { root = try await http.json("https://push2delay.eastmoney.com/api/qt/ulist.np/get", query) }
        guard let rows = (root["data"] as? [String: Any])?["diff"] as? [[String: Any]], rows.count == 2 else { throw FeedError.malformed("涨跌家数") }
        return rows.reduce(into: Breadth()) { sum, row in
            sum.up += row["f104"] as? Int ?? 0
            sum.down += row["f105"] as? Int ?? 0
            sum.flat += row["f106"] as? Int ?? 0
        }
    }

    public func limits(day: String) async throws -> LimitCount {
        func count(_ pool: String, _ sort: String) async throws -> Int {
            // ut 是东财网页自带的公开固定参数，不是凭据
            let root = try await http.json("https://push2ex.eastmoney.com/\(pool)", [
                "ut": "7eea3edcaed734bea9cbfc24409ed989", "dpt": "wz.ztzt", "Pageindex": "0", "pagesize": "1", "sort": sort, "date": day,
            ])
            guard let total = (root["data"] as? [String: Any])?["tc"] as? Int else { throw FeedError.malformed("涨跌停") }
            return total
        }
        async let up = count("getTopicZTPool", "fbt:asc")
        async let down = count("getTopicDTPool", "fund:asc")
        return try await LimitCount(up: up, down: down)
    }

    /// 沪深两市合计的 5 分钟成交额（元）。两市都要取到，缺一边合计就是错的。
    public func marketAmountHistory() async throws -> VolumeHistory {
        func rows(_ id: String) async throws -> [(String, String, Double)] {
            let root = try await http.json("https://push2his.eastmoney.com/api/qt/stock/kline/get", [
                "secid": id, "klt": "5", "fqt": "0", "lmt": "320", "end": "20500101", "fields1": "f1,f2,f3", "fields2": "f51,f52,f53,f54,f55,f56,f57",
            ])
            guard let lines = (root["data"] as? [String: Any])?["klines"] as? [String], !lines.isEmpty else { throw FeedError.malformed("两市成交额") }
            return lines.compactMap { line in
                let parts = line.split(separator: ",")
                guard parts.count >= 7, parts[0].count == 16, let amount = Double(parts[6]) else { return nil }
                return (parts[0].prefix(10).replacingOccurrences(of: "-", with: ""), parts[0].suffix(5).replacingOccurrences(of: ":", with: ""), amount)
            }
        }
        async let shanghai = rows("1.000001")
        async let shenzhen = rows("0.399001")
        let (a, b) = try await (shanghai, shenzhen)
        let days = Set(a.map(\.0)).intersection(b.map(\.0))
        return Self.history((a + b).filter { days.contains($0.0) })
    }

    static func history(_ rows: [(day: String, clock: String, value: Double)]) -> VolumeHistory {
        var days: [String: [Int: Double]] = [:]
        for row in rows {
            guard let minute = MarketClock.mainland.sessionMinute(row.clock), minute > 0 else { continue }
            days[row.day, default: [:]][minute, default: 0] += row.value
        }
        return VolumeHistory(days: days.mapValues { bars in bars.sorted { $0.key < $1.key }.map { .init(minute: $0.key, value: $0.value) } })
    }
}
