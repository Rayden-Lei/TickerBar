import QuoteCore
import SwiftUI

struct StockPage: View {
    @Bindable var model: AppModel
    let symbol: Symbol
    let actions: PanelActions
    /// 鼠标在图上的横坐标
    @Local private var cursor: CGFloat? = nil

    /// 鼠标指着的那一分钟或那一天
    private var picked: Int? {
        guard let cursor else { return nil }
        if model.chart == .minute { return MinuteChart.index(model.minutes[symbol]?.points ?? [], at: cursor, model.minuteWindow, symbol.market) }
        return DayChart.index(total: model.liveDayBars(symbol).count, at: cursor, model.dayWindow)
    }

    var body: some View {
        let quote = model.quotes[symbol]
        VStack(spacing: 0) {
            PageHeader(title: model.name(symbol), detail: symbol.market == .mainland ? symbol.code : "\(symbol.code)　\(symbol.market.name)", back: { model.route = .list }) { PinButton(model: model) }
            if let quote {
                head(quote)
                Hairline()
                HStack {
                    Segmented(items: [(.minute, "分时"), (.day, "日 K")], selection: model.chart) { model.chart = $0; cursor = nil; actions.refresh() }.fixedSize()
                    Spacer(minLength: 4)
                    legend
                }
                .padding(.leading, 14).padding(.trailing, 16).padding(.top, 9).padding(.bottom, 5)
                HStack(spacing: 12) { readout(quote); Spacer(minLength: 0) }.frame(height: 18).padding(.horizontal, 16)
                chart(quote)
                    .modifier(ChartGestures(cursor: $cursor, zoom: zoom, pan: pan, reset: { if model.chart == .minute { model.minuteWindow.reset() } else { model.dayWindow.reset() } }))
                    .overlay(alignment: .topTrailing) { subSwitch }
                HStack { note(quote) }.padding(.horizontal, 16).padding(.top, 3).padding(.bottom, 9)
            } else { Text("正在取行情").text(12.5, .regular, Theme.ink3).padding(.vertical, 40) }
            Hairline()
            AlertsView(model: model, symbol: symbol, actions: actions)
        }
    }

    private func zoom(_ factor: Double, at fraction: Double) {
        if model.chart == .minute { return model.minuteWindow.zoom(by: factor, at: fraction, total: symbol.market.clock.dayMinutes) }
        // 日 K 没往前翻时以最新一天为准，拉长后今天还在；翻过了就以鼠标为准
        model.dayWindow.zoom(by: factor, at: model.dayWindow.hidden == 0 ? 1 : fraction, total: model.liveDayBars(symbol).count)
    }

    private func pan(_ fraction: Double) {
        if model.chart == .minute { return model.minuteWindow.pan(by: fraction * model.minuteWindow.count, total: symbol.market.clock.dayMinutes) }
        model.dayWindow.pan(by: fraction * model.dayWindow.count, total: model.liveDayBars(symbol).count)
    }

