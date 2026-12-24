import Foundation
import QuoteCore
import Testing
@testable import QuoteData

struct StoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "mq-test-\(UUID().uuidString)")

    @Test func 存取不丢精度() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StateStore(folder: folder)
        #expect(store.load().state == .initial && store.load().problem == nil)
        var state = SavedState.initial
        state.trades = [Trade(symbol: Symbol("sh510300")!, day: "20261223", side: .buy, price: Decimal(string: "4.003")!, shares: 300, fee: Decimal(string: "0.3")!)]
        state.alerts = [PriceAlert(symbol: Symbol("sz000002")!, kind: .closeBelow, price: Decimal(string: "2.70")!)]
        try store.save(state)
        #expect(store.load().state == state)
    }

    @Test func 旧文件缺新选项也能读() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"version":1,"watch":[],"trades":[],"alerts":[],"preferences":{"rotateSeconds":10}}"#.utf8).write(to: folder.appending(path: "state.json"))
        let loaded = StateStore(folder: folder).load()
        #expect(loaded.problem == nil && loaded.state.watch.isEmpty)
        #expect(loaded.state.preferences.rotateSeconds == 10 && loaded.state.preferences.hidesFromCapture && loaded.state.preferences.dayLines == [5, 10, 20])
        #expect(HotKeyAction.allCases.map { loaded.state.preferences[keyPath: $0.path].label } == ["⌃⌥H", "⌃⌥←", "⌃⌥→"])
    }

    @Test func 三个快捷键各存各的() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StateStore(folder: folder)
        var state = SavedState.initial
        state.preferences.rotateSeconds = 0
        for action in HotKeyAction.allCases { state.preferences[keyPath: action.path] = HotKey(code: action.rawValue, modifiers: 0x1000, label: "⌃\(action.rawValue)") }
        try store.save(state)
        let loaded = store.load().state.preferences
        #expect(loaded.rotateSeconds == 0 && [loaded.hotKey, loaded.previousKey, loaded.nextKey].map(\.label) == ["⌃1", "⌃2", "⌃3"])
        #expect(loaded.hotKey.matches(HotKey(code: 1, modifiers: 0x1000, label: "别的写法")) && !loaded.hotKey.matches(loaded.nextKey))
    }

    @Test func 行情缓存往返() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StateStore(folder: folder), symbol = Symbol("sh510300")!
        #expect(store.loadCache() == nil)
        let quote = Quote(symbol: symbol, name: "测试", price: Decimal(string: "4.003")!, prevClose: 4, open: 4, high: 4, low: 4, digits: 3, volume: 1, amount: 1, day: "20261223", clock: "150000")
        let series = MinuteSeries(day: "20261223", points: [MinutePoint(minute: 1, price: 4.003, volume: 1, amount: 1)])
        try store.saveCache(.init(quotes: [quote], minutes: [symbol: series]))
        #expect(store.loadCache()?.quotes == [quote] && store.loadCache()?.minutes[symbol] == series)
    }

    @Test func 文件损坏时恢复备份并保留原件() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StateStore(folder: folder)
        var state = SavedState.initial
        state.preferences.rotateSeconds = 10
        try store.save(state)
        state.preferences.rotateSeconds = 3
        try store.save(state)
        try Data("{坏".utf8).write(to: folder.appending(path: "state.json"))
        let loaded = store.load()
        #expect(loaded.state.preferences.rotateSeconds == 10 && loaded.problem != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("state.broken-") })
    }
}

struct ParserTests {
    @Test func 搜索不要场外基金和北交所() {
        let text = #"v_hint="sh~000001~\u4e0a\u8bc1\u6307\u6570~szzs~ZS^sz~000001~\u5e73\u5b89\u94f6\u884c~payh~GP-A^jj~000001~\u534e\u590f~hx~KJ^bj~920799~x~x~GP""#
        #expect(MarketFeed.parseSearch(text).map(\.name) == ["上证指数", "平安银行"])
        #expect(MarketFeed.parseSearch(#"v_hint="N";"#).isEmpty && MarketFeed.parseSearch("").isEmpty)
    }

    @Test func 均线天数的输入() {
        #expect(Preferences.dayLines(from: ["5", "", "60", "5"]) == [5, 60] && Preferences.dayLines(from: ["", "", "", ""]) == [])
        #expect(Preferences.dayLines(from: ["250"]) == [250] && Preferences.dayLines(from: ["2"]) == [2])
        for bad in ["1", "0", "251", "abc", "-5"] { #expect(Preferences.dayLines(from: ["5", bad]) == nil) }
    }

    @Test func 搜得到港股和美股() {
        let text = #"v_hint="hk~HSTECH~\u6052\u751f\u79d1\u6280\u6307\u6570~hskjzs~ZS^us~aapl.oq~\u82f9\u679c~pg~GP^us~brk.b.n~x~x~GP^hk~00700~\u817e\u8baf~tx~GP^us~ixic~x~nsdk~ZS^jj~968029~x~x~KJ^hk~12345~x~x~QZ""#
        let hits = MarketFeed.parseSearch(text)
        #expect(hits.map(\.symbol.id) == ["hkHSTECH", "usAAPL.OQ", "usBRK.B.N", "hk00700", "usIXIC"])
        #expect(WatchItem(symbol: hits[1].symbol, name: hits[1].name).alias == "AAPL" && WatchItem(symbol: hits[3].symbol, name: "腾讯控股").alias == "TX")
    }

    @Test func 全球行情三种格式() {
        let text = #"v_gzN225="N225~\#("日经225指数")~2026-12-23 14:30:01~60196.41~-817.19~-1.34~AP~";v_hf_GC="3619.61,0.34,3618.40,3618.60,3628.60,3596.50,17:28:56";v_whUSDCNY="310~x~USDCNY~6.7017~0~20261223172904~6.7065~6.7070~6.7092~6.7012~6.7017~6.7020~-0.0048~-0.07~-0.13";v_gzFTSE="";"#
        let quotes = MarketFeed.parseWorld(text)
        #expect(quotes.map(\.name) == ["日经225", "纽约黄金", "美元汇率"] && quotes.map(\.price) == ["60196.41", "3619.61", "6.7017"] && quotes.map(\.percent) == [-1.34, 0.34, -0.07])
    }

    @Test func 五日分时换成每分钟的量() throws {
        let data = MarketFeed.history(Symbol("hk00700")!, [("20261223", ["0930 1 999 999"]), ("20261222", ["0930 10 100 1000", "0931 10 160 1600", "1600 10 200 2000"])])
        #expect(data.days["20261222"]?.map(\.value) == [100, 60, 40] && data.averageDays == 4)
        #expect(data.baseline(before: "20261223", minute: 100)?.yesterday == 160)
    }

    @Test func 搜得到跨境基金和REITs() {
        let text = #"v_hint="sh~513180~\u6052\u751f\u79d1\u6280ETF\u534e\u590f~hskjetfhx~QDII-ETF^sh~501018~\u5357\u65b9\u539f\u6cb9LOF~nfyylof~QDII-LOF^sz~180101~\u535a\u65f6\u86c7\u53e3\u4ea7\u56edREIT~x~FJ""#
        #expect(MarketFeed.parseSearch(text).map(\.symbol.id) == ["sh513180", "sh501018", "sz180101"])
    }

    @Test func 两市成交额按时刻相加() {
        let history = MarketFeed.history([("20261222", "0935", 10), ("20261222", "0935", 5), ("20261222", "1305", 7), ("20261222", "坏", 9)])
        #expect(history.days["20261222"] == [.init(minute: 5, value: 15), .init(minute: 125, value: 7)])
    }
}
