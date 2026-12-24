import Foundation

public enum Format {
    private static let posix = Locale(identifier: "en_US_POSIX")

    public static func fixed(_ value: Decimal, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).rounded(rule: .toNearestOrAwayFromZero).grouping(.never).locale(posix))
    }

    public static func fixed(_ value: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", locale: posix, value)
    }

    /// 带正负号，负号用等宽的 `−`。四舍五入后是 0 就不带号。
    public static func signed(_ value: Double, _ digits: Int, _ suffix: String = "") -> String {
        let text = fixed(abs(value), digits)
        let sign = Double(text) == 0 ? "" : value > 0 ? "+" : "−"
        return sign + text + suffix
    }

    public static func signed(_ value: Decimal, _ digits: Int) -> String {
        let text = fixed(value.magnitude, digits)
        let sign = Decimal(plain: text) == 0 ? "" : value > 0 ? "+" : "−"
        return sign + text
    }

    /// 图旁边和指标里的价格：上万的指数不写小数，不然挤不下
    public static func compact(_ value: Double, _ digits: Int) -> String { fixed(value, value >= 10000 ? 0 : digits) }

    /// 菜单栏的涨跌幅。涨跌停是五位数，少一位小数才放得下。
    public static func tightPercent(_ value: Double) -> String { signed(value, abs(value) >= 9.995 ? 1 : 2, "%") }

    /// 菜单栏的现价：上千的只显示整数。
    public static func tightPrice(_ quote: Quote) -> String { fixed(quote.price, quote.price >= 1000 ? 0 : quote.digits) }

    /// 元 → `9.24 亿`、`1.31 万亿`，不到一亿用万。
    public static func money(_ yuan: Double) -> String {
        let value = abs(yuan) / 1e8
        if value >= 1e4 { return fixed(value / 1e4, 2) + " 万亿" }
        if value < 1 { return fixed(value * 1e4, 0) + " 万" }
        return threeDigits(value) + " 亿"
    }

    /// 成交量：`8532 手`、`102 万手`、`1.35 亿股`
    public static func count(_ value: Double, _ unit: String) -> String {
        if value < 1e4 { return fixed(value, 0) + " " + unit }
        return value < 1e8 ? threeDigits(value / 1e4) + " 万" + unit : threeDigits(value / 1e8) + " 亿" + unit
    }

    /// 大约留三位有效数字
    private static func threeDigits(_ value: Double) -> String { fixed(value, value >= 100 ? 0 : value >= 10 ? 1 : 2) }

    public static func signedMoney(_ yuan: Double) -> String { (yuan > 0 ? "+" : yuan < 0 ? "−" : "") + money(yuan) }

    /// `20261223` → `12-23`
    public static func shortDay(_ day: String) -> String {
        guard day.count == 8 else { return day }
        return "\(day.dropFirst(4).prefix(2))-\(day.suffix(2))"
    }

    /// `150000` → `15:00`
    public static func shortClock(_ clock: String) -> String {
        guard clock.count >= 4 else { return clock }
        return "\(clock.prefix(2)):\(clock.dropFirst(2).prefix(2))"
    }

    /// 两个字母的代号：取前两个字的拼音首字母，`平安银行` → `PA`
    public static func alias(for name: String) -> String {
        let letters = name.compactMap { character -> Character? in
            let latin = String(character).applyingTransform(.mandarinToLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false)
            guard let first = latin?.uppercased().first, first.isASCII, first.isLetter else { return nil }
            return first
        }
        return letters.isEmpty ? String(name.prefix(2)) : String(letters.prefix(2))
    }
}
