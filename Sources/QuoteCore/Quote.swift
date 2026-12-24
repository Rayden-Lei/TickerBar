import Foundation

public struct Quote: Sendable, Equatable, Codable {
    public let symbol: Symbol
    public let name: String
    /// 停牌时用昨收代替，避免显示成 0 或跌 100%。
    public let price: Decimal
    public let prevClose: Decimal
    public let open: Decimal
    public let high: Decimal
    public let low: Decimal
    /// 价格小数位：A 股股票 2 位、ETF 3 位；港股 10 元以下 3 位；美股 1 美元以下 4 位。
    public let digits: Int
    /// 累计成交量。A 股单位是手（科创板是股），见 `sharesPerUnit`；港美股是股；港股指数没有量，用成交额代替。
    public let volume: Double
    /// 累计成交额，用当地货币。美股指数没有，是 0。
    public let amount: Double
    public let turnover: Double?
    public let limitUp: Decimal?
    public let limitDown: Decimal?
    /// 总市值（当地货币）和市盈率，只有港美股个股取
    public let marketValue: Double?
    public let earningsRatio: Double?
    /// 行情自己的日期 `20261223` 和时刻 `150000`，用来判断是不是今天的数据。
    public let day: String
    public let clock: String
    public let isSuspended: Bool

    public var change: Decimal { price - prevClose }
    public var percent: Double {
        prevClose == 0 ? 0 : (change / prevClose * 100).double
    }
    /// 今天成交了多少。个股写量，A 股按手、港美股按股；沪深和港股指数写成交额
    public var volumeText: String {
        let isMoney = symbol.isIndex && symbol.market != .america
        guard volume > 0 else { return isMoney ? "成交 —" : "量 —" }
        if isMoney { return "成交 " + Format.money(amount) }
        return "量 " + (symbol.market == .mainland ? Format.count(lots, "手") : Format.count(volume, "股"))
    }

    /// 当天成交多少手（1 手 100 股），只用于 A 股个股
    var lots: Double { volume * Quote.sharesPerUnit(volume: volume, amount: amount, price: price.double) / 100 }

    /// 一个成交量单位是几股：科创板 1，其余 100。用成交额反推，不靠代码段猜。
    static func sharesPerUnit(volume: Double, amount: Double, price: Double) -> Double {
        guard volume > 0, price > 0 else { return 100 }
        return amount / volume / price > 50 ? 100 : 1
    }

    /// 界面上用的短名：`沪深300ETF华泰柏瑞` → `沪深300ETF`，`恒生科技指数` → `恒生科技`
    public var shortName: String { Quote.shorten(name) }

    public static func shorten(_ name: String) -> String {
        if name.hasSuffix("指数"), name.count > 4 { return String(name.dropLast(2)) }
        guard let range = name.range(of: "ETF"), range.lowerBound != name.startIndex else { return name }
        return String(name[..<range.upperBound])
    }

    public init(symbol: Symbol, name: String, price: Decimal, prevClose: Decimal, open: Decimal, high: Decimal, low: Decimal,
                digits: Int, volume: Double, amount: Double, turnover: Double? = nil, limitUp: Decimal? = nil, limitDown: Decimal? = nil,
                marketValue: Double? = nil, earningsRatio: Double? = nil,
                day: String, clock: String, isSuspended: Bool = false) {
        self.symbol = symbol; self.name = name; self.price = price; self.prevClose = prevClose
        self.open = open; self.high = high; self.low = low; self.digits = digits
        self.volume = volume; self.amount = amount; self.turnover = turnover
        self.limitUp = limitUp; self.limitDown = limitDown
        self.marketValue = marketValue; self.earningsRatio = earningsRatio
        self.day = day; self.clock = clock; self.isSuspended = isSuspended
    }
}

/// 腾讯报价：`v_sz000001="51~平安银行~000001~10.12~10.20~…";`。三个市场前面的字段一样，后面的不同。
public enum QuoteParser {
    private enum Field {
        static let name = 1, price = 3, prevClose = 4, open = 5, volume = 6, time = 30, high = 33, low = 34
        static let deal = 35, turnover = 38, status = 40, limitUp = 47, limitDown = 48
        static let count = 49
        // 港美股
        static let amount = 37, earningsRatio = 39, marketValue = 45
        static let turnoverHongKong = 59, turnoverAmerica = 38, countAbroad = 60
    }

    /// 格式不对的行直接跳过，由调用方发现缺了哪只。
    public static func parse(_ text: String) -> [Symbol: Quote] {
        var result: [Symbol: Quote] = [:]
        for line in text.split(separator: ";") {
            guard let quote = parseLine(String(line)) else { continue }
            result[quote.symbol] = quote
        }
        return result
    }

