import QuoteCore
import QuoteData
import SwiftUI

/// 面板要外壳帮忙做的事
struct PanelActions {
    var refresh: () -> Void = {}
    var search: (String) async -> Result<[SearchHit], any Error> = { _ in .success([]) }
    /// 返回没换成的原因
    var setHotKey: (HotKey, HotKeyAction) -> String? = { _, _ in nil }
    var testAlert: () -> Void = {}
    /// 问系统要通知权限，问过就不再弹
    var askToNotify: () -> Void = {}
    var launchesAtLogin: () -> Bool = { false }
    /// 返回失败原因
    var setLaunchAtLogin: (Bool) -> String? = { _ in nil }
}

struct PanelView: View {
    @Bindable var model: AppModel
    let actions: PanelActions
    var resized: (CGFloat) -> Void = { _ in }

    var body: some View {
        Group {
            switch model.route {
            case .list: ListPage(model: model, actions: actions)
            case .stock(let symbol): StockPage(model: model, symbol: symbol, actions: actions).id(symbol)
            case .search: SearchPage(model: model, actions: actions)
            case .settings: SettingsPage(model: model, actions: actions)
            }
        }
        .frame(width: Theme.width)
        .background(Theme.panel)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resized($0) }
    }
}

// MARK: 首页

struct ListPage: View {
    @Bindable var model: AppModel
    let actions: PanelActions

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Segmented(items: [(.mainland, "A股"), (.global, "全球")], selection: model.scope) { model.scope = $0; actions.refresh() }
                Spacer()
                IconButton(icon: "magnifyingglass", label: "搜索") { model.route = .search }
                PinButton(model: model)
                IconButton(icon: "slider.horizontal.3", label: "设置") { model.route = .settings }
            }
            .padding(.leading, 14).padding(.trailing, 10).padding(.top, 9).padding(.bottom, 4)
            if model.scope == .mainland { mainland } else { global }
            Footer(model: model)
        }
    }

    @ViewBuilder private var mainland: some View {
        indices
        IndexTrend(model: model, actions: actions).padding(.bottom, 8)
        BreadthBar(model: model).padding(.horizontal, 16).padding(.bottom, 13)
        Hairline()
        HStack(spacing: 2) {
            Segmented(items: [(.watch, "自选"), (.hold, "持仓")], selection: model.tab) { model.tab = $0 }
            Spacer()
            if model.tab == .watch { addButton } else {
                IconButton(icon: model.showsMoney ? "eye" : "eye.slash", label: model.showsMoney ? "隐藏金额" : "显示金额", active: model.showsMoney) { model.showsMoney.toggle() }
            }
        }
        .padding(.leading, 14).padding(.trailing, 12).padding(.top, 10).padding(.bottom, 6)
        if model.tab == .watch { watch } else { HoldingsView(model: model) }
    }

    @ViewBuilder private var global: some View {
        WorldHead(model: model, actions: actions)
        Hairline()
        HStack {
            Text("港美股").text(13.5, .semibold)
            Spacer()
            addButton
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.top, 8).padding(.bottom, 4)
        watch
    }

    private var addButton: some View { IconButton(icon: "plus", label: "添加自选") { model.route = .search } }

    private var indices: some View {
        HStack(spacing: 0) {
            ForEach(Symbol.indices, id: \.self) { symbol in
                let quote = model.quotes[symbol], on = symbol == model.indexShown
                Button { model.indexShown = symbol; actions.refresh() } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.name(symbol)).text(12, on ? .semibold : .regular, on ? Theme.ink : Theme.ink3)
                        Text(quote.map { Format.fixed($0.price, 2) } ?? "—").text(14, .semibold)
                        Text(quote.map { Format.signed($0.percent, 2, "%") } ?? " ").text(12, .medium, Theme.trend(quote?.percent ?? 0))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(HoverFill(radius: 9))
                .contextMenu { BarToggle(model: model, symbol: symbol) }
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder private var watch: some View {
        let items = model.list(model.scope)
        if items.isEmpty {
            Text("点加号添加股票").text(12.5, .regular, Theme.ink3).padding(.vertical, 26)
        } else {
            let rows = VStack(spacing: 0) { ForEach(items) { WatchRow(model: model, item: $0, open: { model.route = .stock($0); actions.refresh() }) } }
            // 超过 8 只就滚动，面板不无限变长
            if items.count > 8 { ScrollView { rows }.frame(height: 53 * 8) } else { rows }
        }
    }
}

struct WatchRow: View {
    @Bindable var model: AppModel
    let item: WatchItem
    let open: (Symbol) -> Void

    var body: some View {
        let symbol = item.symbol, quote = model.quotes[symbol]
        Button { open(symbol) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name(symbol)).text(13.5, .medium).lineLimit(1)
                    if model.aliasForm?.symbol == symbol { aliasField } else { Text(symbol.code).text(12, .regular, Theme.ink3) }
                }
                Spacer(minLength: 0)
                TrendChart(series: model.minutes[symbol], prevClose: quote?.prevClose.double ?? 0, market: symbol.market, width: 1.2).frame(width: 92, height: 30)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(quote.map { Format.fixed($0.price, $0.digits) } ?? "—").text(13.5, .medium)
                    Text(quote.map { $0.isSuspended ? "停牌" : Format.signed($0.percent, 2, "%") } ?? " ").text(12, .regular, Theme.trend(quote?.percent ?? 0))
                }
                .frame(width: 70, alignment: .trailing)
            }
            .padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(HoverFill(radius: 11)).padding(.horizontal, 6)
        .contextMenu {
            BarToggle(model: model, symbol: symbol)
            Button("改代号") { model.aliasForm = AliasForm(symbol: symbol, text: item.alias) }
            Divider()
            Button("上移") { model.move(symbol, by: -1) }
            Button("下移") { model.move(symbol, by: 1) }
            Divider()
            Button("删除", role: .destructive) { model.remove(symbol) }
        }
    }

    private var aliasField: some View {
        TextField("", text: Binding(get: { model.aliasForm?.text ?? "" }, set: { model.aliasForm?.text = String($0.prefix(4)) }), prompt: Text("代号"))
            .textFieldStyle(.plain).text(12).frame(width: 60)
            .onSubmit {
                let text = (model.aliasForm?.text ?? "").trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { model.edit(item.symbol) { $0.alias = text } }
                model.aliasForm = nil
            }
            .onExitCommand { model.aliasForm = nil }
    }
}