    private func head(_ quote: Quote) -> some View {
        let color = Theme.trend(quote.percent), fixed = { (value: Decimal?) in value.flatMap { $0 > 0 ? Format.compact($0.double, quote.digits) : nil } ?? "—" }
        let top = [("今开", fixed(quote.open)), ("最高", fixed(quote.high)), ("最低", fixed(quote.low))]
        let money = ("成交", quote.amount > 0 ? Format.money(quote.amount) : "—"), last = ("昨收", fixed(quote.prevClose))
        let turnover = ("换手", quote.turnover.map { Format.fixed($0, 2) + "%" } ?? "—")
        // 指数只有四项；港美股没有涨跌停，换成市值和市盈率
        let facts = symbol.isIndex ? top + [last] : top + [money, last] + (symbol.market == .mainland
            ? [("涨停", fixed(quote.limitUp)), ("跌停", fixed(quote.limitDown))]
            : [("市值", quote.marketValue.map(Format.money) ?? "—"), ("市盈", quote.earningsRatio.map { Format.fixed($0, 2) } ?? "—")]) + [turnover]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Format.fixed(quote.price, quote.digits)).text(18, .semibold, color)
                if quote.isSuspended { Text("停牌").text(12.5, .regular, Theme.ink3) } else {
                    Text(Format.signed(quote.change, quote.digits)).text(12.5, .regular, color)
                    Text(Format.signed(quote.percent, 2, "%")).text(12.5, .regular, color)
                }
            }
            // 名字和数字同一行，省高度；列宽按内容来，四位数的价格再收紧一点才放得下
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { column in
                    if column > 0 { Spacer(minLength: 4) }
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(stride(from: column, to: facts.count, by: 4).map { facts[$0] }, id: \.0) { title, value in
                            HStack(spacing: quote.price >= 1000 ? 2 : 4) {
                                Text(title).text(11.5, .regular, Theme.ink3)
                                Text(value).text(12)
                            }.fixedSize()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 1).padding(.bottom, 8)
    }

    private var legend: some View {
        let days = model.saved.preferences.dayLines
        // 四条都写"日"会挤不下
        let keys = model.chart == .minute ? (symbol.isIndex ? [] : [("均价", Theme.average)]) : Array(zip(days.map { days.count > 3 ? "\($0)" : "\($0)日" }, Theme.dayLines))
        return HStack(spacing: keys.count > 3 ? 6 : 8) {
            ForEach(keys, id: \.0) { title, color in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 9, height: 2)
                    Text(title).text(12, .regular, Theme.ink2)
                }.fixedSize()
            }
        }
    }

    @ViewBuilder private func chart(_ quote: Quote) -> some View {
        if model.chart == .minute {
            if let series = model.minutes[symbol], !series.points.isEmpty { MinuteChart(quote: quote, series: series, sub: model.subChart, window: model.minuteWindow, picked: picked) } else { blank }
        } else {
            let bars = model.liveDayBars(symbol)
            if bars.isEmpty { blank } else { DayChart(quote: quote, bars: bars, averages: model.saved.preferences.dayLines, sub: model.subChart, window: model.dayWindow, picked: picked) }
        }
    }
    private var blank: some View { Text("暂无数据").text(12, .regular, Theme.ink3).frame(width: Theme.width, height: ChartLayout.height) }

    /// 副图右侧空白处点一下切换
    private var subSwitch: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach([(SubChart.volume, "量"), (.macd, "MACD")], id: \.0) { kind, title in
                let on = model.subChart == kind
                Button { model.subChart = kind } label: {
                    Text(title).text(11, on ? .semibold : .regular, on ? Theme.ink : Theme.ink3).frame(width: 40, height: 17, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, ChartLayout.price + ChartLayout.gap).padding(.trailing, ChartLayout.right - 47)
    }

    @ViewBuilder private func readout(_ quote: Quote) -> some View {
        let digits = quote.digits, fixed = { (value: Double) in Format.fixed(value, digits) }
        if model.chart == .minute {
            let series = model.minutes[symbol], prev = quote.prevClose.double
            if let series, let picked, series.points.indices.contains(picked) {
                let point = series.points[picked], move = prev > 0 ? (point.price / prev - 1) * 100 : 0
                Text(symbol.market.clock.label(minute: point.minute)).text(12, .semibold)
                pair("价", fixed(point.price), Theme.trend(move))
                pair("涨跌", Format.signed(move, 2, "%"), Theme.trend(move))
                if !symbol.isIndex { pair("均价", fixed(series.averages[picked])) }
            } else {
                pair("昨收", fixed(prev))
                if !symbol.isIndex, let average = series?.averages.last { pair("均价", fixed(average)) }
            }
        } else {
            let bars = model.liveDayBars(symbol)
            if let picked, bars.indices.contains(picked) {
                let bar = bars[picked], before = picked > 0 ? bars[picked - 1].close : bar.open
                let move = before > 0 ? (bar.close / before - 1) * 100 : 0
                Text(Format.shortDay(bar.day)).text(12, .semibold)
                pair("开", fixed(bar.open))
                pair("收", fixed(bar.close), Theme.trend(move))
                pair("涨跌", Format.signed(move, 2, "%"), Theme.trend(move))
            } else if !bars.isEmpty {
                let shown = bars[model.dayWindow.visible(total: bars.count)]
                pair("最高", fixed(shown.map(\.high).max() ?? 0))
                pair("最低", fixed(shown.map(\.low).min() ?? 0))
            }
        }
    }

    private func pair(_ title: String, _ value: String, _ color: Color = Theme.ink) -> some View {
        HStack(spacing: 4) {
            Text(title).text(12, .regular, Theme.ink2)
            Text(value).text(12, .semibold, color)
        }.fixedSize()
    }

    /// 量：当天多少、较昨、和前几天平均比；MACD：三个数
    @ViewBuilder private func note(_ quote: Quote) -> some View {
        if model.subChart == .volume {
            let note = model.volumeNote(symbol)
            Text(quote.volumeText).text(12, .regular, Theme.ink2)
            Spacer()
            Text(note.yesterday).text(12, .regular, Theme.ink2)
            Spacer()
            Text(note.average).text(12, .regular, Theme.ink2)
        } else {
            let minute = model.chart == .minute, bars = model.liveDayBars(symbol)
            let closes = minute ? (model.minutes[symbol]?.points.map(\.price) ?? []) : bars.map(\.close)
            let macd = Indicator.macd(closes), index = picked ?? closes.count - 1
            if macd.dif.indices.contains(index) {
                value("DIF", macd.dif[index], Theme.average)
                Spacer()
                value("DEA", macd.dea[index], Theme.blue)
                Spacer()
                value("MACD", macd.bars[index], Theme.trend(macd.bars[index]))
            } else { Text("—").text(12, .regular, Theme.ink3) }
        }
    }

    private func value(_ title: String, _ number: Double, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title).text(12, .regular, Theme.ink3)
            Text(Format.signed(number, 3)).text(12, .medium, color)
        }
    }
}

