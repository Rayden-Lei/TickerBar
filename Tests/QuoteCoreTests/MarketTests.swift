import Foundation
import Testing
@testable import QuoteCore

/// 上海时间，如 `at("2026-12-23 09:29:59")`
func at(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "Asia/Shanghai"); formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter.date(from: text)!
}

func quote(_ price: String, clock: String, day: String = "20261223", volume: Double = 1000, amount: Double = 1000, halted: Bool = false) -> Quote {
    Quote(symbol: Symbol("sz000002")!, name: "测试", price: Decimal(string: price)!, prevClose: 3, open: 3, high: 3, low: 3, digits: 2,
          volume: volume, amount: amount, day: day, clock: clock, isSuspended: halted)
}

struct ClockTests {
    @Test func 时段边界() {
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 09:14:59")) == .closed)
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 09:29:59")) == .auction)
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 09:30:00")) == .trading)
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 11:30:00")) == .lunch)
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 13:00:00")) == .trading)
        #expect(MarketClock.mainland.phase(at: at("2026-12-23 15:00:00")) == .closed)
        #expect(MarketClock.mainland.phase(at: at("2026-12-26 10:00:00")) == .closed) // 周六
    }

    @Test func 交易分钟() {
        #expect(["0915", "0930", "1047", "1130", "1215", "1300", "1301", "1500", "152030"].map(MarketClock.mainland.sessionMinute) == [0, 0, 77, 120, 120, 120, 121, 240, 240])
        #expect(MarketClock.mainland.sessionProgress("094530") == 15.5 && MarketClock.mainland.sessionProgress("121530") == 120 && MarketClock.mainland.sessionProgress("150003") == 240)
        #expect(MarketClock.mainland.sessionMinute("9") == nil)
        #expect(MarketClock.mainland.label(minute: 77) == "10:47" && MarketClock.mainland.label(minute: 121) == "13:01")
    }
}

struct TypedDayTests {
    func day(_ text: String, _ now: String = "2026-12-23 10:00:00") -> String? { MarketClock.mainland.day(typed: text, now: at(now)) }

