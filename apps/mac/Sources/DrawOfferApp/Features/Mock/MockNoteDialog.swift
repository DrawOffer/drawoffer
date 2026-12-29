import AppKit
import DrawOfferCore
import SwiftUI

/// 投稿这场面经（Web `SubmitNoteDialog`）：只投面试官问的题，不含回答和评分；勾选确认后提交审核。
struct MockNoteDialog: View {
    @Environment(SessionStore.self) private var session
    let source: InterviewNotesAPI.Source
    let id: String
    let close: () -> Void
    let done: () -> Void
    @State private var draft: NoteDraft?
    @State private var error: String?
    @State private var agreed = false
    @State private var busy = false

    private static let points = ["审核通过后收录至面经库，供应聘同岗位的求职者参考与练习", "其他用户的点赞反馈将同步显示在「我的投稿」中", "投稿以匿名形式展示，发布后不能撤下"]

    var body: some View {
        V3StandardDialog(title: "投稿这场面经", subtitle: "仅投稿面试官提出的问题，不包含你的回答与评分。", width: 460, showClose: true, close: { if !busy { close() } }) {
            HStack(spacing: 16) {
                Text("投稿内容").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                Spacer(minLength: 0)
                Text(verbatim: count).font(V3.sans(14)).foregroundStyle(V3.sub)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("你的投稿将帮助更多求职者").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.points, id: \.self) { point in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(V3.fnt2).frame(width: 4, height: 4).padding(.top, 12)
                            Text(verbatim: point).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 28).fixedSize(horizontal: false, vertical: true)
                        }.padding(.leading, 2)
                    }
                }
            }
            agreement
            if let error { Text(verbatim: error).font(V3.sans(13)).foregroundStyle(V3.red).fixedSize(horizontal: false, vertical: true).padding(.top, -8) }
        } note: {
            Text("预计 1 个工作日内完成审核")
        } actions: {
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).disabled(busy)
            Button(busy ? "提交中…" : "提交审核") { Task { await submit() } }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).disabled(!agreed || draft == nil || busy)
        }
        .task { await load() }
    }

    private var count: String {
        guard let draft else { return error == nil ? "读取中…" : "—" }
        return "\(draft.questionCount) 道问题" + (draft.followUpCount > 0 ? "，含 \(draft.followUpCount) 条追问" : "")
    }

    private var agreement: some View {
        HStack(alignment: .top, spacing: 10) {
            PoolCheckbox(label: "", checked: agreed) { agreed.toggle() }.frame(width: 16, alignment: .leading).padding(.top, 3).accessibilityLabel("同意公开展示")
            VStack(alignment: .leading, spacing: 0) {
                Text("确认内容真实且不涉密，同意公开展示并用于模拟面试出题。").font(V3.sans(14)).foregroundStyle(V3.txt).lineHeight(14, 22)
                    .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()).onTapGesture { if !busy { agreed.toggle() } }
                Button("隐私政策") {
                    if let url = session.api.origin.flatMap({ URL(string: "/privacy", relativeTo: $0) }) { NSWorkspace.shared.open(url) }
                }.buttonStyle(MockLinkStyle(size: 14, color: V3.link)).frame(height: 22)
            }
        }.disabled(busy)
    }

    private func load() async {
        do { draft = try await session.api.send(InterviewNotesAPI.draft(source, id: id)) }
        catch { if !Task.isCancelled { self.error = InterviewNotesAPI.errorMessage(error, fallback: "没能读取这场面试，请稍后再试。") } }
    }

    private func submit() async {
        busy = true; error = nil
        do { _ = try await session.api.send(InterviewNotesAPI.submit(source, id: id, agreed: agreed)); done() }
        catch { self.error = InterviewNotesAPI.errorMessage(error, fallback: "投稿没有成功，请稍后再试。"); busy = false }
    }
}
