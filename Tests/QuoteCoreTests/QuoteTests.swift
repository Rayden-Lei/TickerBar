import Foundation
import Testing
@testable import QuoteCore

private let stockLine = #"v_sz000002="51~测试股份~000002~2.78~2.91~2.80~3267088~1484227~1782861~2.78~3425~2.77~14281~2.76~16202~2.75~13973~2.74~5362~2.79~2600~2.80~7467~2.81~2803~2.82~2438~2.83~3060~~20261223150003~-0.13~-4.47~2.91~2.77~2.78/3267088/923747015~3267088~92375~13.95~-212.23~~2.91~2.77~4.81~65.13~65.48~0.70~3.20~2.62~1.49";"#
private let etfLine = #"v_sh510300="1~沪深300ETF华泰柏瑞~510300~4.003~4.032~4.028~14516112~4147969~10368143~4.003~1809~0.000~0~0.000~0~0.000~0~0.000~0~0.000~0~0.000~0~0.000~0~0.000~0~0.000~0~~20261223152059~-0.029~-0.72~4.041~3.993~4.003/14516112/5832405519~14516112~583241~2.16~~~4.041~3.993~1.19~2695.38~2695.38~0.00~4.435~3.629~0.59";"#
private let indexLine = #"v_sh000001="1~上证指数~000001~3578.63~3603.06~3592.74~395535632~0~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~~20261223160027~-24.43~-0.68~3606.91~3568.37~3578.63/395535632/591529821012~395535632~59152982~0.81~16.30~~3606.91~3568.37~1.07~565433.23~626859.30~0.00~-1~-1~0.96";"#
private let haltedLine = #"v_sz000004="51~国华退~000004~0.00~0.51~0.00~0~0~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~0.00~0~~20261223090000~0.00~0.00~0.00~0.00~0.51/0/0~0~0~0.00~2.48~D~0.00~0.00~0.00~0.64~0.68~0.78~-1~-1~0.00";"#

struct QuoteParsing {
    @Test func 股票字段() throws {
        let quote = try #require(QuoteParser.parse(stockLine)[Symbol("sz000002")!])
        #expect(quote.name == "测试股份")
        #expect(quote.price == Decimal(string: "2.78"))
        #expect(quote.change == Decimal(string: "-0.13"))
        #expect(Format.signed(quote.percent, 2, "%") == "−4.47%")
        #expect(quote.digits == 2 && quote.amount == 923_747_015 && quote.turnover == 13.95)
        #expect(quote.limitUp == Decimal(string: "3.20") && quote.limitDown == Decimal(string: "2.62"))
        #expect(quote.day == "20261223" && quote.clock == "150003" && !quote.isSuspended)
        #expect(quote.lots == 3_267_088 && quote.volumeText == "量 327 万手")
    }

    @Test func 基金三位小数且名字缩短() throws {
        let quote = try #require(QuoteParser.parse(etfLine)[Symbol("sh510300")!])
        #expect(quote.digits == 3 && Format.fixed(quote.price, quote.digits) == "4.003")
        #expect(quote.shortName == "沪深300ETF")
        #expect(quote.symbol.isFund && !quote.symbol.isIndex)
    }

    @Test func 指数没有涨跌停和换手() throws {
        let quote = try #require(QuoteParser.parse(indexLine)[.shanghai])
        #expect(quote.limitUp == nil && quote.limitDown == nil && quote.turnover == nil)
        #expect(Format.tightPrice(quote) == "3579")
    }

    @Test func 停牌价格为零时用昨收() throws {
        let quote = try #require(QuoteParser.parse(haltedLine)[Symbol("sz000004")!])
        #expect(quote.isSuspended && quote.price == Decimal(string: "0.51") && quote.percent == 0)
    }

    /// 按真实返回的格子拼一行，只填用得到的
    func abroad(_ key: String, _ cells: [Int: String]) -> String { "v_\(key)=\"" + (0..<78).map { cells[$0] ?? "" }.joined(separator: "~") + "\"" }

    @Test func 港股字段() throws {
        let line = abroad("hk00700", [1: "腾讯控股", 2: "00700", 3: "360.600", 4: "344.600", 5: "351.600", 6: "39753549.0", 30: "2026/12/23 16:08:14", 33: "368.000", 34: "350.200", 37: "14334497268.158", 39: "13.17", 45: "32780.5526", 59: "0.44"])
        let quote = try #require(QuoteParser.parse(line)[Symbol("hk00700")!])
        #expect(Format.signed(quote.percent, 2, "%") == "+4.64%" && Format.fixed(quote.price, quote.digits) == "360.60")
        #expect(quote.day == "20261223" && quote.clock == "160814" && quote.volumeText == "量 3975 万股")
        #expect(quote.turnover == 0.44 && quote.earningsRatio == 13.17 && quote.marketValue.map(Format.money) == "3.28 万亿" && quote.limitUp == nil)
        let small = try #require(QuoteParser.parse(abroad("hk03032", [1: "恒生科技ETF", 3: "3.590", 4: "3.546", 30: "2026/12/23 16:08:14"])).values.first)
        #expect(small.digits == 3)
    }

