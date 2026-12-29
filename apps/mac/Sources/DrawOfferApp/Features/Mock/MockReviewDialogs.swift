import DrawOfferCore
import SwiftUI

/// 评分申诉（Figma 09 · 08.07；Web `ReviewDialogs.JudgeDialog`）：选自己觉得实际达到的程度，可以补一句说明；选回系统判的那一级就是撤销。
struct MockJudgeDialog: View {
    let question: MockRV.Question
    let busy: Bool
    let save: (Int?, String?) -> Void
    let close: () -> Void
    @State private var picked: Int?
    @State private var reason = ""

    var body: some View {
        let options: [(value: Int, title: String)] = question.layered
            ? MockRV.levels.enumerated().map { ($0.offset + 1, $0.element) }
            : [(max(0, question.expected - 2), "没说清"), (max(1, question.expected - 1), "说了一半"), (question.expected, "说清了")]
        let current = picked ?? question.level ?? question.aiLevel ?? options[0].value
        let shown = options.contains { $0.value == current } ? current : options[0].value
        let ai = question.aiLevel
        let name: String? = ai.flatMap { $0 <= 0 ? "没到「了解」" : question.layered ? "「\(MockRV.levelLabel($0))」" : nil }
        MockConfirmCard(title: "这题判得不对？", desc: "选你觉得自己实际达到的程度，本题会按它重新显示。", confirm: "确认修改", width: 520, busy: busy,
                        onConfirm: { save(shown == ai ? nil : shown, reason.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue) }, onCancel: close) {
            VStack(alignment: .leading, spacing: 12) {
                MockJudgeSeg(options: options.map { ($0.value, $0.title) }, current: shown) { picked = $0 }
                if let name {
                    Text(verbatim: question.score.map { "系统判为\(name)，\($0) 分。选其他程度后，本题的结论会按新程度重新显示。" } ?? "系统判为\(name)。")
                        .font(V3.sans(12)).foregroundStyle(V3.quiet).lineHeight(12, 19).fixedSize(horizontal: false, vertical: true)
                }
                TextEditor(text: $reason).font(V3.sans(12.5)).foregroundStyle(V3.txt).scrollContentBackground(.hidden).padding(.horizontal, 7).padding(.vertical, 10)
                    .frame(height: 64).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(V3.cl))
                    .overlay(alignment: .topLeading) {
                        if reason.isEmpty { Text("补充说明（选填）：比如追问 2 我其实讲到了写时复制").font(V3.sans(12.5)).foregroundStyle(V3.quiet).padding(.horizontal, 12).padding(.vertical, 10).allowsHitTesting(false) }
                    }
                    .onChange(of: reason) { _, value in if value.count > 300 { reason = String(value.prefix(300)) } }
                    .accessibilityLabel("补充说明（选填）")
            }.padding(.top, 20)
        }
    }
}

/// 判得不对里选层的分段（Figma 09 · 10.06）：撑满 × 40 的浅灰底，每格等宽，选中的是 33 高的白底小圆角。
private struct MockJudgeSeg: View {
    let options: [(Int, String)]
    let current: Int
    let pick: (Int) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let on = value == current
                Button { pick(value) } label: {
                    Text(verbatim: title).font(V3.sans(13, weight: on ? .medium : .regular)).foregroundStyle(on ? V3.txt : V3.sub)
                        .frame(maxWidth: .infinity).frame(height: 33)
                        .background {
                            if on { RoundedRectangle(cornerRadius: 5).fill(.white).shadow(color: .black.opacity(0.12), radius: 1, y: 1).shadow(color: .black.opacity(0.06), radius: 0.5) }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 5.5).padding(.vertical, 3.5).frame(height: 40)
        .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .contain).accessibilityLabel("答到的层")
    }
}

/// 修改识别稿（Figma 09 · 10.08）：一轮回答一个输入框；还有重新评分次数时保存后这题重新评分。
struct MockEditDialog: View {
    let question: MockRV.Question
    let remaining: Int
    let busy: Bool
    let save: ([String: String]) -> Void
    let close: () -> Void
    @State private var drafts: [String: String] = [:]

    var body: some View {
        let turns = question.turns.filter(\.editable)
        MockConfirmCard(title: "修改识别稿", desc: remaining > 0 ? "只改听错的字，保存后这题会重新评分。" : "只改听错的字。这题的重新评分次数已用完，保存后只更新文字。",
                        confirm: remaining > 0 ? "保存并重新评分" : "保存", width: 520, busy: busy, busyLabel: "正在保存…", onConfirm: { save(drafts) }, onCancel: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(turns) { turn in
                        VStack(alignment: .leading, spacing: 6) {
                            if turns.count > 1 { Text(verbatim: turn.ask).font(V3.sans(12)).foregroundStyle(MockPalette.fnt) }
                            TextEditor(text: Binding(get: { drafts[turn.id] ?? turn.answer ?? "" }, set: { drafts[turn.id] = $0 }))
                                .font(V3.sans(14)).lineSpacing(24 - 14 * 1.2).foregroundStyle(V3.txt).scrollContentBackground(.hidden).padding(.horizontal, 9).padding(.vertical, 10)
                                .frame(minHeight: 150).background(MockPalette.chip, in: RoundedRectangle(cornerRadius: 10))
                                .accessibilityLabel("修改识别稿")
                        }
                    }
                }
            }
            .frame(maxHeight: 360).padding(.top, 20)
        }
        .onAppear { drafts = Dictionary(uniqueKeysWithValues: turns.map { ($0.id, $0.answer ?? "") }) }
    }
}