    @Test func 认得几种写法() {
        for text in ["12-15", "12/15", "12.15", "1215", "2026-12-15", "20261215", " 12-15 "] { #expect(day(text) == "20261215", "\(text)") }
        #expect(day("1-5") == "20260105")
    }

    @Test func 没写年份取最近的() {
        #expect(day("12-24") == "20251224" && day("12-30", "2027-01-04 10:00:00") == "20261230")
        #expect(day("2-29") == nil && day("2024-2-29") == "20240229") // 今年和去年都没有
    }

    @Test func 写错的不认() {
        for text in ["", "13-01", "12-32", "2-30", "abc", "12", "123", "26-12-15", "1-2-3-4", "0-0"] { #expect(day(text) == nil, "\(text)") }
    }
}

/// 港股、美股和 A 股不一样的地方
struct AbroadTests {
    let hongKong = MarketClock.hongKong, america = MarketClock.america

    @Test func 港股时段() {
        #expect(hongKong.dayMinutes == 330 && hongKong.phase(at: at("2026-12-23 11:45:00")) == .trading)
        #expect(hongKong.phase(at: at("2026-12-23 12:00:00")) == .lunch && hongKong.phase(at: at("2026-12-23 15:30:00")) == .trading && hongKong.phase(at: at("2026-12-23 16:00:00")) == .closed)
        #expect(["0930", "1200", "1300", "1301", "1600", "1608"].map(hongKong.sessionMinute) == [0, 150, 150, 151, 330, 330])
        #expect(hongKong.label(minute: 150) == "12:00" && hongKong.label(minute: 151) == "13:01" && hongKong.lunch?.label == "12:00 / 13:00")
    }

    @Test func 美股按美东时间并处理夏令时() {
        #expect(america.dayMinutes == 390 && america.lunch == nil)
        // 冬令时 22:30 开盘，夏令时 21:30
        #expect(america.phase(at: at("2026-12-23 22:29:59")) == .closed && america.phase(at: at("2026-12-23 22:30:00")) == .trading)
        #expect(america.phase(at: at("2026-07-08 21:30:00")) == .trading && america.phase(at: at("2026-07-09 04:00:00")) == .closed)
        // 北京周六凌晨还是美东周五
        #expect(america.phase(at: at("2026-12-19 03:00:00")) == .trading && america.day(of: at("2026-12-19 03:00:00")) == "20261218")
        #expect(america.isBeforeOpen(at("2026-12-23 17:00:00")) && !america.isBeforeOpen(at("2026-12-26 20:00:00")))
        #expect(america.label(minute: 195) == "12:45" && america.sessionMinute("171559") == 390)
    }

    @Test func 代码() {
        #expect(Symbol("hk00700")?.code == "00700" && Symbol("hkHSTECH")?.isIndex == true && Symbol("hk00700")?.isIndex == false)
        let apple = Symbol("usaapl.oq")!
        #expect(apple.id == "usAAPL.OQ" && apple.quoteID == "usAAPL" && apple.code == "AAPL" && apple.market == .america && !apple.isIndex)
        #expect(Symbol("usBRK.B.N")?.quoteID == "usBRK.B" && Symbol("us.IXIC") == .nasdaq && Symbol.nasdaq.isIndex && Symbol.nasdaq.quoteID == "usIXIC")
        for bad in ["hk700", "us", "hk", "us.", "hk腾讯", "jp7203", "us1"] { #expect(Symbol(bad) == nil, "\(bad)") }
        #expect(!Symbol("hk51800")!.isFund && Symbol.hangSeng.isFixedIndex && !Symbol("sh000688")!.isFixedIndex)
    }

    @Test func 美股分时没有成交额就估算均价() {
        let apple = Symbol("usAAPL.OQ")!, points = MinutePoint.parse(["0930 10 100", "0931 20 200", "1600 20 300"], of: apple)
        #expect(points.map(\.minute) == [0, 1, 390] && points.map(\.amount) == [1000, 3000, 5000])
        #expect(MinuteSeries(day: "d", points: points).averages[1] == 15)
    }

    @Test func 港股收盘竞价算进最后一分钟而且指数用成交额() {
        let rows = ["1559 3597.98 6510134 65101337677", "1608 3592.58 6766354 67663538061"]
        let points = MinutePoint.parse(rows, of: Symbol("hkHSTECH")!)
        #expect(points.map(\.minute) == [329, 330] && points[1].volume == 67_663_538_061)
        #expect(MinutePoint.parse(["1559 360 100 36000", "1608 361 300 108200"], of: Symbol("hk00700")!)[1].volume == 300)
    }

    func quote(_ id: String, _ price: String, day: String, clock: String) -> Quote {
        Quote(symbol: Symbol(id)!, name: "测试", price: Decimal(string: price)!, prevClose: 3, open: 3, high: 3, low: 3, digits: 2, volume: 1, amount: 1, day: day, clock: clock)
    }

    @Test func 港美股提醒按当地时间() {
        let rise = PriceAlert(symbol: Symbol("usAAPL.OQ")!, kind: .rise, price: 300)
        #expect(rise.shouldFire(quote: quote("usAAPL.OQ", "301", day: "20261222", clock: "110000"), now: at("2026-12-23 00:00:00")))
        #expect(!rise.shouldFire(quote: quote("usAAPL.OQ", "301", day: "20261222", clock: "160001"), now: at("2026-12-23 10:00:00")))
        let close = PriceAlert(symbol: Symbol("hk00700")!, kind: .closeBelow, price: 300)
        #expect(!close.shouldFire(quote: quote("hk00700", "290", day: "20261223", clock: "160005"), now: at("2026-12-23 16:01:00"))) // 收盘竞价还没完
        #expect(close.shouldFire(quote: quote("hk00700", "290", day: "20261223", clock: "160814"), now: at("2026-12-23 16:09:00")))
        // 半天市，行情停在中午
        #expect(close.shouldFire(quote: quote("hk00700", "290", day: "20261224", clock: "120830"), now: at("2026-12-24 16:31:00")))
    }

    @Test func 一分钟一根也能比量能() throws {
        let day = (0...390).map { VolumeHistory.Bar(minute: $0, value: 10) }
        let data = VolumeHistory(days: ["20261222": day, "20261221": day, "20261218": day, "20261217": day], span: 1, averageDays: 4)
        let base = try #require(data.baseline(before: "20261223", minute: 60.5))
        #expect(base.yesterday == 615 && base.average == 615)
    }
}

struct SeriesTests {
    let rows = ["0930 2.80 100 28000", "0931 2.86 300 85200", "1130 2.90 400 114200", "1300 2.91 410 117110", "1500 2.78 500 142130", "1501 2.78 600 170000", "坏 数据", "1402 0 1 1"]

    @Test func 分时去掉盘后并合并午休() {
        let points = MinutePoint.parse(rows, of: Symbol("sz000002")!)
        #expect(points.map(\.minute) == [0, 1, 120, 240])
        #expect(points[2].price == 2.91)
        #expect(MinutePoint.parse([], of: Symbol("sz000002")!).isEmpty)
    }

    @Test func 均价按单位换算() {
        #expect(MinuteSeries(day: "d", points: MinutePoint.parse(rows, of: Symbol("sz000002")!)).averages[0] == 2.8)
        // 科创板的量以股为单位
        let star = MinuteSeries(day: "d", points: [MinutePoint(minute: 0, price: 895, volume: 1000, amount: 895_000)])
        #expect(star.sharesPerUnit == 1 && star.averages[0] == 895)
        #expect(MinuteSeries(day: "d", points: []).averages.isEmpty)
    }

    @Test func 用报价补最后一点() {
        var series = MinuteSeries(day: "20261223", points: [MinutePoint(minute: 10, price: 3, volume: 900, amount: 900)])
        series.extend(with: quote("3.1", clock: "094130"))
        #expect(series.points.map(\.minute) == [10, 11] && series.points[1].price == 3.1)
        series.extend(with: quote("3.2", clock: "094150"))
        #expect(series.points.count == 2 && series.points[1].price == 3.2)
        series.extend(with: quote("9", clock: "094200", day: "20261222")) // 不是同一天
        series.extend(with: quote("9", clock: "093500")) // 比已有的旧
        series.extend(with: quote("9", clock: "094300", halted: true))
        #expect(series.points.count == 2)
    }

    @Test func 每分钟一根量() {
        let points = [(0, 3.0, 10.0), (1, 3.1, 30), (3, 3.2, 60), (4, 3.0, 100), (240, 3.0, 150)].map { MinutePoint(minute: $0.0, price: $0.1, volume: $0.2, amount: 0) }
        let bars = MinuteSeries(day: "d", points: points).volumeBars(open: 3)
        #expect(bars == [VolumeBar(minute: 0, volume: 10, rising: 0), VolumeBar(minute: 1, volume: 20, rising: 1), VolumeBar(minute: 3, volume: 30, rising: 1),
                         VolumeBar(minute: 4, volume: 40, rising: -1), VolumeBar(minute: 240, volume: 50, rising: 0)])
        #expect(MinuteSeries(day: "d", points: []).volumeBars(open: 3).isEmpty)
    }

    @Test func 指标() {
        #expect(Indicator.movingAverage([1, 2, 3, 4], 3) == [nil, nil, 2, 3])
        let macd = Indicator.macd([10, 10.2, 10.1, 10.5, 10.4, 10.8, 11, 10.9])
        #expect(abs(macd.dif.last! - 0.2002590457) < 1e-9 && abs(macd.dea.last! - 0.0970276805) < 1e-9 && abs(macd.bars.last! - 0.2064627302) < 1e-9)
        #expect(Indicator.macd([]).bars.isEmpty)
    }
}

struct VolumeHistoryTests {
    /// 每天 48 根，每根的量都一样
    func history(_ perBar: [String: Double]) -> VolumeHistory {
        VolumeHistory(days: perBar.mapValues { value in (1...48).map { .init(minute: $0 * 5, value: value) } })
    }

