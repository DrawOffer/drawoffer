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
        ZStack(alignment: .topLeading) {
            Color.white
            papers.frame(width: 560, height: 600, alignment: .topLeading).offset(x: 560, y: 110)
            Group {
                // Web `.hfs-greet` 16 号、`.hfs-title` 衬线 48 / 行高 64、`.hfs-intro` 15 / 行高 26、按钮行 top 420、步骤行 top 516
                HStack(spacing: 10) {
                    BrandMark().frame(width: 28, height: 28)
                    Text(copy.greet).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                }.offset(x: 120, y: 214)
                Text(copy.title).font(V3.serif(48)).fontWeight(.semibold).foregroundStyle(V3.txt).slotC(120, 284, size: 48)
                ForEach(Array(copy.intro.enumerated()), id: \.offset) { index, line in
                    Text(line).font(V3.sans(15)).foregroundStyle(V3.sub).slotC(120, 353 + 26 * CGFloat(index), size: 15)
                }
                HStack(spacing: 24) {
                    Button { open(mockID) } label: { Text(copy.button) }
                        .buttonStyle(HomePillStyle(font: 14, leading: 24, trailing: 24)).disabled(mode == .evaluating)
                    Button(action: jobs) {
                        HStack(spacing: 4) { Text("导入岗位").foregroundStyle(jobsHover ? Color(hex: 0x2E53AA) : V3.txt); Text("›").foregroundStyle(V3.fnt) }
                            .font(V3.sans(15)).contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { jobsHover = $0 }
                }.frame(height: 44).offset(x: 120, y: 420)
                steps(now: copy.now).offset(x: 120, y: 516)
            }.opacity(arriving ? 0.35 : 1)
            if arriving { handoffArrow }
        }
        .frame(width: 1151, height: 828, alignment: .topLeading)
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

    /// H2 右上角那条蓝色虚线箭头：纸往后面飞。
    private var handoffArrow: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 902, y: 98))
                path.addQuadCurve(to: CGPoint(x: 1052, y: 91), control: CGPoint(x: 975, y: 58))
            }.stroke(V3.blue, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 3]))
            Path { path in
                path.move(to: CGPoint(x: 1042, y: 83)); path.addLine(to: CGPoint(x: 1053, y: 91)); path.addLine(to: CGPoint(x: 1042, y: 99))
            }.stroke(V3.blue, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }.transition(.opacity).allowsHitTesting(false)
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
        }.frame(height: 20).accessibilityElement(children: .combine).accessibilityLabel("走到哪一步")
    }

    /// 右边两张纸（设计稿坐标减去 (560,110)）：后面是真实简历 340×481，前面是第一场面试或第一份报告 360×480；跟 Web `.hfs-resume` / `.hfs-sheet`，以左上角为轴，简历往右倾 6°，面试纸往左倾 3°。
    private var papers: some View {
        ZStack(alignment: .topLeading) {
            if let id = graph.resumeID {
                HomeResumePaper(resumeID: id)
                    .frame(width: 340, height: 481)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xE7E5DE)))
                    .shadow(color: .black.opacity(0.09), radius: 24, y: 18)
                    .rotationEffect(.degrees(arriving ? 0 : 6), anchor: .topLeading)
                    .offset(x: arriving ? -180 : 30, y: arriving ? -50 : 40)
            }
            Button { open(mockID) } label: { mode == .report ? AnyView(reportSheet) : AnyView(interviewSheet) }
                .buttonStyle(SheetStyle())
                .rotationEffect(.degrees(-3), anchor: .topLeading)
                .offset(x: 170, y: 18)
                .opacity(arriving ? 0 : 1)
                .disabled(mode == .evaluating)
            Text(hint).font(V3.sans(13)).foregroundStyle(V3.fnt).fixedSize().frame(height: 20).offset(x: 290, y: 548)
                .opacity(arriving ? 0 : 1)
        }
    }

    /// 纸下一行（Web `.hfs-papers-hint`，left 290 / top 548）
    private var hint: String {
        switch mode {
        case .start: "点这张纸，开始第一场"
        case .ongoing: "点这张纸，接着答"
        case .evaluating: "报告好了会出现在这里"
        case .failed: "点这张纸，重新整理"
        case .report: "点这张纸，看报告"
        }
    }

    private struct SheetStyle: ButtonStyle {
        @State private var hovering = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(width: 360, height: 480)
                .background(Color(hex: 0xFCFBF8))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xE7E5DE)))
                .shadow(color: .black.opacity(hovering ? 0.12 : 0.09), radius: hovering ? 28 : 24, y: hovering ? 22 : 18)
                .offset(y: hovering ? -2 : 0)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.16), value: hovering)
        }
    }

    /// 面试纸（H3 / K2a）：坐标是纸内（0,0）起的设计稿位置；纸只露前两道题，下沿渐隐。
    private var interviewSheet: some View {
        let main = (detail?["questions"]?.items ?? []).filter { $0.text("kind") == "main" && !$0.text("content").isEmpty }
        let total = Int(detail?["question_count"]?.numberValue ?? 3)
        let firstText = main.first?.text("content") ?? graph.topics.first.map { "讲讲你在「\($0)」里做的事，为什么这样设计？" } ?? "先做个自我介绍，再挑一段你最熟的经历讲讲。"
        let secondText = main.dropFirst().first?.text("content") ?? graph.topics.dropFirst().first.map { "「\($0)」里最难的一处是怎么解决的？" } ?? "这段经历里最难的一处是怎么解决的？"
        let answer = main.first?.text("answer_text").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let answered = mode != .start && !answer.isEmpty
        let status: String = switch mode {
        case .start: "第一场 · \(total) 题 · 约 15 分钟"
        case .ongoing: "第一场 · 答到第 \(max(1, Int(detail?["answered_main_questions"]?.numberValue ?? 0) + 1)) 题"
        case .failed: "报告没整理出来 · 回答都还在"
        default: "报告整理中，约 1 分钟"
        }
        let faint = Color(hex: 0xA5A39B)
        return ZStack(alignment: .topLeading) {
            Text("第 1 题 · 来自你的简历").font(V3.sans(11)).foregroundStyle(V3.fnt).slotC(33, 43, size: 11)
            Text(firstText).font(V3.serif(21)).fontWeight(.semibold).lineHeight(21, 31, .serif).foregroundStyle(V3.txt)
                .frame(width: 296, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).offset(x: 32, y: 60.5)
            Wave(live: answered).frame(width: 296).offset(x: 32, y: 149)
            if answered {
                Text("你答").font(V3.sans(11)).foregroundStyle(V3.fnt).slotC(33, 214, size: 11)
                (Text(String(answer.prefix(26))).foregroundStyle(V3.txt) + Text(String(answer.dropFirst(26).prefix(34)) + (answer.count > 60 ? "……" : "")).foregroundStyle(faint))
                    .font(V3.sans(13)).lineHeight(13, 18).frame(width: 296, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).offset(x: 33, y: 229)
            } else {
                Text(mode == .start ? "轮到你时，直接开口说就行" : "还没答到这一题").font(V3.sans(11.5)).foregroundStyle(V3.fnt).slotC(33, 211, size: 11.5)
            }
            Rectangle().fill(Color(hex: 0xEFEEE9)).frame(width: 296, height: 1).offset(x: 32, y: answered ? 296 : 250)
            Text(mode == .start ? "第 2 题 · 来自你的简历" : "第 2 题").font(V3.sans(11)).foregroundStyle(faint).slotC(33, answered ? 330 : 282, size: 11)
            Text(secondText).font(V3.serif(15)).fontWeight(.semibold).foregroundStyle(V3.sub)
                .frame(width: 296, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).offset(x: 33, y: (answered ? 352 : 307) - 11)
            if mode == .start { Text("第 3 题 · 开始后，接着你的回答追问").font(V3.sans(11)).foregroundStyle(faint).slotC(33, 355, size: 11) }
            fade
            Text(status).font(V3.sans(11.5)).foregroundStyle(V3.fnt).slotC(33, 434, size: 11.5)
        }.frame(width: 360, height: 480, alignment: .topLeading)
    }

    /// 报告纸（K2b）：分数和前几题的结论是真实的，下沿渐隐，只写“还有几题 / 看完整报告 →”。
    private var reportSheet: some View {
        let report = detail?["report"]
        let rows = (report?["questions"]?.items ?? []).filter { $0["is_intro"]?.bool != true && $0["skipped"]?.bool != true }
        let reached = rows.filter { $0.text("outcome") == "reached" }.count
        let weak = rows.filter { ["one_short", "missed"].contains($0.text("outcome")) }.count
        let company = detail.map { d in d.text("company_name").isEmpty ? d.text("target_role") : [d.text("company_name"), d.text("job_title")].filter { !$0.isEmpty }.joined(separator: " · ") } ?? ""
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Text(report?["total_score"]?.numberValue.map { "\(Int($0.rounded()))" } ?? "—").font(V3.serif(50)).fontWeight(.semibold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text([company, "第一场"].filter { !$0.isEmpty }.joined(separator: " · ")).font(V3.sans(11)).foregroundStyle(V3.fnt)
                        Text("\(rows.count) 题答到位 \(reached) 题，\(weak) 处要补").font(V3.sans(13, weight: .medium))
                    }
                }
                Rectangle().fill(Color(hex: 0xEFEEE9)).frame(height: 1).padding(.top, 6)
                Text("每道题").font(V3.serif(15)).fontWeight(.semibold).padding(.top, 19)
                VStack(spacing: 0) {
                    ForEach(Array(rows.prefix(4).enumerated()), id: \.offset) { index, row in
                        if index > 0 { Rectangle().fill(Color(hex: 0xEFEEE9)).frame(height: 1) }
                        HStack(spacing: 12) {
                            Text("\(Int((row["score"]?.numberValue ?? 0).rounded()))").font(V3.serif(22)).fontWeight(.semibold).frame(width: 34, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.text("topic")).font(V3.sans(13, weight: .medium)).lineLimit(1)
                                Text(row["highlights"]?.items.first?.stringValue ?? row["weaknesses"]?.items.first?.stringValue ?? "").font(V3.sans(11)).foregroundStyle(V3.fnt).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            let outcome = ["reached": "答到位", "one_short": "差一点", "missed": "没答上"][row.text("outcome")] ?? ""
                            Text(outcome).font(V3.sans(11.5, weight: outcome == "答到位" ? .regular : .medium)).foregroundStyle(outcome == "答到位" ? V3.fnt : Color(hex: 0xC9651B))
                        }.padding(.vertical, 13)
                    }
                }.padding(.top, 10)
            }.foregroundStyle(V3.txt).frame(width: 296, alignment: .leading).offset(x: 34, y: 38)
            fade
            HStack {
                Text(rows.count > 4 ? "还有 \(rows.count - 4) 题 · \(weak) 处建议补" : "\(weak) 处建议补").font(V3.sans(11.5)).foregroundStyle(V3.fnt)
                Spacer()
                Text("看完整报告 →").font(V3.sans(12.5, weight: .medium)).foregroundStyle(V3.blue)
            }.frame(width: 296).offset(x: 33, y: 424)
        }.frame(width: 360, height: 480, alignment: .topLeading)
    }

    private var fade: some View {
        LinearGradient(stops: [.init(color: Color(hex: 0xFCFBF8).opacity(0), location: 0), .init(color: Color(hex: 0xFCFBF8), location: 0.6)], startPoint: .top, endPoint: .bottom)
            .frame(width: 360, height: 174).offset(y: 305.6).allowsHitTesting(false)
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

/// 面试纸上的声波：56 根竖条，答过后变蓝。
private struct Wave: View {
    let live: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(0..<56, id: \.self) { index in
                let envelope = sin(Double.pi * Double(index) / 55)
                let height = max(2, (26 * envelope * (0.45 + 0.55 * abs(sin(Double(index) * 0.9 + 1.3) * cos(Double(index) * 0.7)))).rounded())
                if index > 0 { Spacer(minLength: 0) }
                RoundedRectangle(cornerRadius: 1.1).fill(live ? V3.blue : Color(hex: 0xCCC9C2)).frame(width: 2.2, height: height)
            }
        }.frame(height: 28).accessibilityHidden(true)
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
