import Foundation
import Observation
import QuoteCore
import QuoteData
import SwiftUI

enum Route: Equatable { case list, stock(Symbol), search, settings }
enum Scope: Hashable { case mainland, global }
enum ListTab: Hashable { case watch, hold }
enum ChartKind: Hashable { case minute, day }
enum SubChart: Hashable { case volume, macd }

/// 全部界面状态和已取到的行情。界面只读它，刷新由 `Refresher` 负责。
@MainActor @Observable
public final class AppModel {
    // MARK: 存盘的
    private(set) var saved: SavedState
    @ObservationIgnored private let store: StateStore

    // MARK: 行情
    var quotes: [Symbol: Quote] = [:]
    var minutes: [Symbol: MinuteSeries] = [:]
    var dayBars: [Symbol: [DayBar]] = [:]
    var volumes: [Symbol: VolumeHistory] = [:]
    var marketAmounts: VolumeHistory?
    var breadth: Breadth?
    var limits: LimitCount?
    /// 日经、黄金这些只有价格的
    var world: [WorldQuote] = []
    var isStale = false

    // MARK: 界面
    var route = Route.list {
        didSet {
            guard route != oldValue else { return }
            // 表单只属于它所在的页面，离开就收掉，免得残留到别的页面
            if case .stock(let old) = oldValue, alertForm?.symbol == old { alertForm = nil }
            if route != .list { aliasForm = nil }
            // 日 K 的长短换股票时保留，方便对比；其余回到默认
            if case .stock(let symbol) = route { minuteWindow = .minute(symbol.market) }
            dayWindow.showLatest()
        }
    }
    var scope = Scope.mainland {
        didSet {
            guard scope != oldValue else { return }
            aliasForm = nil // 换了一页，原来那只股票的改代号输入框就不在界面上了
        }
    }
    var tab = ListTab.watch {
        didSet {
            guard tab != oldValue else { return }
            // 两个页签各管各的表单，切走就收掉
            if tab == .watch { tradeForm = nil } else { aliasForm = nil }
        }
    }
    /// 首页那条大走势画哪个指数，两页各记各的
    private var mainlandIndex = Symbol.shanghai
    private var worldIndex = Symbol.hangSeng
    var indexShown: Symbol {
        get { scope == .mainland ? mainlandIndex : worldIndex }
        set { if scope == .mainland { mainlandIndex = newValue } else { worldIndex = newValue } }
    }
    var chart = ChartKind.minute
    var subChart = SubChart.volume
    var minuteWindow = ChartWindow.minute(.mainland)
    var dayWindow = ChartWindow.day
    var showsMoney = false
    var isPinned = false
    /// 一键隐藏：菜单栏只剩普通图标
    var isHidden = false
    var isPanelOpen = false
    var tradeForm: TradeForm?
    var alertForm: AlertForm?
    var aliasForm: AliasForm?
    var search = SearchState()
    /// 设置页正在录快捷键时，按下的组合交给它
    @ObservationIgnored var recorder: ((HotKey) -> Void)?
    /// 需要用户看到的问题，显示在面板底部
    var notice: String?

    public init(store: StateStore = StateStore()) {
        self.store = store
        let loaded = store.load()
        saved = loaded.state
        notice = loaded.problem
        // 先摆上次的数据，标成停住（菜单栏会调淡），等第一次取到新的再换。旧数据不会触发提醒
        if let cache = store.loadCache() {
            for quote in cache.quotes { quotes[quote.symbol] = quote }
            minutes = cache.minutes
            isStale = true
        }
    }

    func saveCache() {
        let symbols = Set(barItems.map(\.symbol) + Symbol.indices)
        do { try store.saveCache(.init(quotes: symbols.compactMap { quotes[$0] }, minutes: minutes.filter { symbols.contains($0.key) })) }
        catch { NSLog("行情缓存没存上：%@", String(describing: error)) }
    }

    // MARK: 改数据都走这里，改完立刻存盘

    func update(_ change: (inout SavedState) -> Void) {
        var next = saved
        change(&next)
        guard next != saved else { return }
        saved = next
        do { try store.save(next) } catch { notice = "没存上：\(error.localizedDescription)" }
    }

    /// 能记买卖的：只有沪深的股票和场内基金
    var stocks: [WatchItem] { list(.mainland).filter { !$0.symbol.isIndex } }
    /// 某一页的自选列表。固定摆在顶上的指数不重复列
    func list(_ scope: Scope) -> [WatchItem] {
        saved.watch.filter { !$0.symbol.isFixedIndex && ($0.symbol.market == .mainland) == (scope == .mainland) }
    }
    /// 菜单栏轮播的项目：自选按顺序在前，顶上的指数在后
    var barItems: [WatchItem] {
        (list(.mainland) + list(.global) + saved.watch.filter(\.symbol.isFixedIndex)).filter(\.inBar)
    }