struct AlertsView: View {
    @Bindable var model: AppModel
    let symbol: Symbol
    let actions: PanelActions

    var body: some View {
        let alerts = model.saved.alerts.filter { $0.symbol == symbol }
        VStack(spacing: 0) {
            HStack {
                Text("提醒").text(13.5, .semibold)
                Spacer()
                IconButton(icon: model.alertForm == nil ? "plus" : "xmark", label: model.alertForm == nil ? "添加提醒" : "取消") {
                    model.alertForm = model.alertForm == nil ? AlertForm(symbol: symbol) : nil
                }
            }
            if let value = model.alertForm, value.symbol == symbol {
                let form = model.binding(\.alertForm, value)
                VStack(alignment: .leading, spacing: 8) {
                    Segmented(items: PriceAlert.Kind.allCases.map { ($0, $0.title) }, selection: form.wrappedValue.kind, inset: 10) { form.wrappedValue.choose($0) }
                    HStack(spacing: 9) {
                        Field(title: "", text: form.price, prompt: form.wrappedValue.kind.prompt, submit: save)
                        Pill(title: "保存", isMain: true, action: save)
                    }
                    if let problem = form.wrappedValue.problem { Text(problem).text(12, .regular, Theme.up) }
                }
                .padding(.vertical, 6)
            }
            ForEach(alerts) { row($0) }
            if alerts.isEmpty, model.alertForm == nil {
                Text("还没有").text(12, .regular, Theme.ink3).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
            }
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.top, 7).padding(.bottom, 12)
    }

    private func row(_ alert: PriceAlert) -> some View {
        HStack(spacing: 8) {
            Text(alert.title(digits: model.quotes[symbol]?.digits ?? 2)).text(13)
            Spacer()
            Text(state(alert)).text(12, .regular, Theme.ink3)
            Switch(label: alert.kind.title, isOn: alert.isOn) { on in change(alert) { $0.isOn = on } }
        }
        .frame(height: 26).padding(.trailing, 4).contentShape(Rectangle())
        .contextMenu { Button("删除", role: .destructive) { model.update { $0.alerts.removeAll { $0.id == alert.id } } } }
    }

    private func state(_ alert: PriceAlert) -> String {
        guard let quote = model.quotes[symbol] else { return "" }
        let clock = symbol.market.clock, fired = alert.firedDay == clock.day(of: Date())
        // 急涨跌一天能响好几次，写上次是几点；涨跌幅响过还可能回落再反向，照样写差多少
        if alert.kind == .swing { return fired ? alert.firedAt.map { "\(Format.shortClock(clock.clock(of: $0))) 响过" } ?? "" : "" }
        if fired, alert.kind != .percent || alert.isOver(quote) { return "已响" }
        return alert.gap(quote).map { "差 \(Format.fixed($0, 1))%" } ?? ""
    }

    private func change(_ alert: PriceAlert, _ edit: (inout PriceAlert) -> Void) {
        model.update { state in
            guard let index = state.alerts.firstIndex(where: { $0.id == alert.id }) else { return }
            edit(&state.alerts[index])
        }
    }

    private func save() {
        guard let form = model.alertForm else { return }
        let quote = model.quotes[symbol], price: Decimal
        switch form.line {
        case .success(let line): price = line
        case .failure(let problem): model.alertForm?.problem = problem.text; return
        }
        // 已经越过的线一设上就会响，多半是填反了
        if let now = quote?.price, form.kind == .rise && price <= now || form.kind == .fall && price >= now {
            model.alertForm?.problem = "现价 \(Format.fixed(now, quote?.digits ?? 2))，已经到了"
            return
        }
        var alert = PriceAlert(symbol: symbol, kind: form.kind, price: price)
        // 今天已经涨跌过线的，当作响过，不然刚存上就响。反方向和明天照常
        let now = Date()
        if form.kind == .percent, let quote, quote.day == symbol.market.clock.day(of: now), alert.isOver(quote) { alert.markFired(quote: quote, now: now) }
        model.update { $0.alerts.append(alert) }
        model.alertForm = nil
        actions.askToNotify()
    }
}

extension PriceAlert.Kind {
    var title: String {
        switch self {
        case .rise: "涨到"
        case .fall: "跌到"
        case .closeBelow: "收盘低于"
        case .percent: "涨跌幅"
        case .swing: "急涨跌"
        }
    }

    /// 空输入框里的提示
    var prompt: String {
        switch self {
        case .rise, .fall, .closeBelow: "价格"
        case .percent: "当天涨跌超过 %"
        case .swing: "\(PriceTrail.minutes) 分钟内涨跌超过 %"
        }
    }
}
