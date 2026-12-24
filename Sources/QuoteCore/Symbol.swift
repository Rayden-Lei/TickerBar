import Foundation

/// 证券代码：沪深 `sz000001`，港股 `hk00700`、`hkHSTECH`，美股 `usAAPL.OQ`、`usIXIC`。
/// 美股个股必须带交易所后缀，取日 K 要用。北交所没有免费的分时数据，不支持。
public struct Symbol: Hashable, Sendable, Codable {
    public let id: String
    public let market: Market

    public init?(_ raw: String) {
        let place = raw.prefix(2).lowercased()
        var code = raw.dropFirst(2).uppercased()
        let digitsOnly = !code.isEmpty && code.allSatisfy { $0.isASCII && $0.isNumber }
        switch place {
        case "sh", "sz":
            guard code.count == 6, digitsOnly else { return nil }
            market = .mainland
        case "hk":
            guard digitsOnly ? code.count == 5 : (2...10).contains(code.count) && code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
            market = .hongKong
        case "us":
            if code.hasPrefix(".") { code.removeFirst() } // 指数在报价里写成 `.IXIC`
            guard (1...14).contains(code.count), code.first!.isLetter, code.last != ".",
                  code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return nil }
            market = .america
        default: return nil
        }
        id = place + code
    }

    private init(known: String, _ market: Market) { id = known; self.market = market }

    public static let shanghai = Symbol(known: "sh000001", .mainland)
    public static let shenzhen = Symbol(known: "sz399001", .mainland)
    public static let chinext = Symbol(known: "sz399006", .mainland)
    public static let hangSeng = Symbol(known: "hkHSI", .hongKong)
    public static let nasdaq = Symbol(known: "usIXIC", .america)
    /// A 股页顶上的三个
    public static let indices = [shanghai, shenzhen, chinext]
    /// 全球页顶上的六个
    public static let worldIndices = [hangSeng, Symbol(known: "hkHSTECH", .hongKong), Symbol(known: "hkHSCEI", .hongKong),
                                      nasdaq, Symbol(known: "usINX", .america), Symbol(known: "usDJI", .america)]

    private static let fixedNames = ["sh000001": "上证指数", "sz399001": "深证成指", "sz399006": "创业板指", "hkHSI": "恒生指数", "hkHSTECH": "恒生科技",
                                     "hkHSCEI": "国企指数", "usIXIC": "纳斯达克", "usINX": "标普500", "usDJI": "道琼斯"]
    /// 固定摆在页面顶上的指数的名字。还没取到行情、或者搜索接口搜不出来时用
    public var fixedName: String? { Self.fixedNames[id] }
    /// 固定摆在页面顶上，不在自选列表里重复出现
    public var isFixedIndex: Bool { fixedName != nil }

    /// 给人看的代码：`000001`、`00700`、`AAPL`
    public var code: String {
        let code = id.dropFirst(2)
        guard market == .america, let dot = code.lastIndex(of: ".") else { return String(code) }
        return String(code[..<dot])
    }

    /// 查报价时用的代码。美股个股不能带交易所后缀，带了查不到
    public var quoteID: String { market == .america ? "us" + code : id }

    private var isShanghai: Bool { id.hasPrefix("sh") }
    public var isIndex: Bool {
        switch market {
        case .mainland: id.hasPrefix("sh000") || id.hasPrefix("sz399")
        case .hongKong: !code.allSatisfy(\.isNumber)
        case .america: !id.contains(".")
        }
    }
    /// 沪深场内基金：费率不同，也不收印花税和过户费。
    public var isFund: Bool {
        guard market == .mainland else { return false }
        return isShanghai ? code.hasPrefix("5") : ["15", "16", "18"].contains { code.hasPrefix($0) }
    }

    public static func == (a: Symbol, b: Symbol) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = Symbol(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "无效的证券代码 \(raw)"))
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(id)
    }
}
