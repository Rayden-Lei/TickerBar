import Testing
@testable import QuoteCore

struct ChartWindowTests {
    @Test func 平时显示最近六十天() {
        let window = ChartWindow.day
        #expect(window.start(total: 321) == 261 && window.visible(total: 321) == 261..<321 && window.isNormal)
    }

    @Test func 以右边为准拉长时最新一天不动() {
        var window = ChartWindow.day
        window.zoom(by: 2, at: 1, total: 321)
        #expect(window.count == 30 && window.hidden == 0 && window.visible(total: 321) == 291..<321)
        window.zoom(by: 0.25, at: 1, total: 321)
        #expect(window.count == 120 && window.visible(total: 321) == 201..<321)
    }

    @Test func 以鼠标为准拉长时鼠标下那一分钟不动() {
        var window = ChartWindow.minute(.mainland)
        window.zoom(by: 2, at: 0.25, total: 240)
        #expect(window.count == 120 && window.start(total: 240) + 0.25 * window.count == 60)
        window.zoom(by: 0.5, at: 0.25, total: 240)
        #expect(window.isNormal)
    }

    @Test func 缩放有上下限() {
        var window = ChartWindow.day
        window.zoom(by: 1000, at: 1, total: 321); #expect(window.count == 20)
        window.zoom(by: 0.0001, at: 1, total: 321); #expect(window.count == 240)
        window.zoom(by: 0, at: 1, total: 321); window.zoom(by: .infinity, at: 1, total: 321)
        #expect(window.count == 240)
        var minute = ChartWindow.minute(.mainland)
        minute.zoom(by: 0.5, at: 0.5, total: 240); #expect(minute.isNormal)
    }

    @Test func 左右移动不会拖出头() {
        var window = ChartWindow.day
        window.pan(by: -5, total: 321); #expect(window.hidden == 0)
        window.pan(by: 10.5, total: 321); #expect(window.visible(total: 321) == 250..<311)
        window.pan(by: 9999, total: 321); #expect(window.start(total: 321) == 0 && window.hidden == 261)
        window.showLatest(); #expect(window.isNormal)
    }

    @Test func 新股天数不够时从左排起() {
        var window = ChartWindow.day
        #expect(window.start(total: 12) == 0 && window.visible(total: 12) == 0..<12)
        window.pan(by: 5, total: 12); #expect(window.hidden == 0)
        window.zoom(by: 0.5, at: 0.5, total: 12); #expect(window.count == 60)
        #expect(window.visible(total: 0).isEmpty)
    }
}
