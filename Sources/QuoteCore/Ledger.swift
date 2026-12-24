import Foundation

public struct Trade: Identifiable, Codable, Sendable, Equatable {
    public enum Side: String, Codable, Sendable, CaseIterable {
        /// 开始用这个工具之前就有的持仓
        case opening
        case buy, sell
        /// 分红送股：`shares` 是送的股数，`price` 是到账现金总额（元）
        case adjust
    }

    public var id: UUID
    public var symbol: Symbol
    /// `20261223`
    public var day: String
    public var side: Side
    public var price: Decimal
    public var shares: Int
    public var fee: Decimal

    public init(id: UUID = UUID(), symbol: Symbol, day: String, side: Side, price: Decimal, shares: Int, fee: Decimal = 0) {
        self.id = id; self.symbol = symbol; self.day = day; self.side = side
        self.price = price; self.shares = shares; self.fee = fee
    }

    public var amount: Decimal { price * Decimal(shares) }
}

/// 费率。印花税和过户费是统一规定，佣金按各人和券商谈的来。
public struct FeeRates: Codable, Sendable, Equatable {
    public var stock = Decimal(string: "0.0001")!
    public var fund = Decimal(string: "0.00007")!
    public var minimum = Decimal(string: "0.3")!
    public static let stampTax = Decimal(string: "0.0005")!
    public static let transfer = Decimal(string: "0.00001")!

    public init() {}

    public func fee(side: Trade.Side, symbol: Symbol, amount: Decimal) -> Decimal {
        guard side == .buy || side == .sell, amount > 0 else { return 0 }
        let commission = max((amount * (symbol.isFund ? fund : stock)).rounded(2), minimum)
        if symbol.isFund { return commission }
        let stamp = side == .sell ? (amount * Self.stampTax).rounded(2) : 0
        return commission + stamp + (amount * Self.transfer).rounded(2)
    }
}

public struct Position: Sendable, Equatable {
    public var symbol: Symbol
    public var shares = 0
    /// 摊薄后的总成本：买入花的减去卖出收的，做 T 赚的钱会拉低它，可能为负。
    public var netCost: Decimal = 0
    /// 今天开盘前就有的股数（含今天到账的送股）
    public var sharesBefore = 0
    /// 今天买卖的净现金流，卖出为正，已扣费用
    public var cashToday: Decimal = 0
    public var sellable = 0

    public var averageCost: Decimal? { shares > 0 ? netCost / Decimal(shares) : nil }
    public func value(at price: Decimal) -> Decimal { price * Decimal(shares) }
    public func profit(at price: Decimal) -> Decimal { shares > 0 ? value(at: price) - netCost : 0 }
    public func profitToday(price: Decimal, prevClose: Decimal) -> Decimal {
        value(at: price) + cashToday - prevClose * Decimal(sharesBefore)
    }
}

public enum LedgerError: Error, Equatable, Sendable {
    /// 那天最多只能卖这么多股
    case oversold(day: String, available: Int)
    case invalid
}

public enum Ledger {
    /// 按时间顺序过一遍某只股票的全部记录。
    /// - marketDay: 行情所在的交易日，算"今日盈亏"用。
    /// - calendarDay: 日历上的今天，算"今天可卖"用。周末和开盘前两者不同。
    /// - sameDaySell: 当天买的当天就能卖（部分 ETF）。
    public static func position(_ symbol: Symbol, trades: [Trade], marketDay: String, calendarDay: String, sameDaySell: Bool = false) throws -> Position {
        var result = Position(symbol: symbol)
        // 底仓和送股排在当天买卖之前；同一天的买卖保持录入顺序
        let own = trades.enumerated().filter { $0.element.symbol == symbol }.sorted {
            let (a, b) = ($0.element, $1.element)
            if a.day != b.day { return a.day < b.day }
            let (early, late) = (a.side == .opening || a.side == .adjust, b.side == .opening || b.side == .adjust)
            return early != late ? early : $0.offset < $1.offset
        }.map(\.element)

        var day = "", available = 0
        for trade in own {
            guard trade.shares >= 0, trade.price >= 0, trade.fee >= 0 else { throw LedgerError.invalid }
            if trade.day != day { day = trade.day; available = result.shares }
            let isToday = trade.day >= marketDay
            switch trade.side {
            case .opening:
                result.netCost += trade.amount + trade.fee
                result.shares += trade.shares
                available += trade.shares
            case .adjust:
                result.netCost -= trade.price
                result.shares += trade.shares
                available += trade.shares
            case .buy:
                result.netCost += trade.amount + trade.fee
                result.shares += trade.shares
                if sameDaySell { available += trade.shares }
                if isToday { result.cashToday -= trade.amount + trade.fee }
            case .sell:
                guard trade.shares <= available else { throw LedgerError.oversold(day: trade.day, available: available) }
                result.netCost -= trade.amount - trade.fee
                result.shares -= trade.shares
                available -= trade.shares
                if isToday { result.cashToday += trade.amount - trade.fee }
                // 清仓后重新算成本，和券商一致，不把上一轮的盈亏带进来
                if result.shares == 0 { result.netCost = 0 }
            }
            if !isToday || trade.side == .opening || trade.side == .adjust {
                result.sharesBefore += trade.side == .sell ? -trade.shares : trade.shares
            }
        }
        result.sellable = day == calendarDay ? available : result.shares
        return result
    }
}
