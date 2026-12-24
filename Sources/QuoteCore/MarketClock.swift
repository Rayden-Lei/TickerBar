import Foundation

public enum Market: Sendable, CaseIterable {
    case mainland, hongKong, america

    public var clock: MarketClock {
        switch self {
        case .mainland: .mainland
        case .hongKong: .hongKong
        case .america: .america
        }
    }

    public var name: String {
        switch self {
        case .mainland: "A股"
        case .hongKong: "港股"
        case .america: "美股"
        }
    }

    /// 气泡里拿来对照的指数
    public var benchmark: (symbol: Symbol, name: String) {
        switch self {
        case .mainland: (.shanghai, "大盘")
        case .hongKong: (.hangSeng, "恒指")
        case .america: (.nasdaq, "纳指")
        }
    }
}

/// 一个市场的交易时间。所有日期、时刻都按那个市场的时区，和 Mac 自己的时区无关，夏令时由系统处理。
/// 半天市和节假日不写死：半天市只是多问几次，节假日靠行情返回的日期判断。
public struct MarketClock: Sendable {
    public enum Phase: Sendable { case closed, auction, trading, lunch }

    /// 一段连续交易，单位是当天第几分钟
    struct Session: Sendable { let start, end: Int; var length: Int { end - start } }

    /// 三个市场都是 9:30 开始连续交易
    static let opening = "093000"
    public static let mainland = MarketClock("Asia/Shanghai", auction: 9 * 60 + 15, [Session(start: 570, end: 690), Session(start: 780, end: 900)], settled: "150000", patience: 10)
    /// 16:00 之后还有收盘竞价，16:08 左右才出收盘价
    public static let hongKong = MarketClock("Asia/Hong_Kong", auction: 9 * 60, [Session(start: 570, end: 720), Session(start: 780, end: 960)], settled: "160800", patience: 20)
    public static let america = MarketClock("America/New_York", auction: nil, [Session(start: 570, end: 960)], settled: "160000", patience: 10)

    public let zone: TimeZone
    private let calendar: Calendar
    private let auction: Int?
    private let sessions: [Session]
    /// 行情时刻到了这里，价格就是收盘价
    private let settled: String
    /// 收盘后最多等几分钟收盘价
    private let patience: Int
    /// 一天有几个交易分钟：A 股 240，港股 330，美股 390
    public let dayMinutes: Int

    private init(_ zone: String, auction: Int?, _ sessions: [Session], settled: String, patience: Int) {
        self.zone = TimeZone(identifier: zone)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = self.zone
        self.calendar = calendar; self.auction = auction; self.sessions = sessions; self.settled = settled; self.patience = patience
        dayMinutes = sessions.reduce(0) { $0 + $1.length }
    }

    private func isWeekday(_ date: Date) -> Bool { (2...6).contains(calendar.component(.weekday, from: date)) }

    private func minuteOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    /// 只看星期和钟点
    public func phase(at date: Date) -> Phase {
        guard isWeekday(date) else { return .closed }
        let now = minuteOfDay(date)
        if let auction, auction <= now, now < sessions[0].start { return .auction }
        if sessions.contains(where: { $0.start <= now && now < $0.end }) { return .trading }
        return now >= sessions[0].end && now < sessions.last!.start ? .lunch : .closed
    }

    /// 工作日还没到开盘的时候
    public func isBeforeOpen(_ date: Date) -> Bool { isWeekday(date) && minuteOfDay(date) < sessions[0].start }

    /// 刚收盘，但收盘价还没出来，要接着问
    public func isWaitingClose(_ quote: Quote, now: Date) -> Bool {
        let past = minuteOfDay(now) - sessions.last!.end
        return isWeekday(now) && (0..<patience).contains(past) && quote.day == day(of: now) && quote.clock < settled
    }

    /// 手里的价格是不是今天的收盘价。半天市的行情时刻到不了平时的收盘时间，过半小时就当它是。
    public func isSettled(_ quote: Quote, now: Date) -> Bool {
        let past = minuteOfDay(now) - sessions.last!.end
        return past >= 0 && quote.day == day(of: now) && (quote.clock >= settled || past >= 30)
    }

    /// `20261223`
    public func day(of date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year!, parts.month!, parts.day!)
    }

    /// `150000`
    public func clock(of date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d%02d%02d", parts.hour!, parts.minute!, parts.second!)
    }

    /// 手打的日期 → `20261223`。认 `12-23`、`12/23`、`1223`、`2026-12-23`、`20261223`；没写年份就取最近的那个。不存在的日期返回 nil。
    public func day(typed text: String, now: Date) -> String? {
        var numbers = text.split { !$0.isASCII || !$0.isNumber }.map(String.init)
        if numbers.count == 1, let whole = numbers.first {
            if whole.count == 4 { numbers = [String(whole.prefix(2)), String(whole.suffix(2))] }
            else if whole.count == 8 { numbers = [String(whole.prefix(4)), String(whole.dropFirst(4).prefix(2)), String(whole.suffix(2))] }
        }
        let parts = numbers.compactMap { Int($0) }, today = day(of: now)
        guard parts.count == numbers.count, parts.count == 2 || (parts.count == 3 && numbers[0].count == 4) else { return nil }
        let month = parts[parts.count - 2], date = parts[parts.count - 1]
        func make(_ year: Int) -> String? {
            let wanted = DateComponents(year: year, month: month, day: date)
            guard (1...12).contains(month), wanted.isValidDate(in: calendar) else { return nil }
            return String(format: "%04d%02d%02d", year, month, date)
        }
        if parts.count == 3 { return make(parts[0]) }
        let year = Int(today.prefix(4))!
        // 一月份补记去年十二月的
        if let thisYear = make(year), thisYear <= today { return thisYear }
        return make(year - 1)
    }

    private func split(_ clock: String) -> Int? {
        guard clock.count >= 4, let hour = Int(clock.prefix(2)), let minute = Int(clock.dropFirst(2).prefix(2)) else { return nil }
        return hour * 60 + minute
    }

    /// `HHmm` 或 `HHmmss` 对应第几个交易分钟。开盘前是 0，午休停在上午收盘那一分钟，收盘后停在最后。
    public func sessionMinute(_ clock: String) -> Int? {
        guard let total = split(clock) else { return nil }
        var passed = 0
        for session in sessions {
            if total <= session.start { return passed }
            if total <= session.end { return passed + total - session.start }
            passed += session.length
        }
        return passed
    }

    /// 精确到秒的交易分钟，比量能时用，免得开盘不久差半分钟就偏好几个百分点。
    public func sessionProgress(_ clock: String) -> Double? {
        guard let total = split(clock), let minute = sessionMinute(clock) else { return nil }
        guard clock.count == 6, let seconds = Double(clock.suffix(2)), sessions.contains(where: { $0.start <= total && total < $0.end }) else { return Double(minute) }
        return Double(minute) + seconds / 60
    }

    /// 第几个交易分钟对应的钟点，`10:47`
    public func label(minute: Int) -> String {
        var rest = minute
        for session in sessions {
            if rest <= session.length { return Self.text(session.start + rest) }
            rest -= session.length
        }
        return Self.text(sessions.last!.end)
    }

    /// 午休在第几个交易分钟，以及图上怎么写。美股没有午休。
    public var lunch: (minute: Int, label: String)? {
        sessions.count > 1 ? (sessions[0].length, Self.text(sessions[0].end) + " / " + Self.text(sessions[1].start)) : nil
    }

    private static func text(_ total: Int) -> String { String(format: "%02d:%02d", total / 60, total % 60) }
}
