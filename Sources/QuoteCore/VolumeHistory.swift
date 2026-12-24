import Foundation

/// 前几天每几分钟的成交量（或成交额），用来和今天同一时间比量能。
public struct VolumeHistory: Sendable, Equatable {
    /// 日期 → 每根线，`minute` 是这根线结束时的交易分钟。
    public let days: [String: [Bar]]
    /// 一根线是几分钟
    private let span: Double
    /// 除了昨天，还和前几天的平均比。A 股 5 天；港美股的接口连今天只给 5 天，所以是 4 天
    public let averageDays: Int

    public struct Bar: Sendable, Equatable {
        public let minute: Int
        public let value: Double
        public init(minute: Int, value: Double) { self.minute = minute; self.value = value }
    }

    public init(days: [String: [Bar]], span: Int = 5, averageDays: Int = 5) {
        self.days = days; self.span = Double(span); self.averageDays = averageDays
    }

    /// 某天到第 `minute` 分钟为止的累计值。落在一根线中间时按比例折算。
    func total(_ day: String, upTo minute: Double) -> Double {
        var sum = 0.0
        for bar in days[day] ?? [] {
            let end = Double(bar.minute), start = end - span
            if end <= minute { sum += bar.value }
            else if start < minute { sum += bar.value * (minute - start) / span }
        }
        return sum
    }

    public struct Baseline: Sendable, Equatable {
        public let yesterday: Double
        /// 前几个交易日平均，不含今天。天数不够为 nil。
        public let average: Double?
    }

    /// 开盘头 5 分钟不比：第一根线里混着集合竞价的量，按比例折算会严重失真。
    public func baseline(before today: String, minute: Double) -> Baseline? {
        let past = days.keys.filter { $0 < today }.sorted(by: >)
        guard minute >= 5, let last = past.first else { return nil }
        let yesterday = total(last, upTo: minute)
        guard yesterday > 0 else { return nil }
        let recent = past.prefix(averageDays).map { total($0, upTo: minute) }
        return Baseline(yesterday: yesterday, average: recent.count == averageDays ? recent.reduce(0, +) / Double(averageDays) : nil)
    }
}
