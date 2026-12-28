import Foundation
import Testing
@testable import DrawOfferCore

@Test func reverseQuestionsAreLeftOutOfPractice() {
    for text in ["你有什么想问我的吗？", "最后，你还有什么问题吗", "反问环节", "有问题吗？"] { #expect(NoteContent.isReversePrompt(text)) }
    for text in ["这种设计有什么问题？", "先做个自我介绍吧", "Kafka 消费者组重平衡时会发生什么？"] { #expect(!NoteContent.isReversePrompt(text)) }
}

@Test func directionTabsCollapseButKeepThePickedOne() {
    func fit(_ width: Double, picked: Int? = nil) -> Int {
        NoteDirections.fit(available: width, gap: 10, all: 50, widths: [50, 50, 50], more: 40, picked: picked, extra: nil)
    }
    #expect(fit(230) == 3)
    #expect(fit(229) == 2)
    // 选中的在「更多」里，也要给它留位置
    #expect(fit(229, picked: 2) == 1)
    #expect(fit(60) == 0)
}

@Test func noteAnswersKeepOnlyLightMarkdown() {
    #expect(NoteAnswer.parse("## 要点\n先说结论\n再说原因\n\n1. **身份**：一句话\n2. 主线\n  - 细节\n```swift\nlet a = 1\n```") == [
        .bold("要点"), .text("先说结论\n再说原因"), .item(marker: "1.", text: "**身份**：一句话", depth: 0), .item(marker: "2.", text: "主线", depth: 0),
        .item(marker: nil, text: "细节", depth: 1), .code("let a = 1"),
    ])
    #expect(NoteAnswer.parse("  \n").isEmpty)
}

@Test func noteQuotesReadTheQuestionNumberFromEitherPlace() {
    let sent = JSONValue.object(["type": .string("interview_note"), "id": .string("9"), "label": .string("虚构科技后端二面"), "question_no": .number(3)])
    #expect(NoteQuote(sent)?.head == "面经 · 虚构科技后端二面 · 第 3 题")
    let stored = JSONValue.object(["type": .string("interview_note"), "id": .string("9"), "label": .string("虚构科技后端二面"), "question_no": .null,
                                   "description": .string("第 12 题\n怎么设计限流？\n追问：分布式呢")])
    #expect(NoteQuote(stored)?.number == 12 && NoteQuote(stored)?.question == "怎么设计限流？")
    #expect(NoteQuote(.object(["type": .string("resume")])) == nil)
}