    @Test func 同一时间比并排除今天() throws {
        let data = history(["20261223": 999, "20261222": 20, "20261221": 10, "20261218": 10, "20261217": 10, "20261216": 10, "20261215": 5000])
        let base = try #require(data.baseline(before: "20261223", minute: 62))
        #expect(base.yesterday == 20 * 12.4) // 12 根整的加 2/5 根
        #expect(abs(base.average! - 12 * 12.4) < 1e-9)
        #expect(data.baseline(before: "20261223", minute: 240)?.yesterday == 960)
    }

    @Test func 数据不够时不硬算() {
        #expect(history(["20261222": 20]).baseline(before: "20261223", minute: 60)?.average == nil)
        #expect(history(["20261222": 20]).baseline(before: "20261223", minute: 4) == nil)
        #expect(history(["20261223": 20]).baseline(before: "20261223", minute: 60) == nil)
        #expect(history(["20261222": 0]).baseline(before: "20261223", minute: 60) == nil)
    }
}

struct AlertTests {
    let symbol = Symbol("sz000002")!
    func alert(_ kind: PriceAlert.Kind, _ price: String, fired: String? = nil, on: Bool = true) -> PriceAlert {
        PriceAlert(symbol: symbol, kind: kind, price: Decimal(string: price)!, isOn: on, firedDay: fired)
    }

