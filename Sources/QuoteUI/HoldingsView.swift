import QuoteCore
import SwiftUI

struct HoldingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        let positions = model.positions.filter { $0.shares > 0 }, summary = model.summary
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                figure("今日盈亏", summary.map { ($0.today, true) }, .semibold)
                figure("持仓盈亏", summary.map { ($0.total, true) }, .medium)
                figure("市值", summary.map { ($0.value, false) }, .medium)
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
            ForEach(positions, id: \.symbol) { row($0) }
            ForEach(model.positionProblems) { problem in
                Text("\(model.name(problem.symbol)) 的持仓算不出来：\(problem.reason)")
                    .text(12, .regular, Theme.up)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }
            log
        }
    }

    private func figure(_ title: String, _ value: (amount: Decimal, signed: Bool)?, _ weight: Font.Weight) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).text(12, .regular, Theme.ink3)
            if let value {
                secret(value.signed ? Format.signed(value.amount, 2) : Format.fixed(value.amount, 2), 13.5, weight, value.signed ? Theme.trend(value.amount) : Theme.ink)
            } else { Text("—").text(13.5) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func secret(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .regular, _ color: Color = Theme.ink) -> some View {
        if model.showsMoney { Text(text).text(size, weight, color) } else { Text("•••").text(size, .medium, Theme.ink3).tracking(1) }
    }

    private func row(_ position: Position) -> some View {
        let quote = model.quotes[position.symbol]
        return VStack(spacing: 3) {
            Hairline().padding(.bottom, 8)
            HStack(spacing: 6) {
                Text(model.name(position.symbol)).text(13.5, .semibold)
                Spacer()
                Text(quote.map { Format.fixed($0.price, $0.digits) } ?? "—").text(13.5, .medium)
                Text(quote.map { Format.signed($0.percent, 2, "%") } ?? "").text(12, .regular, Theme.trend(quote?.percent ?? 0))
            }
            HStack(spacing: 4) {
                Text("持有").text(12, .regular, Theme.ink3)
                secret("\(position.shares)", 12, .regular, Theme.ink2)
                Text("可卖").text(12, .regular, Theme.ink3).padding(.leading, 6)
                secret("\(position.sellable)", 12, .regular, Theme.ink2)
                Spacer()
                Text("成本").text(12, .regular, Theme.ink3)
                secret(position.averageCost.map { Format.fixed($0, 3) } ?? "—", 12, .regular, Theme.ink2)
            }
        }
        .padding(.bottom, 10).contentShape(Rectangle())
        .onTapGesture { model.route = .stock(position.symbol) }
        .contextMenu {
            Toggle("当天买的能卖", isOn: Binding(get: { model.item(position.symbol)?.sameDaySell ?? false }, set: { on in model.setSameDaySell(position.symbol, on: on) }))
        }
        .padding(.horizontal, 16)
    }

    private var log: some View {
        // 新的在上面；同一天按录入顺序倒着排
        let trades = model.saved.trades.enumerated().sorted { ($0.element.day, $0.offset) > ($1.element.day, $1.offset) }.map(\.element)
        let several = Set(trades.map(\.symbol)).count > 1
        return VStack(spacing: 0) {
            Hairline()
            if model.tradeForm == nil {
                HStack(spacing: 6) {
                    Text("买卖记录").text(13.5, .semibold)
                    Spacer()
                    Pill(title: "录底仓") { start(.opening, trades) }
                    Pill(title: "记一笔") { start(.buy, trades) }
                }
                .frame(height: 26).padding(.vertical, 8)
            } else { TradeFormView(model: model).padding(.vertical, 8) }
            if trades.isEmpty, model.tradeForm == nil {
                Text("先把手里已有的股票录成底仓，以后每次买卖记一笔").text(12, .regular, Theme.ink3).padding(.top, 4).padding(.bottom, 12)
            }
            let list = VStack(spacing: 0) { ForEach(trades) { TradeRow(model: model, trade: $0, showsName: several) } }
            if trades.count > 6 { ScrollView { list }.frame(height: TradeRow.height * 6) } else { list }
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private func start(_ side: Trade.Side, _ trades: [Trade]) {
        guard let symbol = trades.first?.symbol ?? model.stocks.first?.symbol else { return model.route = .search }
        model.tradeForm = TradeForm(side: side, symbol: symbol)
    }
}

extension Trade.Side {
    var title: String {
        switch self {
        case .buy: "买入"
        case .sell: "卖出"
        case .opening: "底仓"
        case .adjust: "分红"
        }
    }

    /// 记录前面那个小方块
    var badge: (text: String, color: Color) {
        switch self {
        case .buy: ("买", Theme.up)
        case .sell: ("卖", Theme.down)
        case .opening: ("底", Theme.blue)
        case .adjust: ("息", Theme.average)
        }
    }
}

/// 一笔记录。鼠标移上去右边出现删除
struct TradeRow: View {
    @Bindable var model: AppModel
    let trade: Trade
    let showsName: Bool
    @Local private var isHovering = false
    static let height: CGFloat = 31

    var body: some View {
        let badge = trade.side.badge, digits = model.quotes[trade.symbol]?.digits ?? 2
        HStack(spacing: 8) {
            Text(badge.text).font(.system(size: 11, weight: .semibold)).foregroundStyle(badge.color)
                .frame(width: 19, height: 19).background(RoundedRectangle(cornerRadius: 5).fill(badge.color.opacity(0.13)))
            if showsName { Text(model.name(trade.symbol)).text(12.5, .medium).lineLimit(1) }
            // 底仓没有真实日期，写出来反而误导
            if trade.side != .opening { Text(Format.shortDay(trade.day)).text(12, .regular, showsName ? Theme.ink3 : Theme.ink2) }
            Spacer(minLength: 4)
            if isHovering {
                IconButton(icon: "trash", label: "删除这笔") { model.removeTrade(trade) }
            } else if trade.side == .adjust {
                figures(trade.price > 0 ? "现金 \(Format.fixed(trade.price, 2))" : "", trade.shares > 0 ? "送 \(trade.shares)" : "")
            } else {
                figures(Format.fixed(trade.price, digits), "\(trade.shares) 股")
            }
        }
        .frame(height: Self.height).contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { Button("删除这笔", role: .destructive) { model.removeTrade(trade) } }
    }

    @ViewBuilder private func figures(_ price: String, _ shares: String) -> some View {
        Text(price).text(12.5, .medium)
        Group {
            if model.showsMoney { Text(shares).text(12.5, .regular, Theme.ink2) } else { Text("•••").text(12.5, .medium, Theme.ink3).tracking(1) }
        }
        .frame(width: 66, alignment: .trailing)
    }
}

/// 记一笔。只占两行：第一行顶替标题，选类型和日期；第二行是一条输入栏。回车或点对勾保存
struct TradeFormView: View {
    @Bindable var model: AppModel
    private enum Cell { case day, price, shares, fee }
    @FocusState private var focused: Cell?

    var body: some View {
        if let value = model.tradeForm {
            let form = model.binding(\.tradeForm, value), fee = value.automaticFee(model.saved.preferences.rates)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 2) {
                    Segmented(items: [Trade.Side.buy, .sell, .opening, .adjust].map { ($0, $0.title) }, selection: value.side, inset: 9) { form.wrappedValue.side = $0; form.wrappedValue.problem = nil }
                    Spacer(minLength: 4)
                    // 底仓是开始记账前就有的，不用填日期
                    if value.side != .opening {
                        cell(.day, "日期", form.day).multilineTextAlignment(.center).frame(width: 50, height: 23).background(RoundedRectangle(cornerRadius: 7).fill(Theme.fill))
                    }
                    IconButton(icon: "xmark", label: "收起") { model.tradeForm = nil }.padding(.trailing, -6)
                }
                .frame(height: 26)
                HStack(spacing: 0) {
                    stockMenu(value.symbol).padding(.leading, 10).padding(.trailing, 8)
                    divider
                    cell(.price, value.side == .opening ? "成本价" : value.side == .adjust ? "到账现金" : "价格", form.price).padding(.horizontal, 8)
                    divider
                    cell(.shares, value.side == .adjust ? "送股" : "股数", form.shares).padding(.horizontal, 8)
                    if value.side == .buy || value.side == .sell {
                        divider
                        cell(.fee, fee.map { "费 " + Format.fixed($0, 2) } ?? "费用", form.fee).padding(.horizontal, 8).frame(width: 66)
                    }
                    Button(action: save) {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(ButtonInk.inverse)
                            .frame(width: 30, height: 24).background(RoundedRectangle(cornerRadius: 7).fill(Theme.ink)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("保存").accessibilityLabel("保存").padding(.trailing, 4)
                }
                .frame(height: 32).background(RoundedRectangle(cornerRadius: 10).fill(Theme.fill))
                if let problem = value.problem { Text(problem).text(12, .regular, Theme.up).padding(.leading, 2).padding(.top, -2) }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(80)) // 等输入栏画出来
                focusInputBar()
            }
            .onChange(of: focused) { _, now in if now != nil { selectFocusedText() } }
            .onExitCommand { model.tradeForm = nil }
        }
    }

    /// 一打开就能直接打价格：把光标放进输入栏最左边那格。日期在上面一行，跳过
    private func focusInputBar() {
        guard let panel = NSApp.windows.lazy.compactMap({ $0 as? FloatingPanel }).first(where: { $0.isVisible && $0.canBecomeKey }),
              let lowest = panel.textFields.last?.frame.midY else { return }
        panel.textFields.first { abs($0.frame.midY - lowest) < 8 }.map { _ = panel.makeFirstResponder($0.field) }
    }

    private var divider: some View { Rectangle().fill(Theme.line).frame(width: 1, height: 16) }

    private func cell(_ cell: Cell, _ name: String, _ text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(name).foregroundStyle(Theme.ink3))
            // 没填时整格用灰色：光标不在里面的格子，提示字会跟着正文的颜色走
            .textFieldStyle(.plain).text(12.5, .regular, text.wrappedValue.isEmpty ? Theme.ink3 : Theme.ink).onSubmit(save).focused($focused, equals: cell).accessibilityLabel(name)
    }

    private func stockMenu(_ symbol: Symbol) -> some View {
        Menu {
            ForEach(model.stocks) { item in Button("\(model.name(item.symbol))　\(item.symbol.code)") { model.tradeForm?.symbol = item.symbol } }
            Divider()
            Button("别的股票…") { model.route = .search }
        } label: {
            HStack(spacing: 3) {
                Text(model.name(symbol)).text(12.5, .semibold).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.ink3)
            }.frame(height: 32).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("选股票")
    }

    private func save() {
        guard let form = model.tradeForm else { return }
        let first = model.saved.trades.filter { $0.symbol == form.symbol }.map(\.day).min()
        switch form.build(model.saved.preferences.rates, firstDay: first) {
        case .failure(let problem): model.tradeForm?.problem = problem.text
        case .success(let trade):
            if let problem = model.add(trade) { model.tradeForm?.problem = problem } else { model.tradeForm = nil }
        }
    }
}