/// 右键菜单里的"放进菜单栏"
struct BarToggle: View {
    let model: AppModel
    let symbol: Symbol
    var body: some View {
        let on = model.item(symbol)?.inBar ?? false
        Button(on ? "移出菜单栏" : "放进菜单栏") {
            if model.item(symbol) == nil { model.update { $0.watch.append(WatchItem(symbol: symbol, name: model.name(symbol))) } }
            model.edit(symbol) { $0.inBar = !on }
        }
    }
}

struct BreadthBar: View {
    let model: AppModel
    var body: some View {
        let breadth = model.breadth, note = model.volumeNote(.shanghai)
        VStack(spacing: 6) {
            GeometryReader { box in
                let up = Double(breadth?.up ?? 0), flat = Double(breadth?.flat ?? 0), down = Double(breadth?.down ?? 0), sum = up + flat + down
                if sum > 0 {
                    let room = box.size.width - 4, middle = max(3, room * flat / sum), rest = room - middle
                    HStack(spacing: 2) {
                        UnevenRoundedRectangle(cornerRadii: .init(topLeading: 2.5, bottomLeading: 2.5, bottomTrailing: 1, topTrailing: 1)).fill(Theme.up).frame(width: rest * up / max(up + down, 1))
                        Rectangle().fill(Theme.ink3.opacity(0.5)).frame(width: middle)
                        UnevenRoundedRectangle(cornerRadii: .init(topLeading: 1, bottomLeading: 1, bottomTrailing: 2.5, topTrailing: 2.5)).fill(Theme.down)
                    }
                } else { RoundedRectangle(cornerRadius: 2.5).fill(Theme.fill2) }
            }
            .frame(height: 5)
            HStack(spacing: 8) {
                Text("涨 \(breadth.map { String($0.up) } ?? "—")").text(12, .medium, Theme.up)
                Text("涨停 \(model.limits.map { String($0.up) } ?? "—")").text(12, .regular, Theme.up)
                Spacer()
                Text("跌停 \(model.limits.map { String($0.down) } ?? "—")").text(12, .regular, Theme.down)
                Text("跌 \(breadth.map { String($0.down) } ?? "—")").text(12, .medium, Theme.down)
            }
            HStack(spacing: 0) {
                fact("成交 " + (model.marketAmount.map(Format.money) ?? "—"))
                Spacer()
                fact(note.yesterday)
                Spacer()
                fact(note.average)
            }
        }
    }

    /// 前两个字是标签，用灰色；后面是数，用正文色
    private func fact(_ text: String) -> some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        return HStack(spacing: 4) {
            Text(parts[0]).text(12, .regular, Theme.ink3)
            Text(parts.count > 1 ? parts[1] : "").text(12, .medium)
        }
    }
}

struct Footer: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            Hairline().padding(.top, 6)
            HStack(spacing: 2) {
                if let notice = model.notice {
                    Button { model.notice = nil } label: { Text(notice).text(12, .regular, Theme.average).lineLimit(2).multilineTextAlignment(.leading) }.buttonStyle(.plain).help("点一下关掉")
                } else {
                    Text(model.statusText).text(12, .regular, model.isStale ? Theme.average : Theme.ink3)
                }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 7).padding(.bottom, 9)
        }
    }
}

struct PinButton: View {
    @Bindable var model: AppModel
    var body: some View {
        IconButton(icon: model.isPinned ? "pin.fill" : "pin", label: model.isPinned ? "取消钉住" : "钉住", active: model.isPinned) { model.isPinned.toggle() }
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    var detail = ""
    let back: () -> Void
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(spacing: 4) {
            IconButton(icon: "chevron.left", label: "返回", action: back)
            Text(title).text(14, .semibold)
            Text(detail).text(12, .regular, Theme.ink3).padding(.leading, 2)
            Spacer()
            trailing
        }
        .padding(.leading, 8).padding(.trailing, 10).padding(.top, 10)
        .onExitCommand(perform: back)
    }
}