    @Test func 港股指数的成交额单位是万() throws {
        let quote = try #require(QuoteParser.parse(abroad("hkHSTECH", [1: "恒生科技指数", 3: "3592.580", 4: "3545.740", 6: "6766353.8061", 30: "2026/12/23 16:08:32", 37: "6766353.806"])).values.first)
        #expect(quote.volumeText == "成交 677 亿" && quote.shortName == "恒生科技" && quote.volume == quote.amount)
    }

    @Test func 美股代码取自第二格() throws {
        let text = abroad("usAAPL", [1: "苹果", 2: "AAPL.OQ", 3: "341.54", 4: "342.01", 6: "32543793", 30: "2026-12-22 16:00:01", 37: "11132113010", 38: "0.22", 39: "38.03", 45: "49633.21440"]) + ";\n"
            + abroad("usIXIC", [1: "纳斯达克", 2: ".IXIC", 3: "24745.98", 4: "25017.28", 6: "7031039805", 30: "2026-12-22 17:15:59", 37: "173989967581318"])
        let quotes = QuoteParser.parse(text), apple = try #require(quotes[Symbol("usAAPL.OQ")!]), nasdaq = try #require(quotes[.nasdaq])
        #expect(Format.signed(apple.percent, 2, "%") == "−0.14%" && apple.volumeText == "量 3254 万股" && apple.marketValue.map(Format.money) == "4.96 万亿")
        #expect(nasdaq.amount == 0 && nasdaq.volumeText == "量 70.3 亿股" && Format.signed(nasdaq.percent, 2, "%") == "−1.08%")
    }

    @Test func 坏数据跳过且不影响其他行() {
        let text = "v_sz000001=\"51~平安银行~000001~10.1\";\n" + stockLine + "\nv_pv_none_match=\"1\";\nv_sz399xxx=\"\";"
        #expect(Array(QuoteParser.parse(text).keys) == [Symbol("sz000002")!])
        #expect(QuoteParser.parse("").isEmpty)
    }

    @Test func 北交所和写错的代码不认() {
        #expect(Symbol("SZ000002")?.id == "sz000002")
        for bad in ["bj920799", "000002", "sz00056", "sz00056a", ""] { #expect(Symbol(bad) == nil) }
        #expect(Symbol("sz000001")?.isIndex == false && Symbol("sh000001")?.isIndex == true)
    }
}

struct FormatTests {
    @Test func 正负号和进位() {
        #expect(Format.signed(-0.001, 2, "%") == "0.00%")
        #expect(Format.signed(0.94, 2, "%") == "+0.94%")
        #expect(Format.tightPercent(10.02) == "+10.0%" && Format.tightPercent(-9.99) == "−9.99%")
        #expect(Format.signed(Decimal(string: "-12.345")!, 2) == "−12.35")
    }

    @Test func 金额单位() {
        #expect(Format.money(923_747_015) == "9.24 亿" && Format.money(1.311e12) == "1.31 万亿")
        #expect(Format.signedMoney(-1.2304e11) == "−1230 亿" && Format.signedMoney(4.62e7) == "+4620 万")
    }

    @Test func 成交量单位() {
        #expect(Format.count(8532, "手") == "8532 手" && Format.count(3_267_088, "手") == "327 万手")
        #expect(Format.count(45_600, "手") == "4.56 万手" && Format.count(1.346e8, "手") == "1.35 亿手" && Format.count(0, "手") == "0 手")
    }

    @Test func 科创板的量是股要换成手() {
        let star = Quote(symbol: Symbol("sh688981")!, name: "中芯国际", price: 100, prevClose: 99, open: 99, high: 101, low: 98,
                         digits: 2, volume: 1_000_000, amount: 100_000_000, day: "20261223", clock: "150000")
        #expect(star.lots == 10_000)
    }

    @Test func 代号取两个首字母() {
        #expect(Format.alias(for: "平安银行") == "PA" && Format.alias(for: "沪深300ETF") == "HS")
        #expect(Format.alias(for: "TCL科技") == "TC" && Format.alias(for: "123") == "12")
    }
}
