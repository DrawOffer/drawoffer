import DrawOfferCore
import DrawOfferRender
import SwiftUI

// MARK: 03 / 06 第一份报告之前（Figma 02A·03 H3 / H2、02A·06 K2a / K2b）

/// 新手首页进编辑器写完简历、回到首页时，首页那张简历纸从编辑器那一页的位置落到后面（Web `navigateWithPaper`，Figma H2）。
@MainActor enum HomePaperHandoff {
    static var armed = false
    static func consume() -> Bool { defer { armed = false }; return armed }
}

struct FirstStepsHome: View {
    @Environment(SessionStore.self) private var session
    let graph: HomeGraph
    let mode: HomeStage.FirstSteps
    let mockID: String?
    let open: (String?) -> Void
    let jobs: () -> Void
    let changed: () -> Void
    @State private var detail: JSONValue?
    /// H2：纸刚从编辑器落回首页，左边先淡着、纸在中间，随后落位
    @State private var arriving = false
    @State private var jobsHover = false

    private var copy: (greet: String, title: String, intro: [String], button: String, now: Int) {
        let report = detail?["report"]
        let rows = (report?["questions"]?.items ?? []).filter { $0["is_intro"]?.bool != true && $0["skipped"]?.bool != true }
        let reached = rows.filter { $0.text("outcome") == "reached" }.count
        switch mode {
        case .start: return ("简历记下了", "练一场模拟面试", ["题目按你简历里写的经历来出，大约 15 分钟。", "练完会记下你答得好和卡住的地方，出第一份报告。"], "开始模拟面试", 1)
        case .ongoing: return ("第一场还没练完", "接着练完第一场", ["回答都保存着，从上次停下的那题接着答。", "答完就出第一份报告。"], "继续这一场", 1)
        case .evaluating: return ("第一场练完了", "报告在整理", ["面试官在把笔记整理成你的第一份报告，大约 1 分钟。", "好了这里会亮起来，等的时候可以先去看看岗位。"], "整理中 · 约 1 分钟", 2)
        case .failed: return ("第一场练完了", "报告没整理出来", ["评估时出了点问题，你的回答都还在。", "点开这一场重新整理，再等一分钟就好。"], "去重新整理", 2)
        case .report:
            let first = report.flatMap { $0["total_score"]?.numberValue }.map { "\(rows.count) 题答到位 \(reached) 题，\(Int($0.rounded())) 分。" } ?? "分数和每道题的结论都出来了。"
            return ("第一份报告好了", "看看你答得怎么样", [first, "答得好和卡住的地方，都记进了你的长期记忆。"], "看第一份报告", 2)
        }
    }

