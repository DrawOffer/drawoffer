import Foundation
import Testing
@testable import DrawOfferCore

@Test func homeHeroFollowsTheDesign() {
    // A1 / A5：1080 × 732 带侧栏（窗口再窄侧栏就收起，内容区仍是这么宽）
    let small = HomeHeroLayout(size: CGSize(width: 839, height: 732))
    #expect(!small.large)
    #expect(small.textX == 48)
    #expect(small.front == CGPoint(x: 483, y: 179))
    #expect(small.back == CGPoint(x: 473, y: 157))
    // A4：1080 × 732 收起侧栏
    let collapsed = HomeHeroLayout(size: CGSize(width: 1080, height: 732))
    #expect(collapsed.large)
    #expect(collapsed.textX == 88)
    #expect(collapsed.front == CGPoint(x: 630, y: 126))
    #expect(collapsed.back == CGPoint(x: 540, y: 106))
    // A6：1392 × 900
    let wide = HomeHeroLayout(size: CGSize(width: 1151, height: 900))
    #expect(wide.textX == 112)
    #expect(wide.front == CGPoint(x: 712, y: 210))
}

@Test func homeHeroNeverOverlapsOrLeavesTheWindow() {
    for width in stride(from: 839.0, through: 2200, by: 7) {
        for height in [732.0, 820, 1100] {
            let layout = HomeHeroLayout(size: CGSize(width: width, height: height))
            // 最长的一行说明是 24 个字、15 号
            #expect(layout.textWidth >= 360)
            // 纸转 3° 后的右边，和纸下提示的底边
            #expect(layout.front.x + layout.paper.width + layout.paper.height * 0.053 <= width - 40)
            #expect(layout.front.y - layout.paper.width * 0.053 >= 52)
            #expect(layout.hintY + 8 <= height - 40)
        }
    }
}

@Test func mockSessionKeepsTheDesignAtFullSize() {
    let layout = MockSessionLayout.design
    #expect(layout.width == 1368 && layout.height == 828)
    #expect(layout.shift == 0 && layout.column == 1120 && layout.wide == 900)
    #expect(layout.foot == 740 && layout.answerHeight == 300 && layout.aboveFoot(696) == 696)
    #expect(layout.orbitRadius == 345 && layout.orbitQuoteWidth == 230)
    // 与 Web 的分档一致：48 / 93 / 160 字
    #expect([48, 49, 93, 94, 160, 161].map { layout.question(count: $0).size } == [46, 36, 36, 28, 28, 22])
}

@Test(arguments: [840.0, 1080]) func mockSessionFitsSmallWindows(width: Double) {
    let layout = MockSessionLayout(window: CGSize(width: width, height: 732))
    // 题目在顶行下面，语音作答的按钮、提示和底部一行依次排开
    #expect(layout.y(175) >= 44)
    #expect(layout.y(577) + 38 < layout.aboveFoot(696))
    #expect(layout.aboveFoot(696) + 20 < layout.foot)
    #expect(layout.answerHeight >= 240)
    #expect(layout.wide == min(900, width - 24 - 96))
    // 选题动画：来源圈、间距和原句加起来不超过半个窗口
    #expect(layout.orbitRadius + 82 + layout.orbitQuoteWidth <= layout.center)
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

@Test func careerListKeepsNamesReadable() {
    for width in stride(from: 743.0, through: 1600, by: 13) {
        for showCategory in [true, false] {
            let widths = CareerListColumns.widths(total: width, showCategory: showCategory)
            #expect(widths.count == (showCategory ? 6 : 5))
            #expect(abs(widths.reduce(0, +) - width) < 0.01)
            #expect(widths[0] >= 200)
            #expect(widths.allSatisfy { $0 >= 84 })
        }
    }
    // 宽窗口照 Web 等分
    #expect(CareerListColumns.widths(total: 1260, showCategory: true).allSatisfy { abs($0 - 210) < 0.01 })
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
