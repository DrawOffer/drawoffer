import Foundation
import Testing
@testable import DrawOfferCore

@Test func mockSessionKeepsTheDesignAtFullSize() {
    let layout = MockSessionLayout.design
    #expect(layout.k == 1 && layout.column == 1120 && layout.wide == 900 && layout.answerHeight == 300)
    // Figma 05.02：题号在 211，底部一行从 830 起（留边 12 以内）
    #expect(layout.y(175) == 199 && layout.foot == 818)
    #expect([48, 49, 93, 94, 160, 161].map { layout.question(count: $0).size } == [46, 36, 36, 28, 28, 22])
}

@Test(arguments: [CGSize(width: 840, height: 732), CGSize(width: 1080, height: 732), CGSize(width: 1920, height: 1080)])
func mockSessionScalesWithTheWindow(window: CGSize) {
    let layout = MockSessionLayout(window: window)
    // 题目在顶行下面，提示在底部一行上面，写字区不压到底部
    #expect(layout.y(175) >= 44)
    #expect(layout.y(716) < layout.foot)
    #expect(layout.y(MockSessionLayout.answerTop) + layout.answerHeight < layout.foot)
    #expect(layout.column <= layout.width)
    #expect(layout.font(14) >= 11 && layout.font(13) >= 10)
}

@Test func sidebarFollowsTheWindow() {
    #expect(SidebarLayout.fits(window: 1080))
    #expect(!SidebarLayout.fits(window: 1079))
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 890)
    // 往左变宽，右边不动
    #expect(SidebarLayout.grown(CGRect(x: 500, y: 60, width: 840, height: 732), in: screen) == CGRect(x: 259, y: 60, width: 1081, height: 732))
    // 左边不够就贴住屏幕左边
    #expect(SidebarLayout.grown(CGRect(x: 100, y: 60, width: 840, height: 732), in: screen)?.minX == 0)
    // 屏幕本身放不下
    #expect(SidebarLayout.grown(CGRect(x: 0, y: 0, width: 840, height: 732), in: CGRect(x: 0, y: 0, width: 1000, height: 800)) == nil)
}

@Test func noticeTimeReadsInBeijing() throws {
    let now = try #require(ISOTime.parse("2026-12-23T04:00:00Z"))
    #expect(NoticeTime.text(ISOTime.parse("2026-12-23T01:05:00Z"), now: now) == "09:05")
    // 北京时间已经是 23 日
    #expect(NoticeTime.isToday(ISOTime.parse("2026-12-22T16:30:00Z"), now: now))
    #expect(NoticeTime.text(ISOTime.parse("2026-12-10T01:00:00Z"), now: now) == "12 月 10 日")
    #expect(NoticeTime.text(ISOTime.parse("2025-12-10T01:00:00Z"), now: now) == "2025 年 12 月 10 日")
    #expect(NoticeTime.text(nil, now: now).isEmpty)
}