    static func parseLine(_ line: String) -> Quote? {
        guard let mark = line.range(of: "v_"), let equal = line.range(of: "=\"", range: mark.upperBound..<line.endIndex) else { return nil }
        let key = String(line[mark.upperBound..<equal.lowerBound])
        let body = line[equal.upperBound...].prefix { $0 != "\"" }
        let parts = body.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
        if key.hasPrefix("hk") || key.hasPrefix("us") { return parseAbroad(key, parts) }
        guard let symbol = Symbol(key), parts.count >= Field.count, let rawPrice = Decimal(plain: parts[Field.price]),
              let prevClose = Decimal(plain: parts[Field.prevClose]), prevClose > 0, parts[Field.time].count == 14 else { return nil }
        let number = { (index: Int) in Decimal(plain: parts[index]) ?? 0 }
        // 停牌和退市整理没有成交，价格可能是 0
        let suspended = rawPrice <= 0 || ["S", "D"].contains(parts[Field.status])
        let price = rawPrice > 0 ? rawPrice : prevClose
        let deal = parts[Field.deal].split(separator: "/")
        let limit = { (index: Int) -> Decimal? in number(index) > 0 ? number(index) : nil }
        return Quote(
            symbol: symbol, name: parts[Field.name], price: price, prevClose: prevClose,
            open: number(Field.open), high: number(Field.high), low: number(Field.low),
            digits: parts[Field.price].split(separator: ".").dropFirst().first?.count ?? 2,
            volume: Double(parts[Field.volume]) ?? 0,
            amount: deal.count == 3 ? Double(deal[2]) ?? 0 : 0,
            turnover: symbol.isIndex ? nil : Double(parts[Field.turnover]),
            limitUp: limit(Field.limitUp), limitDown: limit(Field.limitDown),
            day: String(parts[Field.time].prefix(8)), clock: String(parts[Field.time].suffix(6)), isSuspended: suspended)
    }

    private static func parseAbroad(_ key: String, _ parts: [String]) -> Quote? {
        // 美股的键没有交易所后缀，完整代码在第 2 格：`AAPL.OQ`、`.IXIC`
        guard parts.count >= Field.countAbroad, let symbol = Symbol(key.hasPrefix("us") ? "us" + parts[2] : key),
              let rawPrice = Decimal(plain: parts[Field.price]), let prevClose = Decimal(plain: parts[Field.prevClose]), prevClose > 0 else { return nil }
        // `2026/12/23 16:08:32` 或 `2026-12-22 16:00:01`，都是当地时间
        let time = parts[Field.time].filter(\.isNumber)
        guard time.count == 14 else { return nil }
        let number = { (index: Int) in Decimal(plain: parts[index]) ?? 0 }
        let positive = { (index: Int) -> Double? in Double(parts[index]).flatMap { $0 > 0 ? $0 : nil } }
        let price = rawPrice > 0 ? rawPrice : prevClose, isHongKong = symbol.market == .hongKong
        var volume = Double(parts[Field.volume]) ?? 0, amount = Double(parts[Field.amount]) ?? 0
        if symbol.isIndex {
            // 港股指数这两格都是成交额，单位万；美股指数的成交额是乱的，不要
            if isHongKong { amount *= 1e4; volume = amount } else { amount = 0 }
        }
        let digits = symbol.isIndex ? 2 : isHongKong ? (price < 10 ? 3 : 2) : (price < 1 ? 4 : 2)
        return Quote(
            symbol: symbol, name: parts[Field.name], price: price, prevClose: prevClose,
            open: number(Field.open), high: number(Field.high), low: number(Field.low), digits: digits, volume: volume, amount: amount,
            turnover: symbol.isIndex ? nil : positive(isHongKong ? Field.turnoverHongKong : Field.turnoverAmerica),
            marketValue: symbol.isIndex ? nil : positive(Field.marketValue).map { $0 * 1e8 },
            earningsRatio: symbol.isIndex ? nil : positive(Field.earningsRatio),
            day: String(time.prefix(8)), clock: String(time.suffix(6)), isSuspended: rawPrice <= 0)
    }
}

public extension Decimal {
    /// 固定用小数点，不受系统区域设置影响。空串、非数字返回 nil。
    init?(plain text: some StringProtocol) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }),
              let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        self = value
    }

    var double: Double { NSDecimalNumber(decimal: self).doubleValue }

    /// 四舍五入到指定小数位。
    func rounded(_ scale: Int) -> Decimal {
        var source = self, result = Decimal()
        NSDecimalRound(&result, &source, scale, .plain)
        return result
    }
}