    func item(_ symbol: Symbol) -> WatchItem? { saved.watch.first { $0.symbol == symbol } }
    func name(_ symbol: Symbol) -> String { quotes[symbol]?.shortName ?? item(symbol).map { Quote.shorten($0.name) } ?? symbol.fixedName ?? symbol.code }

    func edit(_ symbol: Symbol, _ change: (inout WatchItem) -> Void) {
        update { state in
            guard let index = state.watch.firstIndex(where: { $0.symbol == symbol }) else { return }
            change(&state.watch[index])
        }
    }

    func add(_ hit: SearchHit) {
        guard item(hit.symbol) == nil else { return }
        update { $0.watch.append(WatchItem(symbol: hit.symbol, name: Quote.shorten(hit.name))) }
        scope = hit.symbol.market == .mainland ? .mainland : .global // 翻到它所在的那一页，不然加完找不到
        // 从记账表单里过来找股票的，选好直接回去接着填
        if tradeForm != nil, stocks.contains(where: { $0.symbol == hit.symbol }) { tradeForm?.symbol = hit.symbol; route = .list }
    }

    func remove(_ symbol: Symbol) {
        guard !saved.trades.contains(where: { $0.symbol == symbol }) else {
            notice = "\(name(symbol))有买卖记录，先删记录"
            return
        }
        update { state in
            state.watch.removeAll { $0.symbol == symbol }
            state.alerts.removeAll { $0.symbol == symbol }
        }
        if route == .stock(symbol) { route = .list }
    }

    func move(_ symbol: Symbol, by step: Int) {
        let order = list(symbol.market == .mainland ? .mainland : .global).map(\.symbol)
        guard let from = order.firstIndex(of: symbol), order.indices.contains(from + step) else { return }
        update { state in
            let a = state.watch.firstIndex { $0.symbol == symbol }!, b = state.watch.firstIndex { $0.symbol == order[from + step] }!
            state.watch.swapAt(a, b)
        }
    }

    // MARK: 持仓

    /// A 股行情所在的交易日。还没取到行情时用今天。
    var marketDay: String { quotes[.shanghai]?.day ?? MarketClock.mainland.day(of: Date()) }

    func position(_ symbol: Symbol, trades: [Trade]? = nil, sameDaySell: Bool? = nil) throws -> Position {
        try Ledger.position(symbol, trades: trades ?? saved.trades, marketDay: marketDay, calendarDay: MarketClock.mainland.day(of: Date()),
                            sameDaySell: sameDaySell ?? item(symbol)?.sameDaySell ?? false)
    }

    /// 有记录的股票，包括今天刚清仓的（还要算今日盈亏）
    var positions: [Position] {
        var seen = Set<Symbol>()
        return saved.trades.map(\.symbol).filter { seen.insert($0).inserted }.compactMap { try? position($0) }
    }

    struct PositionProblem: Identifiable {
        let symbol: Symbol
        let reason: String
        var id: Symbol { symbol }
    }

    /// 有买卖记录却算不出持仓的股票和原因。正常不该出现；真出现了也要在界面上写出来，不能让它悄悄消失
    var positionProblems: [PositionProblem] {
        var seen = Set<Symbol>()
        return saved.trades.map(\.symbol).filter { seen.insert($0).inserted }.compactMap { symbol in
            do { _ = try position(symbol); return nil }
            catch { return PositionProblem(symbol: symbol, reason: reason(for: error)) }
        }
    }

    struct Summary { var today: Decimal = 0, total: Decimal = 0, value: Decimal = 0 }
    /// 有一只没取到价格就返回 nil，不拿缺一块的合计冒充总数
    var summary: Summary? {
        var sum = Summary()
        for position in positions {
            if position.shares == 0, position.cashToday == 0 { continue }
            guard let quote = quotes[position.symbol] else { return nil }
            sum.today += position.profitToday(price: quote.price, prevClose: quote.prevClose)
            sum.total += position.profit(at: quote.price)
            sum.value += position.value(at: quote.price)
        }
        return sum
    }

    /// 加一笔。算不通（比如超卖）就不存，返回原因。
    func add(_ trade: Trade) -> String? {
        if let problem = check(saved.trades + [trade], trade.symbol) { return problem }
        update { $0.trades.append(trade) }
        return nil
    }

    func removeTrade(_ trade: Trade) {
        let rest = saved.trades.filter { $0.id != trade.id }
        if check(rest, trade.symbol) != nil {
            notice = "删了这笔，后面的卖出就不够卖了"
            return
        }
        update { $0.trades = rest }
    }

    private func check(_ trades: [Trade], _ symbol: Symbol, sameDaySell: Bool? = nil) -> String? {
        do { _ = try position(symbol, trades: trades, sameDaySell: sameDaySell); return nil }
        catch { return reason(for: error) }
    }