    @Test func 涨到跌到() {
        let now = at("2026-12-23 10:00:00")
        #expect(alert(.rise, "2.88").shouldFire(quote: quote("2.88", clock: "100000"), now: now))
        #expect(!alert(.rise, "2.88").shouldFire(quote: quote("2.87", clock: "100000"), now: now))
        #expect(alert(.fall, "2.70").shouldFire(quote: quote("2.70", clock: "100000"), now: now))
    }

    @Test func 不该响的情况() {
        let now = at("2026-12-23 10:00:00"), hit = quote("3", clock: "100000")
        #expect(!alert(.rise, "2.88", fired: "20261223").shouldFire(quote: hit, now: now)) // 今天响过
        #expect(alert(.rise, "2.88", fired: "20261222").shouldFire(quote: hit, now: now)) // 昨天响过，今天可以
        #expect(!alert(.rise, "2.88", on: false).shouldFire(quote: hit, now: now))
        #expect(!alert(.rise, "2.88").shouldFire(quote: quote("3", clock: "150000", day: "20261222"), now: now)) // 节假日的旧行情
        #expect(!alert(.rise, "2.88").shouldFire(quote: quote("3", clock: "100000", halted: true), now: now))
        #expect(!alert(.rise, "2.88").shouldFire(quote: quote("3", clock: "092000"), now: at("2026-12-23 09:20:00"))) // 集合竞价
        #expect(!alert(.rise, "2.88").shouldFire(quote: quote("3", clock: "150000"), now: at("2026-12-23 20:00:00"))) // 收盘后才打开
    }

    @Test func 收盘低于只在收盘后判断() {
        let rule = alert(.closeBelow, "2.70")
        #expect(!rule.shouldFire(quote: quote("2.60", clock: "145900"), now: at("2026-12-23 14:59:00")))
        #expect(!rule.shouldFire(quote: quote("2.60", clock: "145957"), now: at("2026-12-23 15:00:01"))) // 收盘价还没到
        #expect(rule.shouldFire(quote: quote("2.69", clock: "150003"), now: at("2026-12-23 15:00:05")))
        #expect(!rule.shouldFire(quote: quote("2.70", clock: "150003"), now: at("2026-12-23 15:00:05")))
    }

    @Test func 距离() throws {
        #expect(abs(try #require(alert(.rise, "2.88").gap(quote("2.78", clock: "100000"))) - 3.597) < 0.001)
        #expect(alert(.rise, "2.88").gap(quote("3", clock: "100000")) == 0)
        // 昨收 3 元，跌到 2.97 是 -1%，离 3% 还差 2
        #expect(abs(try #require(alert(.percent, "3").gap(quote("2.97", clock: "100000"))) - 2) < 1e-9)
        #expect(alert(.swing, "2").gap(quote("2.97", clock: "100000")) == nil)
    }

    @Test func 涨跌幅两个方向都算() {
        let now = at("2026-12-23 10:00:00"), rule = alert(.percent, "3")
        for (price, fires) in [("3.09", true), ("3.08", false), ("2.91", true), ("2.92", false), ("3", false)] {
            #expect(rule.shouldFire(quote: quote(price, clock: "100000"), now: now) == fires, "\(price)")
        }
        #expect(!rule.shouldFire(quote: quote("3.2", clock: "092000"), now: at("2026-12-23 09:20:00"))) // 集合竞价
        #expect(!rule.shouldFire(quote: quote("3.2", clock: "150000", day: "20261222"), now: now)) // 节假日的旧行情
        #expect(!alert(.percent, "3", on: false).shouldFire(quote: quote("3.2", clock: "100000"), now: now))
    }

    @Test func 涨跌幅响过后同方向不再响反方向照响() {
        let now = at("2026-12-23 10:00:00"), up = quote("3.12", clock: "100000"), down = quote("2.88", clock: "100000")
        var rule = alert(.percent, "3")
        rule.markFired(quote: up, now: now)
        #expect(!rule.shouldFire(quote: up, now: now) && rule.shouldFire(quote: down, now: now))
        rule.markFired(quote: down, now: now)
        #expect(!rule.shouldFire(quote: down, now: now))
        #expect(rule.shouldFire(quote: quote("2.88", clock: "100000", day: "20261224"), now: at("2026-12-24 10:00:00"))) // 第二天重新算
    }

