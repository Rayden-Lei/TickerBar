import Foundation
import QuoteCore

public struct WatchItem: Codable, Sendable, Equatable, Identifiable {
    public var symbol: Symbol
    public var name: String
    /// 菜单栏上代替股票名的代号。美股默认就用代码
    public var alias: String
    public var inBar: Bool
    /// 当天买的当天能卖（部分 ETF）
    public var sameDaySell: Bool
    public var id: Symbol { symbol }

    public init(symbol: Symbol, name: String, alias: String? = nil, inBar: Bool = false, sameDaySell: Bool = false) {
        self.symbol = symbol; self.name = name; self.alias = alias ?? (symbol.market == .america && !symbol.isIndex ? String(symbol.code.prefix(4)) : Format.alias(for: name))
        self.inBar = inBar; self.sameDaySell = sameDaySell
    }
}

public struct HotKey: Codable, Sendable, Equatable {
    /// 键盘硬件码和 Carbon 修饰键掩码
    public var code: UInt32
    public var modifiers: UInt32
    public var label: String
    public init(code: UInt32, modifiers: UInt32, label: String) { self.code = code; self.modifiers = modifiers; self.label = label }
    /// 按起来是不是同一组键
    public func matches(_ other: HotKey) -> Bool { code == other.code && modifiers == other.modifiers }
}

/// 能用全局快捷键做的事。数字是登记给系统的编号
public enum HotKeyAction: UInt32, CaseIterable, Sendable {
    case hide = 1, previous, next
    public var path: WritableKeyPath<Preferences, HotKey> {
        switch self {
        case .hide: \.hotKey
        case .previous: \.previousKey
        case .next: \.nextKey
        }
    }
}

public struct Preferences: Codable, Sendable, Equatable {
    /// 正常样式：显示股票名，用红绿色。默认是隐蔽样式。
    public var isLoud = false
    /// 0 是不轮播，只用快捷键换
    public var rotateSeconds = 5
    /// 一键隐藏
    public var hotKey = HotKey(code: 4, modifiers: 0x1800, label: "⌃⌥H")
    /// 菜单栏换上一只、下一只
    public var previousKey = HotKey(code: 123, modifiers: 0x1800, label: "⌃⌥←")
    public var nextKey = HotKey(code: 124, modifiers: 0x1800, label: "⌃⌥→")
    public var rates = FeeRates()
    /// 截屏和共享屏幕时拍不到面板和气泡
    public var hidesFromCapture = true
    /// 日 K 上画哪几条均线，最多 4 条，可以一条都不画
    public var dayLines = [5, 10, 20]
    public init() {}

    /// 把输入框里的字变成均线天数：空的跳过，重复的只留一个。有一个不是 2～250 的数就返回 nil。
    public static func dayLines(from fields: [String]) -> [Int]? {
        var result: [Int] = []
        for text in fields where !text.isEmpty {
            guard let days = Int(text), (2...250).contains(days) else { return nil }
            if !result.contains(days) { result.append(days) }
        }
        return result
    }

    /// 缺哪项就用默认值：以后加了新选项，旧的数据文件照样能读
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        isLoud = try box.decodeIfPresent(Bool.self, forKey: .isLoud) ?? isLoud
        rotateSeconds = try box.decodeIfPresent(Int.self, forKey: .rotateSeconds) ?? rotateSeconds
        hotKey = try box.decodeIfPresent(HotKey.self, forKey: .hotKey) ?? hotKey
        previousKey = try box.decodeIfPresent(HotKey.self, forKey: .previousKey) ?? previousKey
        nextKey = try box.decodeIfPresent(HotKey.self, forKey: .nextKey) ?? nextKey
        rates = try box.decodeIfPresent(FeeRates.self, forKey: .rates) ?? rates
        hidesFromCapture = try box.decodeIfPresent(Bool.self, forKey: .hidesFromCapture) ?? hidesFromCapture
        dayLines = try box.decodeIfPresent([Int].self, forKey: .dayLines).map { Array($0.filter { $0 > 0 }.prefix(4)) } ?? dayLines
    }
}

public struct SavedState: Codable, Sendable, Equatable {
    public var version = 1
    /// 自选股，也包括三个指数（列表里不显示，但可以放进菜单栏）
    public var watch: [WatchItem]
    public var trades: [Trade] = []
    public var alerts: [PriceAlert] = []
    public var preferences = Preferences()

    public static let initial: SavedState = {
        func item(_ id: String, _ name: String, _ alias: String, _ inBar: Bool = false) -> WatchItem {
            WatchItem(symbol: Symbol(id)!, name: name, alias: alias, inBar: inBar)
        }
        return SavedState(watch: [
            item("sh600519", "贵州茅台", "GZ", true), item("sh510300", "沪深300ETF", "HS", true), item("sz159915", "创业板ETF", "CY"),
            item("sz300750", "宁德时代", "ND"), item("sh600036", "招商银行", "ZS"), item("sz000001", "平安银行", "PA"),
            item("sh000001", "上证指数", "SH", true), item("sz399001", "深证成指", "SZ"), item("sz399006", "创业板指", "CZ"),
        ])
    }()
}

/// 数据只存在自己的目录里，和别的程序没有任何往来。
public struct StateStore: Sendable {
    private let folder: URL
    private var file: URL { folder.appending(path: "state.json") }
    private var backup: URL { folder.appending(path: "state.backup.json") }

    public init(folder: URL? = nil) {
        self.folder = folder ?? URL.applicationSupportDirectory.appending(path: "TickerBar")
    }

    public struct Loaded: Sendable {
        public let state: SavedState
        /// 数据文件读不出来时的说明，要让用户看到，不能悄悄重置
        public let problem: String?
    }

    public func load() -> Loaded {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return Loaded(state: .initial, problem: nil) }
        if let state = read(file) { return Loaded(state: state, problem: nil) }
        // 坏文件改名留着，别被下一次保存盖掉
        let broken = folder.appending(path: "state.broken-\(Int(Date().timeIntervalSince1970)).json")
        do { try files.moveItem(at: file, to: broken) }
        catch { return Loaded(state: read(backup) ?? .initial, problem: "数据文件读不出来，也没法改名保留：\(error.localizedDescription)") }
        if let state = read(backup) { return Loaded(state: state, problem: "数据文件坏了，已恢复到上一次保存") }
        return Loaded(state: .initial, problem: "数据文件坏了，原文件留在 \(broken.lastPathComponent)")
    }

    public func save(_ state: SavedState) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        if let old = try? Data(contentsOf: file), old != data { try old.write(to: backup, options: .atomic) }
        try data.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: 上次的行情，只为了刚打开时有东西可看

    public struct MarketCache: Codable, Sendable {
        public var quotes: [Quote], minutes: [Symbol: MinuteSeries]
        public init(quotes: [Quote], minutes: [Symbol: MinuteSeries]) { self.quotes = quotes; self.minutes = minutes }
    }

    private var cache: URL { folder.appending(path: "market-cache.json") }

    /// 读不出来就当没有：缓存丢了只是多等一秒，不值得打扰用户
    public func loadCache() -> MarketCache? {
        guard let data = try? Data(contentsOf: cache) else { return nil }
        return try? JSONDecoder().decode(MarketCache.self, from: data)
    }

    public func saveCache(_ value: MarketCache) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: cache, options: .atomic)
    }

    private func read(_ url: URL) -> SavedState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedState.self, from: data)
    }
}
