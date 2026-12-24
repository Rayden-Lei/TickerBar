import Foundation

/// 一分钟的分时数据。量和额都是从开盘累计到这一分钟。
public struct MinutePoint: Sendable, Equatable, Codable {
    public let minute: Int
    public let price: Double
    public let volume: Double
    public let amount: Double

    public init(minute: Int, price: Double, volume: Double, amount: Double) {
        self.minute = minute; self.price = price; self.volume = volume; self.amount = amount
    }

    /// 解析 `0930 2.80 87456 24487680.00`，每行是时刻、价格、累计量、累计额。
    /// - A 股 15:00 以后是盘后固定价格交易，不要；港股 16:08 的收盘价算进最后一分钟。
    /// - 上午收盘和下午开盘是同一个交易分钟，留后一条。
    /// - 美股没有累计额，用每分钟的价格乘量累加，算出来的均价只差万分之几。
    /// - 港股指数的量用成交额代替，和报价的口径一致。
    public static func parse(_ rows: [String], of symbol: Symbol) -> [MinutePoint] {
        var result: [MinutePoint] = [], estimated = 0.0, lastVolume = 0.0
        for row in rows {
            let parts = row.split(separator: " ")
            guard parts.count >= 3, symbol.market != .mainland || parts[0] <= "1500", let minute = symbol.market.clock.sessionMinute(String(parts[0])),
                  let price = Double(parts[1]), price > 0, var volume = Double(parts[2]) else { continue }
            estimated += max(0, volume - lastVolume) * price
            lastVolume = volume
            let amount = parts.count > 3 ? Double(parts[3]) : estimated
            guard let amount else { continue }
            if symbol.market == .hongKong, symbol.isIndex { volume = amount }
            let point = MinutePoint(minute: minute, price: price, volume: volume, amount: amount)
            if result.last?.minute == minute { result[result.count - 1] = point } else { result.append(point) }
        }
        return result
    }
}

public struct MinuteSeries: Sendable, Equatable, Codable {
    public let day: String
    public var points: [MinutePoint]

    public init(day: String, points: [MinutePoint]) { self.day = day; self.points = points }

    /// 一个成交量单位是几股，见 `Quote.sharesPerUnit`
    public var sharesPerUnit: Double {
        points.last.map { Quote.sharesPerUnit(volume: $0.volume, amount: $0.amount, price: $0.price) } ?? 100
    }

    /// 均价线。
    public var averages: [Double] {
        let unit = sharesPerUnit
        return points.map { $0.volume > 0 ? $0.amount / $0.volume / unit : $0.price }
    }

    /// 用最新报价补上最后一个点，让曲线在两次分时请求之间也跟着动。
    public mutating func extend(with quote: Quote) {
        guard quote.day == day, !quote.isSuspended, quote.clock >= MarketClock.opening, let minute = quote.symbol.market.clock.sessionMinute(quote.clock),
              minute >= points.last?.minute ?? 0, quote.volume >= points.last?.volume ?? 0 else { return }
        let point = MinutePoint(minute: minute, price: quote.price.double, volume: quote.volume, amount: quote.amount)
        if points.last?.minute == minute { points[points.count - 1] = point } else { points.append(point) }
    }

    /// 每分钟一根量，和同花顺、东财逐分钟的数一致。第一根是集合竞价。
    public func volumeBars(open: Double) -> [VolumeBar] {
        var lastPrice = open, lastVolume = 0.0
        return points.map { point in
            defer { lastPrice = point.price; lastVolume = point.volume }
            return VolumeBar(minute: point.minute, volume: max(0, point.volume - lastVolume), rising: point.price > lastPrice ? 1 : point.price < lastPrice ? -1 : 0)
        }
    }
}

public struct VolumeBar: Sendable, Equatable {
    public let minute: Int
    public let volume: Double
    /// 比上一分钟的价格：1 涨、-1 跌、0 平
    public let rising: Int
}

/// 日 K 的一天。
public struct DayBar: Sendable, Equatable {
    public let day: String
    public let open, close, high, low, volume: Double

    public init(day: String, open: Double, close: Double, high: Double, low: Double, volume: Double) {
        self.day = day; self.open = open; self.close = close; self.high = high; self.low = low; self.volume = volume
    }
}

public enum Indicator {
    /// 前 n-1 天数据不够，返回 nil。
    public static func movingAverage(_ values: [Double], _ span: Int) -> [Double?] {
        var sum = 0.0
        return values.indices.map { index in
            sum += values[index]
            if index >= span { sum -= values[index - span] }
            return index >= span - 1 ? sum / Double(span) : nil
        }
    }

    public struct MACD: Sendable, Equatable {
        public let dif, dea: [Double]
        /// 柱子，按国内软件的习惯乘 2。
        public let bars: [Double]
    }

    public static func macd(_ closes: [Double], fast: Int = 12, slow: Int = 26, signal: Int = 9) -> MACD {
        func ema(_ values: [Double], _ span: Int) -> [Double] {
            var last: Double?
            return values.map { value in
                let next = last.map { ($0 * Double(span - 1) + value * 2) / Double(span + 1) } ?? value
                last = next
                return next
            }
        }
        let dif = zip(ema(closes, fast), ema(closes, slow)).map { $0 - $1 }
        let dea = ema(dif, signal)
        return MACD(dif: dif, dea: dea, bars: zip(dif, dea).map { ($0 - $1) * 2 })
    }
}
