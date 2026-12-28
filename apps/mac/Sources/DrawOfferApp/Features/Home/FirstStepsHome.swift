import DrawOfferCore
import DrawOfferRender
import SwiftUI

/// 有简历、还没走完第一份报告时的首页（Web `home/FirstStepsHome.tsx`，Figma 02A1）：左边说下一步，左下角是简历里提到的技术，
/// 右边小人推着用户真实的简历（和编辑器同一页），朱砂笔圈出要问的经历、引到旁边的题签；
/// 练到一半、报告整理中、报告好了用同一个画面，题签换成这一场真实问的题、分数和最该补的一题。
struct FirstStepsHome: View {
    let graph: HomeGraph
    let mode: HomeStage.FirstSteps
    /// 第一场的 id；还没练过，或请用户再练一场时没有
    let mockID: String?
    let open: (String?) -> Void
    let jobs: () -> Void
    let changed: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.displayScale) private var displayScale
    @Environment(\.sketchScale) private var k
    @State private var detail: JSONValue?
    /// 读不到这一场时照样出题签，写还没有内容时的那几句
    @State private var asked = false
    @State private var paper: NSImage?
    /// 每段经历的名字在画布上的位置，圈不到的是 nil；简历还没画出来时整个是 nil
    @State private var found: [CGRect?]?

    private typealias Mode = HomeStage.FirstSteps
    /// 进场时间表：圈一处、画箭头、抽出题签，再圈第二处，最后小绘飞过来
    private static let rings = [(350.0, 850.0), (1500, 2000)], arrows = [(800.0, 1250.0), (1950, 2400)], slides = [(1150.0, 1550.0), (2300, 2700), (2950, 3350)]

    private var fresh: Bool { mode == .start || mode == .again }
    /// 这一场的题还没读回来时先不出题签，免得写上去又换
    private var ready: Bool { found != nil && (fresh || detail != nil || asked) }

    var body: some View {
        let copy = copy, scene = scene, marks = circles(scene.asks)
        SketchCanvas {
            HomeIntro(eyebrow: copy.greet, title: copy.title, word: copy.word, lines: copy.intro).id(mode)
            HStack(spacing: 12 * k) {
                Button(copy.button) { open(mockID) }.buttonStyle(SketchButton(height: .xl)).disabled(mode == .evaluating)
                Button("导入岗位", action: jobs).buttonStyle(SketchButton(dark: false, height: .xl))
            }.sketchTop(56, 248)
            if !graph.technologies.isEmpty { SketchWords(note, x: 56, y: 704.5, size: 13, tone: .soft) }
            ForEach(Array(graph.technologies.prefix(HomeFigures.Tile.most).enumerated()), id: \.offset) { HomeTile(index: $0, name: $1) }
            if ready {
                SketchTimeline(4200, key: mode) { time in
                    SketchCanvas {
                        resume(gaze: time > 350 && time < 2700 ? 1.2 : 0)
                        ForEach(marks) { mark in
                            let ring = Self.rings[mark.index], arrow = Self.arrows[mark.index]
                            SketchTrace(art: mark.circle, line: mark.ringLine, width: 9, to: Ease.out(Ease.span(time, ring.0, ring.1)))
                            SketchTrace(art: mark.arrow, line: mark.arrowLine, width: 24, to: Ease.out(Ease.span(time, arrow.0, arrow.1)))
                        }
                        ForEach(Array(scene.slips.enumerated()), id: \.offset) { i, item in
                            let slide = Self.slides[i], u = Ease.out(Ease.span(time, slide.0, slide.1)), box = HomeFigures.slips[i]
                            SketchGroup(move: CGAffineTransform.rotate(-3 * (1 - u), box.minX, box.midY).concatenating(.init(translationX: -26 * (1 - u), y: 8 * (1 - u))), opacity: Ease.span(time, slide.0, slide.0 + 220)) { slip(i, item) }
                        }
                        HomeXiaohui(perch: .paper, speech: HomeSpeech(copy.say, at: .paper), time: time, from: 2700, to: 3750)
                    }
                }
            } else { resume(gaze: 0) }
            HomeHit(box: HomeFigures.paper) { open(mockID) }.accessibilityLabel(copy.open).sketchTop(HomeFigures.paper.minX, HomeFigures.paper.minY)
        }
        .task(id: "\(mockID ?? "")|\(mode.rawValue)") { await loadDetail() }
        .task(id: mode == .evaluating ? mockID : nil) { await pollEvaluating() }
        .task(id: graph.resumeID) { await draw() }
        // 简历迟迟没画出来时，题签先按原来的顺序写
        .task { try? await Task.sleep(for: .milliseconds(1500)); if !Task.isCancelled, found == nil { found = [] } }
    }

    private func resume(gaze: Double) -> some View {
        HomePaperScene(gaze: CGSize(width: gaze, height: 0)) {
            if let paper {
                let width = HomePaperScene<EmptyView>.inside.width
                Image(nsImage: paper).resizable().interpolation(.high).frame(width: width * k, height: width * 1123 / 794 * k).accessibilityHidden(true)
            }
        }
    }

    // MARK: 文案

    private struct Copy { let greet, title, word: String; let intro: [String]; let button, open: String; let say: [String] }
    private var copy: Copy {
        switch mode {
        case .start: Copy(greet: "简历记下了", title: "练一场模拟面试", word: "模拟面试", intro: ["题目按你简历里写的经历来出，大约 15 分钟。", "练完会记下你答得好和卡住的地方，出第一份报告。"], button: "开始模拟面试", open: "打开第一场模拟面试", say: ["第一场只有 3 题，", "点这张纸就可以开始"])
        case .again: Copy(greet: "练过的面试都已保存", title: "再练一场模拟面试", word: "模拟面试", intro: ["题目按你简历里写的经历来出。", "问到具体技术以后，这里会画出你的掌握情况。"], button: "开始模拟面试", open: "开始模拟面试", say: ["点这张纸，", "就可以再练一场"])
        case .ongoing: Copy(greet: "第一场还没练完", title: "接着练完第一场", word: "第一场", intro: ["回答都保存着，从上次停下的那题接着答。", "答完就出第一份报告。"], button: "继续这一场", open: "打开第一场模拟面试", say: ["回答都保存着，", "点这张纸接着答"])
        case .evaluating: Copy(greet: "第一场练完了", title: "报告正在整理", word: "报告", intro: ["面试官在把笔记整理成你的第一份报告，大约 1 分钟。", "等的时候可以先去看看岗位。"], button: "正在整理", open: "打开第一场模拟面试", say: ["大约还要 1 分钟，", "报告好了会显示在这里"])
        case .failed: Copy(greet: "第一场练完了", title: "报告没整理出来", word: "报告", intro: ["评估时出了点问题，你的回答都还在。", "点开这一场重新整理，再等一分钟就好。"], button: "去重新整理", open: "打开第一场模拟面试", say: ["回答都保存着，", "点这张纸重新整理"])
        case .report: Copy(greet: "第一份报告好了", title: "看看你答得怎么样", word: "", intro: [score.map { "\(rows.count) 题答到位 \(reached) 题，\($0) 分。" } ?? "分数和每道题的结论都出来了。", "答得好和卡住的地方，都记进了你的长期记忆。"], button: "看第一份报告", open: "打开第一份报告", say: ["报告整理好了，", "点这张纸就可以看"])
        }
    }
    private var note: String {
        let count = graph.technologies.count
        return mode != .start ? "简历里提到的技术" : count > HomeFigures.Tile.most ? "简历里提到的技术，还没有练过" : "简历里提到的 \(count) 项技术，还没有练过"
    }
    private var rows: [JSONValue] { (detail?["report"]?["questions"]?.items ?? []).filter { $0["is_intro"]?.bool != true && $0["skipped"]?.bool != true } }
    private var reached: Int { rows.filter { $0.text("outcome") == "reached" }.count }
    private var score: Int? { detail?["report"]?["total_score"]?.numberValue.map { Int($0.rounded()) } }

    // MARK: 题签

    private struct Slip {
        enum Body { case question(String), line(String), score(String, String?), more(String) }
        let label: String
        let body: Body
        var faint = false
    }
    /// `asks`：每张题签问的是第几段经历（没有就是 nil），按题签顺序
    private struct Scene { let slips: [Slip]; let asks: [Int?] }
    private var scene: Scene {
        switch mode {
        case .start, .again: startScene
        case .report: reportScene
        case .ongoing, .evaluating, .failed: sessionScene
        }
    }

    /// 没练过时三张题签：前两题按简历里圈得到的两段经历写，第三题是追问。
    private var startScene: Scene {
        let topics = graph.topics, asks = HomeTopic.pick(count: topics.count, found: (found ?? []).map { box -> Double? in box.map { Double($0.midY) } })
        let names = asks.map { topics[$0].name }
        // 题签上写两行，约 26 个字：经历名太长时用短一些的问法
        func shorter(_ long: String, _ short: String) -> String { SketchText.width(long) <= 26 ? long : short }
        let first = names.first.map { shorter("讲讲你在「\($0)」里做的事，为什么这样设计？", "「\($0)」为什么这样设计？") } ?? "先做个自我介绍，再挑一段你最熟的经历讲讲。"
        let second = names.dropFirst().first.map { shorter("「\($0)」里最难的一处是怎么解决的？", "「\($0)」最难在哪？") } ?? "这段经历里最难的一处是怎么解决的？"
        return Scene(slips: [Slip(label: "第 1 题", body: .question(first)), Slip(label: "第 2 题", body: .question(second)), Slip(label: "第 3 题", body: .line("接着你的回答追问"), faint: true)], asks: asks)
    }

    /// 练到一半、报告整理中或没整理出来：题签换成这一场真实问的题，第三张写进度。
    private var sessionScene: Scene {
        let asked = Array((detail?["questions"]?.items ?? []).filter { $0.text("kind") == "main" && !$0.text("content").isEmpty }.prefix(2))
        let status = switch mode {
        case .ongoing: "答到第 \(max(1, (detail?["answered_main_questions"]?.integer ?? 0) + 1)) 题"
        case .failed: "可以重新整理"
        default: "报告整理中"
        }
        let slips = (0..<2).map { index -> Slip in
            let label = "第 \(index + 1) 题"
            guard index < asked.count else { return Slip(label: label, body: .line(index > 0 ? "接着你的回答往下问" : "题目正在读取"), faint: true) }
            let answered = !asked[index].text("answer_text").allSatisfy(\.isWhitespace)
            return Slip(label: answered ? "\(label) · 已答" : label, body: .question(asked[index].text("content")))
        }
        return Scene(slips: slips + [Slip(label: "第一场", body: .line(status), faint: true)], asks: asked.map { HomeTopic.mentioned($0.text("content"), in: graph.topics) })
    }

    /// 报告好了：第一张是分数，第二张是最该补的那题，第三张引到完整报告。
    private var reportScene: Scene {
        let short = ["one_short": "差一点", "missed": "没答上"], rows = rows
        let weak = rows.filter { short[$0.text("outcome")] != nil }
        let shown = weak.min { ($0["score"]?.numberValue ?? 0) < ($1["score"]?.numberValue ?? 0) } ?? rows.first
        let second = shown.map { row in
            Slip(label: [weak.isEmpty ? "答得最稳的一题" : "最该补的一题", short[row.text("outcome")] ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), body: .question(row.text("topic")))
        } ?? Slip(label: "每道题", body: .line("分数和每道题的结论都出来了。"), faint: true)
        return Scene(slips: [Slip(label: "第一场得分", body: .score(score.map(String.init) ?? "—", rows.isEmpty ? nil : "\(rows.count) 题答到位 \(reached) 题")), second,
                             Slip(label: weak.isEmpty ? "第一份报告" : "\(weak.count) 处建议补", body: .more("看完整报告"), faint: true)],
                     asks: [nil, shown.flatMap { HomeTopic.mentioned($0.text("topic"), in: graph.topics) }])
    }

    @ViewBuilder private func slip(_ index: Int, _ item: Slip) -> some View {
        let box = HomeFigures.slips[index], x = box.minX + 18, y = box.minY, small = SketchType.size(13, k)
        SketchLayer(HomeArt.slips[index])
        Text(verbatim: item.label).font(V3.sans(SketchType.size(12, k))).foregroundStyle(item.faint ? MockPalette.fnt : SketchTone.accent.color).lineLimit(1)
            .sketchPlace(.baseline(x, y + 28.3, .left, width: box.width - 32))
        switch item.body {
        case .question(let text):
            let point = SketchType.size(14, k)
            Text(verbatim: text).font(V3.sans(point, weight: .medium)).foregroundStyle(V3.txt).lineLimit(2).lineSpacing(point * 0.36).fixedSize(horizontal: false, vertical: true).help(text)
                .sketchTop(x, y + 38, width: box.width - 32)
        case .line(let text): SketchWords(text, x: x, y: y + 47.7, size: 13, tone: .soft)
        case .more(let text):
            HStack(spacing: 6 * k) { Text(verbatim: text).font(V3.sans(small)).foregroundStyle(MockPalette.sub); SketchGoArrow(scale: small / 13) }.fixedSize()
                .sketchPlace(.baseline(x, y + 47.7, .left, width: nil))
        case .score(let score, let text):
            HStack(alignment: .firstTextBaseline, spacing: 10 * k) {
                Text(verbatim: score).font(V3.serif(SketchType.size(36, k))).fontWeight(.medium).foregroundStyle(V3.txt)
                if let text { Text(verbatim: text).font(V3.sans(small)).foregroundStyle(MockPalette.sub) }
            }.lineLimit(1).fixedSize().sketchPlace(.baseline(x, y + 71, .left, width: nil))
        }
    }

    // MARK: 朱砂圈和箭头

    /// 圈住经历名，再从圈的右上角引一根线到题签左边
    private final class Mark: Identifiable {
        let index: Int, circle, arrow: SketchArt, ringLine, arrowLine: SketchPoints
        init(_ box: CGRect, _ index: Int) {
            let a = box.width / 2 + 11, b = max(7, box.height / 2) + 4, slip = HomeFigures.slips[index]
            let from = pt(box.midX + a * 0.85, box.midY - b * 0.8), to = pt(slip.minX - 9, min(slip.maxY - 24, max(slip.minY + 26, from.y - 34)))
            let dx = to.x - from.x, dy = to.y - from.y
            self.index = index
            ringLine = Sketch.ringPoints(box.midX, box.midY, a, b)
            arrowLine = [from, pt(from.x + dx * 0.25, from.y + dy * 0.35 - 18), pt(from.x + dx * 0.6, from.y + dy * 0.8 - 14), to]
            circle = SketchArt([Sketch.ring(ringLine, 5 + index * 3)]); arrow = SketchArt(Sketch.hook(arrowLine, 81 + index * 4))
        }
        var id: Int { index }
    }
    @State private var drawn = Drawn()
    private final class Drawn { var boxes: [CGRect?] = []; var marks: [Mark] = [] }

    /// 第一处在第二处下面箭头会交叉，两处挨得太近圈会叠住：只画第一处。位置没变就用画好的。
    private func circles(_ asks: [Int?]) -> [Mark] {
        var boxes = asks.prefix(2).map { index in index.flatMap { i in found.flatMap { i < $0.count ? $0[i] : nil } } }
        if boxes.count > 1, let first = boxes[0], let second = boxes[1], second.midY - first.midY < HomeTopic.gap { boxes[1] = nil }
        if boxes != drawn.boxes { drawn.boxes = boxes; drawn.marks = boxes.enumerated().compactMap { index, box in box.map { Mark($0, index) } } }
        return drawn.marks
    }

    /// 画出简历第一页，量出每段经历的名字在哪里：按写法依次试，第一个圈得到的算数；折了行、伸到题签底下或露不出来的不圈。
    private func draw() async {
        guard let id = graph.resumeID, let source = try? await session.api.listResumes().first(where: { $0.id == id })?.renderRequest()?.firstPage(), !Task.isCancelled else { return }
        let api = session.api
        guard let page = try? await PaperThumbnailer.shared.image("home|" + id, source: source, width: 794, scale: displayScale, finding: graph.topics.map(\.aliases), prepare: { try await api.preparePaper(source) }), !Task.isCancelled else { return }
        paper = page.image
        let inside = HomePaperScene<EmptyView>.inside, right = HomeFigures.slips[0].minX - 44, bottom = HomeFigures.paper.maxY - 26
        found = page.found.map { names in
            names.lazy.compactMap { $0 }.map { CGRect(x: inside.minX + $0.minX * inside.width, y: inside.minY + $0.minY * inside.width, width: $0.width * inside.width, height: $0.height * inside.width) }
                .first { $0.height <= 24 && $0.maxX <= right && $0.midY <= bottom }
        }
    }

    // MARK: 读取

    private func get(_ id: String) async -> JSONValue? { try? await session.api.careerRequest(path: "/api/mock-interviews/\(id)", method: "GET", query: [:], body: nil)["mock_interview"] }

    private func loadDetail() async {
        guard let mockID else { detail = nil; return }
        let next = await get(mockID)
        guard !Task.isCancelled else { return }
        if let next { detail = next }
        asked = true
    }

    /// 报告整理中：4 秒起逐步放慢到 20 秒查一次，好了首页原地换成“报告好了”。
    private func pollEvaluating() async {
        guard mode == .evaluating, let mockID else { return }
        var attempt = 0
        while await Polling.wait(attempt, first: 4, cap: 20, topic: "mock_interview", ref: mockID) {
            attempt += 1
            if let value = await get(mockID), value.text("status") != "evaluating" { await session.api.purgeCache(); changed(); return }
        }
    }
}
