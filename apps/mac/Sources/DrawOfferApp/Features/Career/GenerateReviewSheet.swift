import DrawOfferCore
import SwiftUI

/// 生成复盘前的确认（Web `progress/ReviewBand.tsx` 的 `GenerateReviewDialog`）：用到哪些记录、简历和岗位。
struct GenerateReviewSheet: View {
    let application: JSONValue
    let session: JSONValue
    /// 面试记录全文
    let markdown: String
    let stageTitle: String
    let pastReviews: Int
    let busy: Bool
    let pickResume: () -> Void
    let close: () -> Void
    let confirm: () -> Void

    var body: some View {
        let questions = InterviewRecord.parse(markdown).count
        VStack(alignment: .leading, spacing: 0) {
            content(questions)
            footer(questions)
        }
        .frame(width: 440).foregroundStyle(V3.txt)
        .overlay(alignment: .topTrailing) { closeButton }
    }

    private func content(_ questions: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("生成复盘").font(V3.serif(20)).frame(height: 28).padding(.trailing, 28)
            Text("\(application.text("company_name_snapshot")) · \(stageTitle)").font(V3.sans(12.5)).foregroundStyle(V3.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            facts(questions).padding(.top, 16)
            note.padding(.top, 14)
        }
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 8)
    }

    private func facts(_ questions: Int) -> some View {
        let source = session.text("transcript_source") == "transcription" ? "录音转写" : "文字整理"
        let job = application.text("job_description_id").isEmpty ? nil : "\(application.text("company_name_snapshot"))岗位要求"
        let compare = [application.text("resume_title_snapshot").nonEmptyValue, job].compactMap { $0 }.joined(separator: "、")
        return VStack(alignment: .leading, spacing: 10) {
            fact("面试记录", "\(questions) 道题 · \(source)")
            fact("对照", compare.isEmpty ? "没有可对照的简历和岗位" : compare)
            fact("参考", pastReviews > 0 ? "以往 \(pastReviews) 场面试" : "这是第一场复盘")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(V3.field, in: RoundedRectangle(cornerRadius: 12))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label).foregroundStyle(V3.quiet).frame(width: 72, alignment: .leading)
            Text(value).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(V3.sans(12.5)).frame(minHeight: 18).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var note: some View {
        if application.text("resume_title_snapshot").isEmpty {
            HStack(spacing: 12) {
                Text("没有投递简历，「经历可信度」这一维不评。").font(V3.sans(12.5)).foregroundStyle(V3.warn)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button(action: pickResume) {
                    Text("选一份简历").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.sub).fixedSize().contentShape(Rectangle())
                }.buttonStyle(.plain).pointingHandCursor()
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(V3.orangeSoft, in: RoundedRectangle(cornerRadius: 10))
        } else {
            Text("大约 1 分钟。可以先关掉，好了会在卡片上提示。").font(V3.sans(12.5)).foregroundStyle(V3.sub)
                .lineHeight(12.5, 20).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func footer(_ questions: Int) -> some View {
        HStack(spacing: 10) {
            FeatureCostLabel(code: "interview_review").frame(maxWidth: .infinity, alignment: .leading)
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).disabled(busy)
            Button(busy ? "正在提交…" : "生成复盘", action: confirm).buttonStyle(V3ButtonStyle(kind: .dark, height: 36))
                .disabled(busy || questions == 0).keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 20)
        .overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
    }

    /// 右上 ×，Esc 同效；提交中不能关。
    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(busy).opacity(busy ? 0 : 1)
        .accessibilityLabel("关闭").padding(.top, 26).padding(.trailing, 26)
    }
}
