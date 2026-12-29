import DrawOfferCore
import SwiftUI

/// 判题的价格（Web `written/JudgeDialog.tsx`）：设了固定价或免费才开放判题。
struct WrittenJudgePrice: Sendable {
    let free: Bool
    let points: Double
    var open: Bool

    static func load(_ api: any APIClient) async -> WrittenJudgePrice? {
        guard let price = try? await api.send(WrittenAPI.featurePrice("written_judge")) else { return nil }
        return WrittenJudgePrice(free: price.mode == "free", points: price.mode == "fixed" ? Double(price.unitPoints) ?? 0 : 0,
                                 open: price.mode == "fixed" || price.mode == "free")
    }
}

/// 判题前的确认（Web `written/JudgeDialog.tsx`）：首次判题、补题后再次判题、积分不足、上次没判完，共用一个弹窗。
/// 只判还没判过和改过的题，也只收这部分的积分；没有全部判完不扣。
struct WrittenJudgeSheet: View {
    let application: JSONValue
    let detail: JSONValue
    let price: WrittenJudgePrice
    let api: any APIClient
    let close: () -> Void
    let started: () -> Void

    /// 弹窗打开以后题目不再变：按打开时的情况写
    private struct Counts {
        var failed = false, again = false
        var fresh = 0, changed = 0, answered = 0, blank = 0, total = 0
        init(_ detail: JSONValue) {
            let test = WrittenTest(session: nil, detail: detail), pending = test.unjudged
            failed = test.phase == .failed
            again = test.phase == .changed
            changed = pending.filter(\.outdated).count
            fresh = pending.count - changed
            answered = pending.filter { $0.answer != nil }.count
            blank = pending.count - answered
            total = test.questions.count
        }
    }

    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @State private var counts: Counts
    @State private var requestID = UUID().uuidString.lowercased()
    @State private var busy = false
    @State private var error: String?
    @State private var short = false
    @State private var available: String?

    init(application: JSONValue, detail: JSONValue, price: WrittenJudgePrice, api: any APIClient, close: @escaping () -> Void, started: @escaping () -> Void) {
        self.application = application; self.detail = detail; self.price = price; self.api = api; self.close = close; self.started = started
        _counts = State(initialValue: Counts(detail))
    }

    private var cost: Double { price.free ? 0 : price.points * Double(counts.fresh + counts.changed) }
    private var lacking: Bool {
        if short { return true }
        guard !counts.failed, cost > 0, let available, let left = Double(available) else { return false }
        return left < cost
    }

    private var lead: String { lacking ? "积分" : counts.failed ? "判题" : counts.again ? "再次" : "发起" }
    private var mark: String { lacking ? "不足" : counts.failed ? "未完成" : "判题" }
    private var act: String { counts.failed ? "重新判题" : counts.again ? "再次判题" : "发起判题" }

    private var facts: [(String, String)] {
        let number = { (value: Double) in BillingSummary.credits(String(value)) }
        let left = available.map(BillingSummary.credits) ?? ""
        func count(_ value: Int, _ unit: String = "题") -> String { value > 0 ? "\(value) \(unit)" : "" }
        let list: [(String, String)]
        if lacking { list = [("本次需要", number(cost)), ("可用积分", left)] }
        else if counts.failed { list = [("已保存", "\(counts.total) 题"), ("已扣积分", "0")] }
        else {
            let what = counts.again ? [("新增", count(counts.fresh)), ("改过作答", count(counts.changed))]
                : [("判对错", count(counts.answered)), ("只给解析", count(counts.blank, "题未作答"))]
            list = what + [("消耗积分", number(cost)), ("可用积分", left)]
        }
        return list.filter { !$0.1.isEmpty }
    }

    var body: some View {
        FlowDialog(art: lacking ? .coin : counts.failed ? .retry : .judge, problem: error, busy: busy) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(lead: lead, mark: mark)
        } fields: {
            ForEach(facts, id: \.0) { FlowFact(label: $0.0, value: $0.1) }
        } foot: {
            footer
        }
        .task { await loadCredits() }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 23) {
            if !lacking && !counts.failed {
                Text(counts.again ? "其余题目保持原来的判定" : "判题失败不扣积分").font(V3.sans(13)).foregroundStyle(V3.sub).frame(height: 22)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(counts.failed && !lacking ? "稍后再试" : "取消", action: close)
                    .buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).disabled(busy).keyboardShortcut(.cancelAction)
                if lacking {
                    Button("去充值") { close(); router?.jump(.packs) }
                        .buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 108)).keyboardShortcut(.defaultAction)
                } else {
                    Button(busy ? "正在提交…" : act) { Task { await start() } }
                        .buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 108)).disabled(busy).keyboardShortcut(.defaultAction)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadCredits() async {
        if let summary = try? await api.send(BillingAPI.summary()) { available = summary.available }
    }

    private func start() async {
        guard !busy else { return }
        busy = true; error = nil
        do {
            try await api.send(WrittenAPI.judge(detail["session"]?.display("id") ?? "", requestID: requestID))
            started(); close()
        } catch {
            let code: String = if case APIError.server(_, let code) = error { code } else { "" }
            if code == "INTERVIEW_WRITTEN_JUDGE_NOTHING" { started(); close(); return }
            if code == "CREDIT_INSUFFICIENT" { await loadCredits(); short = true }
            else { self.error = WrittenErrors.message(error) }
            busy = false
        }
    }
}