    /// 从 10:00:00 起，按 (第几秒, 价格) 喂进去，返回最后一刻的涨跌
    func swing(_ steps: [(Double, String)], since: Double? = nil) -> Double? {
        let start = at("2026-12-23 10:00:00")
        var trail = PriceTrail()
        for (second, price) in steps { trail.add(quote(price, clock: "100000"), at: start.addingTimeInterval(second)) }
        return trail.swing(since: since.map(start.addingTimeInterval), now: start.addingTimeInterval(steps.last?.0 ?? 0))
    }

    @Test func 急涨跌只看最近五分钟() throws {
        #expect(abs(try #require(swing([(0, "3"), (60, "3.06")])) - 2) < 1e-9)
        #expect(abs(try #require(swing([(0, "3"), (60, "2.94")])) + 2) < 1e-9)
        #expect(abs(try #require(swing([(0, "3"), (300, "3.06")])) - 2) < 1e-9) // 正好 5 分钟还算
        #expect(swing([(0, "3"), (301, "3.06")]) == 0) // 超过 5 分钟，慢慢涨的不算
        #expect(abs(try #require(swing([(0, "3"), (60, "2.94"), (120, "3")])) - 2.0408) < 0.001) // 先跌后拉回，按最低价算
        #expect(swing([]) == nil && swing([(0, "3")]) == 0)
    }

    @Test func 急涨跌响过后从那一刻重新算() throws {
        let steps = [(0.0, "3"), (60, "3.06"), (63, "3.06")]
        #expect(swing(steps, since: 60) == 0)
        #expect(abs(try #require(swing(steps + [(90, "3.1212")], since: 60)) - 2) < 1e-9) // 再涨 2% 再响
        #expect(try #require(swing(steps + [(90, "2.99")], since: 60)) < -2) // 掉头也响
        let now = at("2026-12-23 10:01:00"), rule = alert(.swing, "2", fired: "20261223"), hit = quote("3.06", clock: "100100")
        #expect(rule.shouldFire(quote: hit, swing: 2, now: now) && rule.shouldFire(quote: hit, swing: -2.5, now: now)) // 当天响过也能再响
        #expect(!rule.shouldFire(quote: hit, swing: 1.99, now: now) && !rule.shouldFire(quote: hit, now: now))
    }

    @Test func 急涨跌不收竞价停牌和旧行情的价格() {
        var trail = PriceTrail()
        trail.add(quote("2.5", clock: "092000"), at: at("2026-12-23 09:29:00"))
        trail.add(quote("2.5", clock: "092500"), at: at("2026-12-23 09:30:01")) // 已经开盘，行情还是竞价的
        trail.add(quote("2.5", clock: "150000", day: "20261222"), at: at("2026-12-23 09:30:03"))
        trail.add(quote("2.5", clock: "093000", halted: true), at: at("2026-12-23 09:30:04"))
        #expect(trail.swing(since: nil, now: at("2026-12-23 09:30:05")) == nil)
    }

    @Test func 提醒的文字() {
        let up = quote("3.0963", clock: "100000"), down = quote("2.88", clock: "100000")
        #expect(PriceAlert.Kind.allCases.map { alert($0, "2.5").title(digits: 2) } == ["涨到 2.50", "跌到 2.50", "收盘低于 2.50", "涨跌超 2.5%", "5 分钟涨跌超 2.5%"])
        #expect(alert(.rise, "2.88").message(quote: up) == "涨到 2.88")
        #expect(alert(.percent, "3").message(quote: up) == "今天涨 3.21%" && alert(.percent, "3").message(quote: down) == "今天跌 4.00%")
        #expect(alert(.swing, "2").message(quote: up, swing: 2.14) == "5 分钟涨 2.14%" && alert(.swing, "2").message(quote: up, swing: -2.14) == "5 分钟跌 2.14%")
    }

    @Test func 旧提醒没有新字段也能读() throws {
        let text = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","symbol":"sz000002","kind":"rise","price":2.88,"isOn":true}"#
        let old = try JSONDecoder().decode(PriceAlert.self, from: Data(text.utf8))
        #expect(old.kind == .rise && old.firedAt == nil && old.firedUp == nil)
        var rule = alert(.percent, "3")
        rule.markFired(quote: quote("3.12", clock: "100000"), now: at("2026-12-23 10:00:00"))
        #expect(try JSONDecoder().decode(PriceAlert.self, from: JSONEncoder().encode(rule)) == rule)
    }
}