    var body: some View {
        let copy = copy
        HomeHero(greeting: copy.greet, title: copy.title, intro: copy.intro, dimmed: arriving) { layout in
            Button { open(mockID) } label: { Text(copy.button) }
                .buttonStyle(HomePillStyle(height: layout.buttonHeight, font: 14, leading: 22, trailing: 22)).disabled(mode == .evaluating)
            Button(action: jobs) {
                HStack(spacing: 4) { Text("导入岗位").foregroundStyle(jobsHover ? V3.link : V3.txt); Text("›").foregroundStyle(V3.fnt) }
                    .font(V3.sans(15)).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { jobsHover = $0 }
        } footer: {
            steps(now: copy.now)
        } papers: { layout in
            papers(layout)
            if arriving { handoffArrow(layout) }
        }
        .task(id: "\(mockID ?? "")|\(mode.rawValue)") { await loadDetail() }
        .task(id: mode == .evaluating ? mockID : nil) { await pollEvaluating() }
        .task { await playHandoff() }
    }

    private func playHandoff() async {
        guard mode == .start, HomePaperHandoff.consume() else { return }
        arriving = true
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.7)) { arriving = false }
    }

    /// H2 右上角那条蓝色虚线箭头：纸往后面飞。坐标从前面那张纸的左上角算起。
    private func handoffArrow(_ layout: HomeHeroLayout) -> some View {
        let k = layout.paperScale
        return ZStack {
            Path { path in
                path.move(to: CGPoint(x: 172 * k, y: 40))
                path.addQuadCurve(to: CGPoint(x: 322 * k, y: 33), control: CGPoint(x: 245 * k, y: 0))
            }.stroke(V3.blue, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 3]))
            Path { path in
                path.move(to: CGPoint(x: 322 * k - 10, y: 25)); path.addLine(to: CGPoint(x: 322 * k + 1, y: 33)); path.addLine(to: CGPoint(x: 322 * k - 10, y: 41))
            }.stroke(V3.blue, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }.offset(x: layout.front.x, y: layout.front.y - 70).transition(.opacity).allowsHitTesting(false)
    }

    /// 走到哪一步：简历 — 模拟面试 — 第一份报告，三段之间 24 宽的细线。
    private func steps(now: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(["简历", "模拟面试", "第一份报告"].enumerated()), id: \.offset) { index, label in
                if index > 0 { Rectangle().fill(Color(hex: 0xDCDAD2)).frame(width: 24, height: 1).padding(.horizontal, 10) }
                HStack(spacing: 6) {
                    if index < now { Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(V3.fnt).frame(width: 12, height: 12) }
                    else if index == now { Circle().fill(V3.blue).frame(width: 7, height: 7) }
                    else { Circle().strokeBorder(V3.fnt2, lineWidth: 1.2).frame(width: 7, height: 7) }
                    Text(label).font(V3.sans(13, weight: index == now ? .medium : .regular)).foregroundStyle(index == now ? V3.txt : V3.fnt)
                }
            }
        }.frame(height: 16).fixedSize().accessibilityElement(children: .combine).accessibilityLabel("走到哪一步")
    }

    /// 右边两张纸：后面是真实简历，往右倾 6°；前面是第一场面试或第一份报告，往左倾 3°；都以左上角为轴（Web `.hfs-resume` / `.hfs-sheet`）。
    @ViewBuilder private func papers(_ layout: HomeHeroLayout) -> some View {
        if let id = graph.resumeID {
            HomeBackPaper(layout: layout, arriving: arriving) { HomeResumePaper(resumeID: id) }
        }
        HomeFrontPaper(layout: layout, action: { open(mockID) }) { if mode == .report { reportSheet(layout) } else { interviewSheet(layout) } }
            .opacity(arriving ? 0 : 1)
            .disabled(mode == .evaluating)
        HomePaperHint(text: hint, layout: layout).opacity(arriving ? 0 : 1)
    }

    /// 纸下一行（Web `.hfs-papers-hint`）
    private var hint: String {
        switch mode {
        case .start: "点这张纸，开始第一场"
        case .ongoing: "点这张纸，接着答"
        case .evaluating: "报告好了会出现在这里"
        case .failed: "点这张纸，重新整理"
        case .report: "点这张纸，看报告"
        }
    }

    /// 面试纸（H3 / K2a）。
    private func interviewSheet(_ layout: HomeHeroLayout) -> some View {
        let main = (detail?["questions"]?.items ?? []).filter { $0.text("kind") == "main" && !$0.text("content").isEmpty }
        let total = Int(detail?["question_count"]?.numberValue ?? 3)
        let firstText = main.first?.text("content") ?? graph.topics.first.map { "讲讲你在「\($0)」里做的事，为什么这样设计？" } ?? "先做个自我介绍，再挑一段你最熟的经历讲讲。"
        let secondText = main.dropFirst().first?.text("content") ?? graph.topics.dropFirst().first.map { "「\($0)」里最难的一处是怎么解决的？" } ?? "这段经历里最难的一处是怎么解决的？"
        let answer = main.first?.text("answer_text").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let status: String = switch mode {
        case .start: "第一场 · \(total) 题 · 约 15 分钟"
        case .ongoing: "第一场 · 答到第 \(max(1, Int(detail?["answered_main_questions"]?.numberValue ?? 0) + 1)) 题"
        case .failed: "报告没整理出来 · 回答都还在"
        default: "报告整理中，约 1 分钟"
        }
        return HomeInterviewPaper(layout: layout, first: ("第 1 题 · 来自你的简历", firstText), answer: mode != .start && !answer.isEmpty ? answer : nil,
                                  cue: mode == .start ? "轮到你时，直接开口说就行" : "还没答到这一题",
                                  second: (mode == .start ? "第 2 题 · 来自你的简历" : "第 2 题", secondText),
                                  third: mode == .start ? "第 3 题 · 开始后，接着你的回答追问" : nil, status: status)
    }

    /// 报告纸（K2b）：分数和前几题的结论是真实的，放得下几题列几题，底下写“还有几题 / 看完整报告 →”。
    private func reportSheet(_ layout: HomeHeroLayout) -> some View {
        let report = detail?["report"]
        let rows = (report?["questions"]?.items ?? []).filter { $0["is_intro"]?.bool != true && $0["skipped"]?.bool != true }
        let reached = rows.filter { $0.text("outcome") == "reached" }.count
        let weak = rows.filter { ["one_short", "missed"].contains($0.text("outcome")) }.count
        let company = detail.map { d in d.text("company_name").isEmpty ? d.text("target_role") : [d.text("company_name"), d.text("job_title")].filter { !$0.isEmpty }.joined(separator: " · ") } ?? ""
        let shown = layout.large ? 4 : 3
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text(report?["total_score"]?.numberValue.map { "\(Int($0.rounded()))" } ?? "—").font(V3.serif(layout.large ? 50 : 42)).fontWeight(.semibold).fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    Text([company, "第一场"].filter { !$0.isEmpty }.joined(separator: " · ")).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
                    Text("\(rows.count) 题答到位 \(reached) 题，\(weak) 处要补").font(V3.sans(13, weight: .medium)).lineLimit(1)
                }
            }.frame(height: layout.large ? 64 : 54)
            Rectangle().fill(HomePaper.rule).frame(height: 1).padding(.top, 6)
            Text("每道题").font(V3.serif(15)).fontWeight(.semibold).padding(.top, layout.large ? 18 : 12)
            VStack(spacing: 0) {
                ForEach(Array(rows.prefix(shown).enumerated()), id: \.offset) { index, row in
                    if index > 0 { Rectangle().fill(HomePaper.rule).frame(height: 1) }
                    reportRow(row).frame(height: layout.large ? 58 : 52)
                }
            }.padding(.top, layout.large ? 6 : 2)
            Spacer(minLength: 0)
            HStack {
                Text(rows.count > shown ? "还有 \(rows.count - shown) 题" : "\(weak) 处建议补").font(V3.sans(12)).foregroundStyle(V3.fnt)
                Spacer()
                Text("看完整报告 →").font(V3.sans(12.5, weight: .medium)).foregroundStyle(V3.link)
            }.frame(height: 18)
        }
        .foregroundStyle(V3.txt)
        .padding(.horizontal, layout.large ? 32 : 26).padding(.top, layout.large ? 32 : 22).padding(.bottom, layout.large ? 30 : 24)
        .frame(width: layout.paper.width, height: layout.paper.height, alignment: .topLeading)
    }

    private func reportRow(_ row: JSONValue) -> some View {
        let outcome = ["reached": "答到位", "one_short": "差一点", "missed": "没答上"][row.text("outcome")] ?? ""
        return HStack(spacing: 12) {
            Text("\(Int((row["score"]?.numberValue ?? 0).rounded()))").font(V3.serif(22)).fontWeight(.semibold).frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.text("topic")).font(V3.sans(13, weight: .medium)).lineLimit(1)
                Text(row["highlights"]?.items.first?.stringValue ?? row["weaknesses"]?.items.first?.stringValue ?? "").font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(outcome).font(V3.sans(12, weight: outcome == "答到位" ? .regular : .medium)).foregroundStyle(outcome == "答到位" ? V3.fnt : Color(hex: 0xB86014)).fixedSize()
        }
    }

    private func loadDetail() async {
        guard let mockID else { detail = nil; return }
        detail = try? await session.api.careerRequest(path: "/api/mock-interviews/\(mockID)", method: "GET", query: [:], body: nil)["mock_interview"]
    }

    /// 报告整理中：4 秒起逐步放慢到 20 秒查一次，好了首页原地换成“报告好了”。
    private func pollEvaluating() async {
        guard mode == .evaluating, let mockID else { return }
        var attempt = 0
        while await Polling.wait(attempt, first: 4, cap: 20, topic: "mock_interview", ref: mockID) {
            attempt += 1
            if let value = try? await session.api.careerRequest(path: "/api/mock-interviews/\(mockID)", method: "GET", query: [:], body: nil)["mock_interview"],
               value.text("status") != "evaluating" { await session.api.purgeCache(); changed(); return }
        }
    }
}

/// 首页右边那页真实简历（与编辑器同一页的第一页）。
struct HomeResumePaper: View {
    @Environment(SessionStore.self) private var session
    let resumeID: String
    @State private var source: ResumeRenderRequest?

    var body: some View {
        Group {
            if let source { PaperThumbnail(key: "resume|" + resumeID, source: source, loading: false) { Color.clear } } else { Color.clear }
        }.background(.white).accessibilityHidden(true)
            .task(id: resumeID) {
                source = nil
                source = try? await session.api.listResumes().first { $0.id == resumeID }?.renderRequest()?.firstPage()
            }
    }
}