    private func reason(for error: Error) -> String {
        if case LedgerError.oversold(let day, let available) = error { return "\(Format.shortDay(day)) 最多能卖 \(available) 股" }
        return "数字不对"
    }

    /// 改「当天买的能卖」。关掉前按新标志把这只股票重算一遍：当天买入的已经卖了、关掉就算不通，那就不让关并说明原因
    func setSameDaySell(_ symbol: Symbol, on: Bool) {
        guard (item(symbol)?.sameDaySell ?? false) != on else { return }
        if check(saved.trades, symbol, sameDaySell: on) != nil {
            notice = "当天买入的已经卖出，不能关掉「当天买的能卖」"
            return
        }
        edit(symbol) { $0.sameDaySell = on }
    }

    // MARK: 量能

    struct VolumeNote: Equatable { let yesterday, average: String }

    /// 沪深大盘写差多少亿（两市合计成交额），港股指数写它自己的成交额差多少亿，其余写成交量的百分比。都和同一时间比。
    func volumeNote(_ symbol: Symbol) -> VolumeNote {
        let isMainlandIndex = symbol.isIndex && symbol.market == .mainland
        let history = isMainlandIndex ? marketAmounts : volumes[symbol], days = history?.averageDays ?? (symbol.market == .mainland ? 5 : 4)
        let empty = VolumeNote(yesterday: "较昨 —", average: "\(days)日 —")
        guard let quote = quotes[symbol], !quote.isSuspended, let progress = symbol.market.clock.sessionProgress(quote.clock),
              let base = history?.baseline(before: quote.day, minute: progress), let now = isMainlandIndex ? marketAmount : quote.volume else { return empty }
        let isMoney = symbol.isIndex && symbol.market != .america
        func compare(_ value: Double) -> String { isMoney ? Format.signedMoney(now - value) : Format.signed((now / value - 1) * 100, 0, "%") }
        return VolumeNote(yesterday: "较昨 " + compare(base.yesterday), average: "\(days)日 " + (base.average.map(compare) ?? "—"))
    }

    /// 沪深两市今天的成交额，元
    var marketAmount: Double? {
        guard let a = quotes[.shanghai], let b = quotes[.shenzhen], a.day == b.day else { return nil }
        return a.amount + b.amount
    }

    /// 日 K，最后一天用最新报价补上，盘中也跟着动
    func liveDayBars(_ symbol: Symbol) -> [DayBar] {
        var bars = dayBars[symbol] ?? []
        guard let quote = quotes[symbol], !quote.isSuspended, quote.open > 0, let last = bars.last, quote.day >= last.day else { return bars }
        let today = DayBar(day: quote.day, open: quote.open.double, close: quote.price.double, high: quote.high.double, low: quote.low.double, volume: quote.volume)
        if last.day == quote.day { bars[bars.count - 1] = today } else { bars.append(today) }
        return bars
    }

    /// 面板底部那行字
    var statusText: String {
        if scope == .global { return isStale ? "连不上行情" : "港股 \(state(.hongKong))　美股 \(state(.america))" }
        guard let quote = quotes[.shanghai] else { return isStale ? "连不上行情" : "正在取行情" }
        let clock = min(quote.clock, "150000")
        if isStale { return "数据停在 \(Format.shortClock(clock))" }
        let now = Date()
        if quote.day != MarketClock.mainland.day(of: now) { return "休市　\(Format.shortDay(quote.day)) 收盘" }
        switch MarketClock.mainland.phase(at: now) {
        case .auction: return "集合竞价"
        case .trading: return "更新于 \(Format.shortClock(clock)):\(clock.suffix(2))"
        case .lunch: return "午休"
        case .closed: return "已收盘　更新于 \(Format.shortClock(clock))"
        }
    }

    private func state(_ market: Market) -> String {
        guard let quote = quotes[market.benchmark.symbol] else { return "—" }
        let now = Date(), clock = market.clock, isToday = quote.day == clock.day(of: now)
        switch clock.phase(at: now) {
        case .auction: return "竞价"
        case .trading: return isToday ? "交易中" : "休市"
        case .lunch: return isToday ? "午休" : "休市"
        case .closed: return clock.isBeforeOpen(now) ? "未开盘" : isToday ? "已收盘" : "休市"
        }
    }

    @ObservationIgnored private var closedAt = Date.distantPast

    /// 默认是 A 股页。刚关掉又打开时留在原来那页，免得鼠标滑出去一下就得重新翻
    func prepareToOpen() {
        guard Date().timeIntervalSince(closedAt) > 300 else { return }
        scope = .mainland
        if case .stock(let symbol) = route, symbol.market != .mainland { route = .list }
    }

