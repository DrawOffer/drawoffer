import Foundation
import Testing
@testable import DrawOfferCore

@Test func mockPracticeResultKindAndMeta() {
    #expect(MockPracticeResult.isPractice(.object(["practice_focus": .object(["mode": .string("single")])])))
    #expect(!MockPracticeResult.isPractice(.object(["practice_focus": .object(["mode": .string("experience")])])))
    #expect(!MockPracticeResult.isPractice(.object(["practice_focus": .null])))
    #expect(MockPracticeResult.meta(count: 3, day: "11-20", minutes: 14) == "练这 3 处 · 11-20 · 3 题 · 14 分钟")
    #expect(MockPracticeResult.meta(count: 1, day: "11-20", minutes: nil) == "练这一处 · 11-20 · 1 题")
}
