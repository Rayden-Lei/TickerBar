import Foundation
import QuoteCore
import QuoteData

/// 决定什么时候取什么数据。
/// 交易时段报价 3 秒一次、分时 60 秒（面板打开时 30 秒）；收盘后取到收盘价就停。三个市场各算各的。
@MainActor
final class Refresher {
    private let model: AppModel
    private let feed = MarketFeed()
    private var loop: Task<Void, Never>?
    private var nap: Task<Void, Never>?
    private var failures = 0
    /// 每个市场上次取到报价的时间
    private var lastSuccess: [Market: Date] = [:]
    /// 正在交易的市场
    private var live = Set<Market>()
    /// 每种数据上次尝试的时间，以及当时是不是在交易
    private var attempts: [String: (at: Date, live: Bool)] = [:]
    private var running = Set<String>()
    /// 历史数据是为哪个交易日取的。换了交易日必须重取：盘中取到的当天数据是半截的
    private var historyDay: [String: String] = [:]
    private var wakePending = false
    private var fetchedMinutes = Set<Symbol>()
    private var cacheTask: Task<Void, Never>?
    var onQuotes: () -> Void = {}

    init(model: AppModel) { self.model = model }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = await self?.tick() else { return }
                // 正在取数时有人喊醒，就不睡了，直接再来一轮
                if self?.wakePending == true { self?.wakePending = false; continue }
                let nap = Task { try? await Task.sleep(for: .seconds(delay)); return () }
                self?.nap = nap
                await nap.value
                self?.nap = nil; self?.wakePending = false
            }
        }
    }

    /// 打断等待，马上刷新：打开面板、电脑唤醒、加了新股票时用
    func wake() {
        wakePending = true
        nap?.cancel()
    }

    private func tick() async -> Double {
        let now = Date(), wanted = wantedQuotes
        live = Set(Market.allCases.filter { isLive($0, now) })
        let due = Market.allCases.filter { market in
            let mine = wanted.filter { $0.market == market }
            guard !mine.isEmpty else { return false }
            let age = lastSuccess[market].map(now.timeIntervalSince) ?? .infinity // 刚打开时一定会马上取一次
            return live.contains(market) || (age > 3 && mine.contains { model.quotes[$0] == nil }) || age > (model.isPanelOpen ? 60 : 600)
        }
        // 分时和报价同时取，不排队
        loadMinutes()
        if !due.isEmpty { await loadQuotes(wanted.filter { due.contains($0.market) }, due) }
        loadDetails()

        if failures > 0 { return min(60, 3 * pow(2, Double(failures - 1))) }
        if wanted.contains(where: { live.contains($0.market) }) { return 3 }
        return model.isPanelOpen ? 5 : 15
    }

    private func isLive(_ market: Market, _ now: Date) -> Bool {
        let clock = market.clock, phase = clock.phase(at: now), quote = model.quotes[market.benchmark.symbol]
        if phase == .auction || phase == .trading {
            // 开盘后行情日期还不是今天，就是节假日
            return phase == .auction || clock.clock(of: now) < "093200" || quote.map { $0.day == clock.day(of: now) } ?? true
        }
        return quote.map { clock.isWaitingClose($0, now: now) } ?? false
    }

    /// 要取报价的。A 股一直取；港美股只在菜单栏上有、设了提醒、或者正在看的时候取，免得夜里白跑。
    private var wantedQuotes: [Symbol] {
        let isMainland = { (symbol: Symbol) in symbol.market == .mainland }, saved = model.saved
        var wanted = (saved.watch.map(\.symbol) + saved.trades.map(\.symbol) + saved.alerts.map(\.symbol)).filter(isMainland) + Symbol.indices
        var abroad = model.barItems.map(\.symbol) + saved.alerts.filter(\.isOn).map(\.symbol)
        if model.isPanelOpen {
            if model.scope == .global { abroad += Symbol.worldIndices + model.list(.global).map(\.symbol) }
            if case .stock(let symbol) = model.route { abroad.append(symbol) }
        }
        abroad.removeAll(where: isMainland)
        // 对照指数一起取：气泡里要显示，也靠它判断是不是节假日
        wanted += abroad + Market.allCases.filter { market in abroad.contains { $0.market == market } }.map(\.benchmark.symbol)
        var seen = Set<Symbol>()
        return wanted.filter { seen.insert($0).inserted }
    }

    private func loadQuotes(_ symbols: [Symbol], _ markets: [Market]) async {
        do {
            let fresh = try await feed.quotes(symbols)
            for (symbol, quote) in fresh {
                model.quotes[symbol] = quote
                model.minutes[symbol]?.extend(with: quote)
            }
            failures = 0
            for market in markets { lastSuccess[market] = Date() }
            model.isStale = false
            onQuotes()
        } catch {
            failures += 1
            // 偶尔丢一次不惊动人，连着三次才标成停住
            if failures >= 3 { model.isStale = true }
            NSLog("取报价失败（第 %d 次）：%@", failures, String(describing: error))
        }
    }

    /// 分时、量能、日 K、涨跌家数。每样各自一个任务，互不拖累，也不拖慢报价。
    private func loadDetails() {
        // 刚打开时手里可能是上次的旧报价，等取到新的，知道是哪个交易日再往下
        let open = model.isPanelOpen, mainlandLive = live.contains(.mainland)
        loadMinutes()
        for symbol in visible {
            // 沪深指数比的是两市合计，在下面取
            guard lastSuccess[symbol.market] != nil, !(symbol.isIndex && symbol.market == .mainland), let quote = model.quotes[symbol], !quote.isSuspended else { continue }
            run("量能", symbol, every: nil, live: live.contains(symbol.market), have: historyDay["量能" + symbol.id] == quote.day) { [feed] in
                self.model.volumes[symbol] = try await feed.volumeHistory(symbol)
                self.historyDay["量能" + symbol.id] = quote.day
            }
        }
        if open, case .stock(let symbol) = model.route, model.chart == .day, lastSuccess[symbol.market] != nil, let day = model.quotes[symbol]?.day {
            // 今天这根靠报价补，前面的一天取一次就够
            run("日K", symbol, every: nil, live: live.contains(symbol.market), have: historyDay["日K" + symbol.id] == day) { [feed] in
                self.model.dayBars[symbol] = try await feed.dayBars(symbol)
                self.historyDay["日K" + symbol.id] = day
            }
        }
        if open, model.scope == .global {
            // 各国开盘时间不一样，黄金、汇率几乎全天都动，所以开着就一直取
            run("全球", nil, every: 15, live: true, have: !model.world.isEmpty) { [feed] in self.model.world = try await feed.worldQuotes() }
        }
        guard lastSuccess[.mainland] != nil else { return }
        let day = model.marketDay, isWatching = open && model.scope == .mainland
        run("两市量能", nil, every: nil, live: mainlandLive, have: historyDay["两市量能"] == day) { [feed] in
            self.model.marketAmounts = try await feed.marketAmountHistory()
            self.historyDay["两市量能"] = day
        }
        // 沪深指数的气泡里也有涨跌家数，菜单栏上放了指数就得一直备着
        if isWatching || model.barItems.contains(where: { $0.symbol.isIndex && $0.symbol.market == .mainland }) {
            run("涨跌家数", nil, every: 60, live: mainlandLive, have: model.breadth != nil) { [feed] in self.model.breadth = try await feed.breadth() }
        }
        if isWatching {
            run("涨跌停", nil, every: 60, live: mainlandLive, have: model.limits != nil) { [feed] in self.model.limits = try await feed.limits(day: day) }
        }
    }

    /// 现在看得见的：菜单栏上那几只，面板打开时再加上面板里的
    private var visible: Set<Symbol> {
        var wanted = model.barItems.map(\.symbol)
        if model.isPanelOpen {
            wanted.append(model.indexShown)
            if case .stock(let symbol) = model.route { wanted.append(symbol) } else { wanted += model.list(model.scope).map(\.symbol) }
        }
        return Set(wanted)
    }

    private func loadMinutes() {
        for symbol in visible {
            // 缓存里读出来的不算有，本次打开后至少取一次
            let have = fetchedMinutes.contains(symbol) && model.minutes[symbol]?.day == model.quotes[symbol]?.day
            run("分时", symbol, every: model.isPanelOpen ? 30 : 60, live: live.contains(symbol.market), have: have) { [feed] in
                var series = try await feed.minutes(symbol)
                if let quote = self.model.quotes[symbol] { series.extend(with: quote) }
                self.model.minutes[symbol] = series
                self.fetchedMinutes.insert(symbol)
                self.scheduleCache()
            }
        }
    }

    /// 几只的分时差不多同时到，合在一起存一次
    private func scheduleCache() {
        cacheTask?.cancel()
        cacheTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.model.saveCache()
        }
    }

    /// - every: 交易时段隔多少秒重取，nil 表示取到就不再取
    /// - have: 手里的数据是不是当前交易日的
    private func run(_ kind: String, _ symbol: Symbol?, every seconds: Double?, live: Bool, have: Bool, _ work: @escaping @MainActor () async throws -> Void) {
        let key = kind + (symbol?.id ?? "")
        guard !running.contains(key) else { return }
        if let last = attempts[key] {
            let age = Date().timeIntervalSince(last.at)
            if have {
                guard let seconds else { return }
                // 盘中按间隔刷；刚停盘时再取一次，拿到完整的
                guard live ? age >= seconds : last.live else { return }
            } else if age < 20 { return }
        }
        running.insert(key)
        attempts[key] = (Date(), live)
        Task {
            do { try await work() } catch { NSLog("取%@失败：%@", key, String(describing: error)) }
            running.remove(key)
        }
    }

    func search(_ text: String) async -> Result<[SearchHit], any Error> {
        do { return .success(try await feed.search(text)) } catch { return .failure(error) }
    }
}
