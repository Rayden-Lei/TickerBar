import AppKit
import QuoteCore

/// 菜单栏上那一项画成图片：代号、平滑走势、两行小字。
/// 隐蔽样式是模板图，颜色由系统按菜单栏深浅决定；正常样式自己上红绿色。
enum TickerImage {
    static let height: CGFloat = 22
    private static let numbers: CGFloat = 35, chart: CGFloat = 40, gap: CGFloat = 8, titleGap: CGFloat = 6

    private static func font(loud: Bool) -> NSFont { .systemFont(ofSize: loud ? 11.5 : 11, weight: .medium) }

    private static func titleWidth(_ title: String, loud: Bool) -> CGFloat {
        min(ceil((title as NSString).size(withAttributes: [.font: font(loud: loud)]).width), 90)
    }

    /// 总宽度按轮播里最宽的代号（或股票名）来定：换股票时旁边的图标不会跟着挪
    static func width(titles: [String], loud: Bool) -> CGFloat {
        (titles.map { titleWidth($0, loud: loud) }.max() ?? 0) + titleGap + chart + gap + numbers
    }

    static func make(title: String, quote: Quote?, series: MinuteSeries?, loud: Bool, width: CGFloat) -> NSImage {
        let size = NSSize(width: width, height: height)
        let image = NSImage(size: size, flipped: true) { _ in
            draw(title: title, quote: quote, series: series, loud: loud, width: size.width)
            return true
        }
        image.isTemplate = !loud
        return image
    }

    private static func draw(title: String, quote: Quote?, series: MinuteSeries?, loud: Bool, width: CGFloat) {
        let ink = loud ? NSColor.labelColor : .black
        let trend = loud ? NSColor(Theme.trend(quote?.percent ?? 0)) : .black
        // 走势图紧跟名字；名字比最宽的短时，多出来的宽度给走势图，不在中间留空
        let chartX = titleWidth(title, loud: loud) + titleGap, chartWidth = width - numbers - gap - chartX

        let name = NSMutableParagraphStyle()
        name.lineBreakMode = .byTruncatingTail
        text(title, font(loud: loud), ink, NSRect(x: 0, y: 4, width: chartX - titleGap + 1, height: 15), name)

        let right = NSMutableParagraphStyle()
        right.alignment = .right; right.lineBreakMode = .byClipping
        let area = { (y: CGFloat) in NSRect(x: width - numbers - 6, y: y, width: numbers + 6, height: 11) }
        text(quote.map { $0.isSuspended ? "停牌" : Format.tightPercent($0.percent) } ?? "—", .monospacedDigitSystemFont(ofSize: 9, weight: .regular), loud ? trend : ink.withAlphaComponent(0.75), area(0.5), right)
        text(quote.map(Format.tightPrice) ?? "—", .monospacedDigitSystemFont(ofSize: 9, weight: .medium), trend, area(10), right)

        guard let quote, let series, !series.points.isEmpty else { return }
        let box = NSRect(x: chartX, y: 4, width: chartWidth, height: 14), (line, end) = curve(series, now: quote.price.double, in: box)
        trend.withAlphaComponent(loud ? 1 : 0.72).setStroke()
        line.lineWidth = 1.3; line.lineCapStyle = .round; line.lineJoinStyle = .round
        line.stroke()
        trend.setFill()
        NSBezierPath(ovalIn: NSRect(x: end.x - 1.7, y: end.y - 1.7, width: 3.4, height: 3.4)).fill()
    }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor, _ rect: NSRect, _ style: NSParagraphStyle) {
        (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    /// 取 24 段的均价连成平滑曲线，末点是现价。开盘第一个小时横轴按一小时算，免得缩成一个点。
    static func curve(_ series: MinuteSeries, now: Double, in box: NSRect) -> (NSBezierPath, CGPoint) {
        let radius: CGFloat = 1.7, last = Double(series.points.last?.minute ?? 0), span = max(60, last), parts = 24.0
        var sums: [Int: (total: Double, count: Double)] = [:]
        for point in series.points {
            let slot = min(Int(parts) - 1, Int(Double(point.minute) / span * parts))
            sums[slot, default: (0, 0)].total += point.price
            sums[slot, default: (0, 0)].count += 1
        }
        var values = sums.sorted { $0.key < $1.key }.map { (x: Double($0.key) / parts, y: $0.value.total / $0.value.count) }
        let end = max(last / span, (values.last?.x ?? 0) + 0.5 / parts)
        values.append((end, now))
        let low = values.map(\.y).min()!, high = values.map(\.y).max()!
        let spots = values.map { value in
            CGPoint(x: box.minX + 0.7 + value.x * (box.width - radius - 1.2),
                    y: high > low ? box.minY + radius + (high - value.y) / (high - low) * (box.height - radius * 2) : box.midY)
        }
        let path = NSBezierPath()
        path.move(to: spots[0])
        let keep = { (y: CGFloat) in min(box.maxY - radius, max(box.minY + radius, y)) }
        for index in 1..<max(1, spots.count) {
            let a = spots[index - 1], b = spots[index], before = index > 1 ? spots[index - 2] : a, after = index + 1 < spots.count ? spots[index + 1] : b
            path.curve(to: b, controlPoint1: CGPoint(x: a.x + (b.x - before.x) / 6, y: keep(a.y + (b.y - before.y) / 6)),
                       controlPoint2: CGPoint(x: b.x - (after.x - a.x) / 6, y: keep(b.y - (after.y - a.y) / 6)))
        }
        return (path, spots.last!)
    }

    /// 一键隐藏后显示的普通图标
    static let neutral: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: height), flipped: true) { _ in
            NSColor.black.setStroke()
            let frame = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 6, width: 13, height: 10.5), xRadius: 2.8, yRadius: 2.8)
            frame.move(to: NSPoint(x: 5.6, y: 9.7)); frame.line(to: NSPoint(x: 12.4, y: 9.7))
            frame.move(to: NSPoint(x: 5.6, y: 12.8)); frame.line(to: NSPoint(x: 9.6, y: 12.8))
            frame.lineWidth = 1.3; frame.lineCapStyle = .round
            frame.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// 放在菜单栏按钮里，负责上下滑动的切换。自己不接鼠标，点击都交给按钮。
final class TickerView: NSView {
    private var front = NSImageView(), back = NSImageView()
    /// 第几次滑动。连着按快捷键时，上一次的收尾不能动到这一次的图
    private var round = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for view in [front, back] { view.imageScaling = .scaleNone; addSubview(view) }
        back.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("不从 nib 加载") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        front.frame = bounds
    }

    func show(_ image: NSImage) { front.image = image }

    func slide(to image: NSImage, up: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window != nil else { return show(image) }
        let height = up ? bounds.height : -bounds.height
        settle()
        round += 1
        let mine = round
        back.image = image
        back.frame = bounds.offsetBy(dx: 0, dy: -height)
        back.alphaValue = 0; back.isHidden = false
        let (old, new) = (front, back)
        front = new; back = old
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.42
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            new.animator().frame = bounds
            new.animator().alphaValue = 1
            old.animator().frame = bounds.offsetBy(dx: 0, dy: height)
            old.animator().alphaValue = 0
        } completionHandler: { MainActor.assumeIsolated { if mine == self.round { old.isHidden = true } } }
    }

    /// 上一次还没滑完就立刻摆到终点
    private func settle() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            front.animator().frame = bounds
            front.animator().alphaValue = 1
            back.animator().alphaValue = 0
        }
        back.isHidden = true
    }
}
