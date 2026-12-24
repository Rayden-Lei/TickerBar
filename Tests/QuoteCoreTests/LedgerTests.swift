import Foundation
import Testing
@testable import QuoteCore

struct LedgerTests {
    let stock = Symbol("sz000002")!, fund = Symbol("sh510300")!
    let rates = FeeRates()

    func trade(_ day: String, _ side: Trade.Side, _ price: String, _ shares: Int, _ symbol: Symbol? = nil) -> Trade {
        let price = Decimal(string: price)!, symbol = symbol ?? stock
        return Trade(symbol: symbol, day: day, side: side, price: price, shares: shares, fee: rates.fee(side: side, symbol: symbol, amount: price * Decimal(shares)))
    }

    func position(_ trades: [Trade], market: String = "20261223", today: String = "20261223", sameDay: Bool = false) throws -> Position {
        try Ledger.position(trades.first?.symbol ?? stock, trades: trades, marketDay: market, calendarDay: today, sameDaySell: sameDay)
    }

    @Test func 费用() {
        #expect(rates.fee(side: .buy, symbol: stock, amount: 2000) == Decimal(string: "0.32")) // 佣金不足 0.3 按 0.3，加过户费 0.02
        #expect(rates.fee(side: .sell, symbol: stock, amount: 3000) == Decimal(string: "1.83")) // 过户费 0.03，再加印花税 1.5
        #expect(rates.fee(side: .sell, symbol: fund, amount: 100_000) == 7)
        #expect(rates.fee(side: .opening, symbol: stock, amount: 1000) == 0)
    }

    /// 期望值用另一份 Python 程序独立算过
    @Test func 做T后的成本和盈亏() throws {
        let result = try position([
            trade("20261215", .buy, "10", 1000), trade("20261222", .sell, "11", 400), trade("20261223", .buy, "10.50", 700),
            trade("20261223", .sell, "10.90", 500), trade("20261223", .buy, "10.60", 500), trade("20261223", .buy, "10.40", 300),
        ])
        let price = Decimal(string: "10.30")!
        #expect(result.shares == 1600 && result.sharesBefore == 600 && result.sellable == 100)
        #expect(result.averageCost!.rounded(3) == Decimal(string: "9.956"))
        #expect(result.profit(at: price) == Decimal(string: "551.16"))
        #expect(result.profitToday(price: price, prevClose: Decimal(string: "10.80")!) == Decimal(string: "-325.06"))
    }

    @Test func 第二天全部可卖() throws {
        let trades = [trade("20261223", .buy, "10", 600)]
        #expect(try position(trades).sellable == 0)
        // 第二天开盘前：行情还停在昨天，但日历已经是新的一天
        #expect(try position(trades, market: "20261223", today: "20261224").sellable == 600)
    }

    @Test func 超卖和当天买当天卖() throws {
        let trades = [trade("20261222", .buy, "10", 100), trade("20261223", .buy, "10", 500), trade("20261223", .sell, "11", 200)]
        #expect(throws: LedgerError.oversold(day: "20261223", available: 100)) { try position(trades) }
        #expect(try position(trades, sameDay: true).sellable == 400)
        #expect(throws: LedgerError.self) { try position([trade("20261223", .sell, "11", 1)]) }
    }

    @Test func 清仓再买重新算成本() throws {
        let trades = [trade("20261215", .buy, "5", 1000), trade("20261216", .sell, "4", 1000), trade("20261217", .buy, "3", 1000)]
        let result = try position(trades)
        #expect(result.averageCost!.rounded(3) == Decimal(string: "3.000")) // 上一轮亏的 1000 元不带进来
        #expect(result.shares == 1000)
    }

    @Test func 当天清仓仍有今日盈亏() throws {
        let result = try position([trade("20261222", .buy, "3", 1000), trade("20261223", .sell, "3.1", 1000)])
        #expect(result.shares == 0 && result.averageCost == nil && result.profit(at: 9) == 0)
        #expect(result.profitToday(price: 9, prevClose: 3) == 100 - rates.fee(side: .sell, symbol: stock, amount: 3100))
    }

    @Test func 底仓和分红送股() throws {
        let result = try position([
            trade("20261223", .sell, "3", 100), // 同一天录入顺序在前，底仓仍要先算
            Trade(symbol: stock, day: "20261223", side: .opening, price: 3, shares: 1000),
            Trade(symbol: stock, day: "20261223", side: .adjust, price: 50, shares: 200),
        ])
        #expect(result.shares == 1100 && result.sellable == 1100 && result.sharesBefore == 1200)
        #expect(result.netCost == 3000 - 50 - (300 - rates.fee(side: .sell, symbol: stock, amount: 300)))
    }

    @Test func 没有记录和非法输入() throws {
        #expect(try position([]).shares == 0)
        #expect(throws: LedgerError.invalid) { try position([Trade(symbol: stock, day: "20261223", side: .buy, price: -1, shares: 100)]) }
    }

    @Test func 只算自己这只() throws {
        let mixed = [trade("20261222", .buy, "10", 100), trade("20261222", .buy, "4", 300, fund)]
        #expect(try Ledger.position(fund, trades: mixed, marketDay: "20261223", calendarDay: "20261223").shares == 300)
    }
}
