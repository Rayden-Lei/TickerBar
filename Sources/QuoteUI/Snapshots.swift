#if DEBUG
import AppKit
import QuoteCore
import QuoteData
import SwiftUI

/// 开发用：把每个页面渲染成图片，不用打开程序就能核对界面。发布版不包含。
public enum Snapshots {
    @MainActor
    public static func render(state: URL, to output: URL) async throws {
        _ = NSApplication.shared
        let model = AppModel(store: StateStore(folder: state)), feed = MarketFeed()
        let symbols = model.saved.watch.map(\.symbol) + Symbol.worldIndices
        model.quotes = try await feed.quotes(symbols)
        model.world = try await feed.worldQuotes()
        for symbol in symbols {
            model.minutes[symbol] = try await feed.minutes(symbol)
            if symbol.isIndex, symbol.market == .mainland { continue }
            // 这个接口偶尔超时，缺了只是"较昨"显示成横线，不影响核对版式
            do { model.volumes[symbol] = try await feed.volumeHistory(symbol) } catch { print("量能没取到 \(symbol.id)：\(error.localizedDescription)") }
            model.dayBars[symbol] = try await feed.dayBars(symbol)
        }
        model.marketAmounts = try await feed.marketAmountHistory()
        model.breadth = try await feed.breadth()
        model.limits = try await feed.limits(day: model.marketDay)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let first = model.stocks[0].symbol
        let pages: [(String, () -> Void)] = [
            ("1自选", {}), ("2持仓", { model.tab = .hold; model.showsMoney = true }), ("3持仓打码", { model.showsMoney = false }),
            ("4记一笔", { model.showsMoney = true; model.tradeForm = TradeForm(side: .sell, symbol: first, price: "10.5", shares: "100") }), ("4录底仓", { model.tradeForm = TradeForm(side: .opening, symbol: first, price: "10", shares: "1000") }),
            ("4空表单", { model.tradeForm = TradeForm(symbol: Symbol("sh510300")!); model.tradeForm?.problem = "价格不对" }),
            ("5分时", { model.tradeForm = nil; model.route = .stock(first) }), ("5分时茅台", { model.route = .stock(Symbol("sh600519")!) }), ("6分时MACD", { model.route = .stock(first); model.subChart = .macd }),
            ("7日K", { model.chart = .day; model.subChart = .volume }), ("8日KMACD", { model.subChart = .macd }),
            ("8日K四条均线", { model.subChart = .volume; model.update { $0.preferences.dayLines = [120, 150, 200, 250] } }),
            ("8日K拉长", { model.dayWindow.zoom(by: 60.0 / 22, at: 1, total: 321) }), ("8日K缩短", { model.dayWindow.zoom(by: 22.0 / 240, at: 1, total: 321) }),
            ("8分时拉长", { model.dayWindow.reset(); model.chart = .minute; model.minuteWindow.zoom(by: 4, at: 0.4, total: 240) }),
            ("9加提醒", { model.minuteWindow.reset(); model.chart = .day; model.alertForm = AlertForm(symbol: first, price: "11") }),
            ("9加急涨跌", {
                model.update { $0.alerts += [PriceAlert(symbol: first, kind: .percent, price: 3), PriceAlert(symbol: first, kind: .swing, price: 2)] }
                model.alertForm?.choose(.swing)
            }),
            ("A搜索", { model.alertForm = nil; model.route = .search; model.search.hits = [SearchHit(symbol: first, name: model.name(first)), SearchHit(symbol: Symbol("sh588000")!, name: "科创50ETF华夏")] }),
            ("B设置", { model.route = .settings }),
            ("C全球", { model.route = .list; model.scope = .global; model.indexShown = Symbol("hkHSTECH")!; model.chart = .minute }),
            ("D恒生科技", { model.route = .stock(Symbol("hkHSTECH")!) }), ("D腾讯", { model.route = .stock(Symbol("hk00700")!) }),
            ("D苹果", { model.route = .stock(Symbol("usAAPL.OQ")!) }), ("D苹果日K", { model.chart = .day }), ("D纳指日K", { model.route = .stock(.nasdaq) }),
        ]
        for (name, prepare) in pages {
            prepare()
            for dark in [false, true] {
                try save(PanelView(model: model, actions: PanelActions()).background(dark ? Color(white: 0.12) : Color(white: 0.94)), dark, output.appending(path: "\(name)\(dark ? "深" : "浅").png"))
            }
        }
        for dark in [false, true] {
            for loud in [false, true] {
                model.update { $0.preferences.isLoud = loud }
                let bars = VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.barItems) { item in
                        let image = TickerImage.make(title: loud ? model.name(item.symbol) : item.alias, quote: model.quotes[item.symbol], series: model.minutes[item.symbol], loud: loud,
                                                     width: TickerImage.width(titles: model.barItems.map { loud ? model.name($0.symbol) : $0.alias }, loud: loud))
                        VStack(alignment: .leading, spacing: 5) {
                            Image(nsImage: image).renderingMode(loud ? .original : .template).foregroundStyle(Color.primary)
                            BubbleView(model: model, symbol: item.symbol).clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                    }
                    Image(nsImage: TickerImage.neutral).renderingMode(.template)
                }
                try save(bars.padding(12).background(dark ? Color(white: 0.2) : Color(white: 0.85)), dark, output.appending(path: "0菜单栏\(loud ? "正常" : "隐蔽")\(dark ? "深" : "浅").png"))
            }
        }
    }

    @MainActor
    private static func save(_ view: some View, _ dark: Bool, _ url: URL) throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
