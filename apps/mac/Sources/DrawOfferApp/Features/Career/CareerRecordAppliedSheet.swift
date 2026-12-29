import DrawOfferCore
import SwiftUI

/// 记录投递（Web `progress/RecordAppliedDialog.tsx`，Figma 07 页 456:5093）：待投递只走这一步，和更新进度同一套版式。
/// 已经收到通知的可以直接选到测评 / 笔试或面试，
/// 投递和进入那一步是同一次保存。有简历时必须选一份，一份都没有时仍可先记下投递。
struct CareerRecordAppliedSheet: View {
    let application: JSONValue
    let api: any APIClient
    /// 看板拖到某一列时的目标阶段和名称，换算成「现在到哪一步」的预选。
    let initialStage: String
    let initialLabel: String
    let close: () -> Void
    let completed: (String?) -> Void

    @State private var appliedOn: Date?
    @State private var channel = ""
    @State private var resumeID = ""
    /// nil 为还没读到列表（读失败时保存前再读一次）。
    @State private var resumes: [JSONValue]?
    @State private var step: CareerRecordApplied.Step = .screening
    @State private var interviewLabel = "一面"
    @State private var note = ""
    @State private var busy = false
    @State private var error: String?
    @State private var stageID = UUID().uuidString.lowercased()
    @State private var saved: JSONValue?
    @State private var prepared = false

    private var appID: String { application.text("id") }
    private var resumeTitle: String? {
        resumes?.first { $0.text("id") == resumeID }?.text("title").nonEmptyValue
            ?? (!resumeID.isEmpty && resumeID == application.text("resume_id") ? application.text("resume_title_snapshot").nonEmptyValue : nil)
    }

    var body: some View {
        FlowDialog(art: .plane, note: $note, problem: error, busy: busy) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(lead: "记录", mark: "投递")
        } fields: { fields.disabled(busy) } foot: {
            FlowFootButtons(label: "记录投递", busy: busy, close: close) { Task { await save() } }
        }
        .onAppear(perform: prepare)
        .task {
            // 投递时用的简历会出现在这条记录的关联资料里
            if let list = try? await api.careerRequest(path: "/api/resumes", method: "GET", query: [:], body: nil)["resumes"]?.items { resumes = list }
        }
    }

    @ViewBuilder private var fields: some View {
        FlowDateField(label: "投递日期", value: $appliedOn)
        FlowSelectField(label: "投递渠道", value: channel.nonEmptyValue,
                        options: [(id: "", name: "不填写")] + ((CareerRecordApplied.channels.contains(channel) || channel.isEmpty ? [] : [channel]) + CareerRecordApplied.channels).map { (id: $0, name: $0) },
                        selected: channel) { channel = $0 }
        FlowSelectField(label: "投递简历", value: resumeTitle, options: (resumes ?? []).map { (id: $0.text("id"), name: $0.text("title")) }, selected: resumeID) { resumeID = $0; error = nil }
            .disabled(resumes == nil)
        FlowSelectField(label: "当前进度", value: stepName(step), options: CareerRecordApplied.steps.map { (id: $0.1, name: stepName($0.0)) },
                        selected: CareerRecordApplied.steps.first { $0.0 == step }?.1 ?? "") { id in step = CareerRecordApplied.steps.first { $0.1 == id }?.0 ?? .screening }
            .disabled(saved != nil)
    }

    /// 从看板拖到某一轮面试时，面试写成那一轮的名字。
    private func stepName(_ value: CareerRecordApplied.Step) -> String {
        if value == .interview, CareerRecordApplied.preset(stage: initialStage, label: initialLabel).step == .interview { return interviewLabel }
        return CareerRecordApplied.steps.first { $0.0 == value }?.1 ?? "筛选中"
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let preset = CareerRecordApplied.preset(stage: initialStage, label: initialLabel)
        step = preset.step; interviewLabel = preset.interviewLabel
        appliedOn = CareerApplication.date(application.text("created_at")) ?? Date()
        channel = application.text("applied_channel")
        resumeID = application.text("resume_id")
    }

    private func save() async {
        guard !busy else { return }
        error = nil; busy = true; defer { busy = false }
        do {
            if resumeID.isEmpty {
                let list: [JSONValue]
                if let resumes { list = resumes } else { list = try await api.careerRequest(path: "/api/resumes", method: "GET", query: [:], body: nil)["resumes"]?.items ?? [] }
                resumes = list
                if CareerRecordApplied.resumeMissing(selected: resumeID, resumeCount: list.count) { error = "请先填写投递简历"; return }
            }
            var stage = saved
            if stage == nil {
                var body = CareerRecordApplied.stageBody(step: step, interviewLabel: interviewLabel, roundNo: CareerAdvanceSheet.inferRound(interviewLabel),
                                                         appliedOn: appliedOn, channel: channel, resumeID: resumeID)
                body["client_request_id"] = .string(stageID)
                body["base_lock_version"] = .number(Double(application["lock_version"]?.integer ?? 0))
                let result = try await api.careerRequest(path: "/api/job-applications/\(appID)/stages", method: "POST", query: [:], body: .object(body))
                stage = result["application"] ?? .null
                saved = stage
            }
            if let line = note.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue {
                do {
                    let notes = [application.text("notes").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue, line].compactMap { $0 }.joined(separator: "\n")
                    _ = try await api.careerRequest(path: "/api/job-applications/\(appID)", method: "PUT", query: [:],
                                                    body: .object(["notes": .string(notes), "base_lock_version": .number(Double(stage?["lock_version"]?.integer ?? 0))]))
                } catch {
                    completed("投递已记录，但备注保存失败，可在详情页补充。"); return
                }
            }
            completed(nil)
        } catch {
            // 被拒的请求换一个请求号，改过再保存不会撞上旧的
            if case APIError.server(let status, _) = error, [400, 409, 422].contains(status), saved == nil { stageID = UUID().uuidString.lowercased() }
            self.error = CareerErrors.message(error)
        }
    }
}