    /// 面板收起时：金额恢复打码，回到列表首页
    func resetAfterClose() {
        closedAt = Date()
        showsMoney = false
        tradeForm = nil; alertForm = nil; aliasForm = nil
        search = SearchState()
        recorder = nil // 录到一半就收起了：不清掉的话快捷键会一直没反应
        if route == .search || route == .settings { route = .list }
    }

    /// 正在输入时不因为鼠标移开就收起面板。只认当前页面看得见的表单，留在别的页面上的不算
    var isEditing: Bool {
        switch route {
        case .search, .settings: true
        case .stock(let symbol): alertForm?.symbol == symbol
        case .list: (tab == .hold && tradeForm != nil) || (tab == .watch && aliasForm != nil)
        }
    }
}

struct SearchState { var text = "", hits: [SearchHit] = [], message = "" }

struct AliasForm: Equatable { let symbol: Symbol; var text: String }

struct AlertForm {
    let symbol: Symbol
    var kind = PriceAlert.Kind.rise
    var price = ""
    var problem: String?

    /// 换一种提醒。价格和百分比不通用，换了单位就清空
    mutating func choose(_ next: PriceAlert.Kind) {
        if next.isPercent != kind.isPercent { price = "" }
        kind = next; problem = nil
    }

    /// 填的那条线。百分比带不带 % 都行
    var line: Result<Decimal, FormProblem> {
        let text = price.trimmingCharacters(in: .whitespaces), range = kind.percentRange
        guard kind.isPercent else { return Decimal(plain: text).flatMap { $0 > 0 ? .success($0) : nil } ?? .failure(.init(text: "价格不对")) }
        let number = text.hasSuffix("%") || text.hasSuffix("％") ? String(text.dropLast()) : text
        guard let value = Decimal(plain: number), range.contains(value) else { return .failure(.init(text: "填 \(range.lowerBound) 到 \(range.upperBound)")) }
        return .success(value)
    }
}

struct TradeForm {
    var side = Trade.Side.buy
    var symbol: Symbol
    var price = ""
    var shares = ""
    /// 留空就按费率自动算
    var fee = ""
    /// 手打的日期，默认今天
    var day = Format.shortDay(MarketClock.mainland.day(of: Date()))
    var problem: String?

    func automaticFee(_ rates: FeeRates) -> Decimal? {
        guard let price = Decimal(plain: price), let shares = Int(shares), price > 0, shares > 0 else { return nil }
        return rates.fee(side: side, symbol: symbol, amount: price * Decimal(shares))
    }

    /// 校验并生成记录。买卖和底仓都要有价格和股数；分红至少填一样。
    /// - firstDay: 这只股票最早一笔记录的日期。底仓排在它前面，这样先记了卖出再补底仓也算得通
    func build(_ rates: FeeRates, firstDay: String?) -> Result<Trade, FormProblem> {
        let clock = MarketClock.mainland, today = clock.day(of: Date())
        guard let day = side == .opening ? min(firstDay ?? today, today) : clock.day(typed: self.day, now: Date()) else { return .failure(.init(text: "日期写成 12-23 这样")) }
        guard day <= today else { return .failure(.init(text: "日期不能是以后")) }
        let price = Decimal(plain: self.price), shares = Int(self.shares.trimmingCharacters(in: .whitespaces))
        if side == .adjust {
            let cash = self.price.isEmpty ? 0 : price, bonus = self.shares.isEmpty ? 0 : shares
            guard let cash, let bonus, cash >= 0, bonus >= 0, cash > 0 || bonus > 0 else { return .failure(.init(text: "填现金或送股数")) }
            return .success(Trade(symbol: symbol, day: day, side: side, price: cash, shares: bonus))
        }
        guard let price, price > 0 else { return .failure(.init(text: side == .opening ? "成本价不对" : "价格不对")) }
        guard let shares, shares > 0, shares <= 100_000_000 else { return .failure(.init(text: "股数不对")) }
        var cost = rates.fee(side: side, symbol: symbol, amount: price * Decimal(shares))
        if side != .opening, !fee.isEmpty {
            guard let custom = Decimal(plain: fee), custom >= 0 else { return .failure(.init(text: "费用不对")) }
            cost = custom
        }
        return .success(Trade(symbol: symbol, day: day, side: side, price: price, shares: shares, fee: cost))
    }
}

struct FormProblem: Error { let text: String }

extension AppModel {
    /// 给可能随时消失的表单做绑定。表单没了就读到最后一次的值、写入忽略。
    /// 不能用 `Binding($optional)`：表单关掉的那一刻界面还会读一次，会直接崩溃。
    func binding<Form>(_ path: ReferenceWritableKeyPath<AppModel, Form?>, _ last: Form) -> Binding<Form> {
        Binding(get: { self[keyPath: path] ?? last }, set: { value in
            if self[keyPath: path] != nil { self[keyPath: path] = value }
        })
    }
}
