import Foundation

public struct PriceAlert: Identifiable, Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case rise, fall, closeBelow
        /// 当天涨跌超过百分之几
        case percent
        /// 几分钟内涨跌超过百分之几，见 `PriceTrail`
        case swing

        /// 线是百分比，不是价格
        public var isPercent: Bool { self == .percent || self == .swing }
        /// 百分比能填多少。急涨跌太小的话，低价股跳一分钱就会响（2.80 元跳一分是 0.36%）
        public var percentRange: ClosedRange<Decimal> { (self == .swing ? 0.5 : 0.1)...100 }
    }

    public var id: UUID
    public var symbol: Symbol
    public var kind: Kind
    /// 那条线：价格，或者百分之几（`percent`、`swing`）
    public var price: Decimal
    public var isOn: Bool
    /// 上次响的那天。同一天不再响，急涨跌除外；涨跌幅是涨、跌各算各的
    public var firedDay: String?
    /// 上次响的时刻，以及那次是涨还是跌。只有 `percent`、`swing` 用
    public private(set) var firedAt: Date?
    public private(set) var firedUp: Bool?

    public init(id: UUID = UUID(), symbol: Symbol, kind: Kind, price: Decimal, isOn: Bool = true, firedDay: String? = nil) {
        self.id = id; self.symbol = symbol; self.kind = kind; self.price = price; self.isOn = isOn; self.firedDay = firedDay
    }

    /// 只认今天的行情：节假日接口返回的是上一个交易日的价格，不能拿来触发。
    /// - swing: 最近几分钟涨跌了百分之几，从 `PriceTrail` 来，只有急涨跌用
    public func shouldFire(quote: Quote, swing: Double? = nil, now: Date) -> Bool {
        let clock = symbol.market.clock, today = clock.day(of: now)
        guard isOn, quote.symbol == symbol, quote.day == today, !quote.isSuspended, price > 0 else { return false }
        switch kind {
        case .rise, .fall:
            guard firedDay != today, quote.isTrading(at: now) else { return false }
            return kind == .rise ? quote.price >= price : quote.price <= price
        case .closeBelow:
            return firedDay != today && clock.isSettled(quote, now: now) && quote.price < price
        case .percent:
            guard firedDay != today || firedUp != (quote.percent > 0), quote.isTrading(at: now) else { return false }
            return isOver(quote)
        case .swing:
            return quote.isTrading(at: now) && abs(swing ?? 0) >= price.double
        }
    }

    /// 今天的涨跌幅已经超过那条线
    public func isOver(_ quote: Quote) -> Bool { abs(quote.percent) >= price.double }

    /// 记下响过了
    public mutating func markFired(quote: Quote, swing: Double? = nil, now: Date) {
        firedDay = symbol.market.clock.day(of: now)
        guard kind.isPercent else { return }
        firedAt = now
        firedUp = (kind == .swing ? swing ?? 0 : quote.percent) > 0
    }

    /// 离触发还差百分之几，已经到线返回 0。急涨跌说不上差多少，返回 nil
    public func gap(_ quote: Quote) -> Double? {
        switch kind {
        case .swing: return nil
        case .percent: return max(0, price.double - abs(quote.percent))
        case .rise, .fall, .closeBelow:
            guard quote.price > 0 else { return 0 }
            let distance = kind == .rise ? price - quote.price : quote.price - price
            return max(0, (distance / quote.price * 100).double)
        }
    }

    /// 列表里怎么写：`涨到 2.88`、`涨跌超 3%`
    public func title(digits: Int) -> String {
        switch kind {
        case .rise: "涨到 " + Format.fixed(price, digits)
        case .fall: "跌到 " + Format.fixed(price, digits)
        case .closeBelow: "收盘低于 " + Format.fixed(price, digits)
        case .percent: "涨跌超 \(price)%"
        case .swing: "\(PriceTrail.minutes) 分钟涨跌超 \(price)%"
        }
    }

    /// 通知里怎么写。百分比的写实际涨跌了多少
    public func message(quote: Quote, swing: Double? = nil) -> String {
        let move = { (value: Double) in (value > 0 ? "涨 " : "跌 ") + Format.fixed(abs(value), 2) + "%" }
        switch kind {
        case .rise, .fall, .closeBelow: return title(digits: quote.digits)
        case .percent: return "今天" + move(quote.percent)
        case .swing: return "\(PriceTrail.minutes) 分钟" + move(swing ?? 0)
        }
    }
}

/// 一只股票最近几分钟的价格，判断急涨急跌用。只放在内存里：重新打开后从头记
public struct PriceTrail: Sendable {
    public static let minutes = 5
    private var points: [(at: Date, price: Double)] = []
    public init() {}

    /// 只收连续交易时段的价格，集合竞价的虚拟价和节假日的旧价不要
    public mutating func add(_ quote: Quote, at now: Date) {
        points.removeAll { $0.at < Self.start(now) }
        if quote.isTrading(at: now) { points.append((now, quote.price.double)) }
    }

    /// 现价比这几分钟里的最低价高了、或者比最高价低了百分之几，取大的那个。
    /// - since: 上次响的时刻。响过就从那一刻的价格重新算，免得同一波每 3 秒响一次
    public func swing(since: Date?, now: Date) -> Double? {
        let start = max(Self.start(now), since ?? .distantPast), prices = points.filter { $0.at >= start }.map(\.price)
        guard let last = prices.last, let low = prices.min(), let high = prices.max(), low > 0 else { return nil }
        let up = (last / low - 1) * 100, down = (last / high - 1) * 100
        return up >= -down ? up : down
    }

    private static func start(_ now: Date) -> Date { now.addingTimeInterval(-Double(minutes) * 60) }
}

extension Quote {
    /// 是不是今天连续交易时段里的价格。开盘前是集合竞价的虚拟价，不算数
    func isTrading(at now: Date) -> Bool {
        let market = symbol.market.clock
        return !isSuspended && day == market.day(of: now) && market.phase(at: now) == .trading && clock >= MarketClock.opening
    }
}
