import DrawOfferCore
import SwiftUI

/// 日常首页（Web `home/DayHome.tsx`，Figma 02A1 · 01.01 起）：左上是当前情况和现在要做的一件事，右上是当前技术的知识图谱，
/// 下面每门技术一摞方块，当前技术在右侧，旁边是优先练习的清单；小绘停在小人旁边说一句最要紧的话。
/// 点某一摞，它换到右侧，图谱、清单和小绘的话都换成那一门。进来时小人走到位、图谱从中间展开、小绘飞过来，放一次就停；文字和按钮不动。
struct DayHome: View {
    let graph: HomeGraph
    let digest: HomeDigest
    let board: HomeBoard
    let practice: (MockPracticePlan) -> Void
    /// 查看面试准备；没有对应的投递时进面试日程
    let prepare: (String?) -> Void
    /// 知识图谱，带上先打开哪一门技术
    let openGraph: (String?) -> Void
    /// 点小绘：有话时带上那句话，没话时为 nil
    let talk: (HomeNudge?) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(XiaohuiFlight.self) private var flight
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var scene: HomeBoardScene?
    @State private var picked: String?
    /// 话还在写时另读一次得到的
    @State private var found: HomeNudge?
    @State private var asked = false
    @State private var flower: CGRect = .zero

    private struct Build: Equatable { let board: HomeBoard; let picked: String }
    /// 小人走到位、图谱展开、小绘飞到；换一摞时只有图谱和小绘的话重来一遍
    private static let enter = 2600.0, swap = 700.0, arrive = (from: 1000.0, to: 2150.0)

    private var nudge: HomeNudge? { graph.nudge ?? found }
    private var settled: Bool { graph.nudge != nil || !graph.nudgePending || asked }

    var body: some View {
        SketchCanvas {
            if let scene { page(scene) }
        }
        .modifier(HomeLeaving(leaving: flight.leaving, anchor: anchor))
        .task(id: Build(board: board, picked: picked ?? board.current)) {
            let board = board, picked = picked ?? board.current
            let next = await Task.detached(priority: .userInitiated) { HomeBoardScene(board, picked: picked) }.value
            if !Task.isCancelled { scene = next }
        }
        .task(id: graph.nudgePending && graph.nudge == nil) {
            guard graph.nudgePending, graph.nudge == nil, !asked else { return }
            let next = try? await session.api.send(HomeAPI.nudge())
            guard !Task.isCancelled else { return }
            found = next ?? nil; asked = true
        }
    }

    private var anchor: UnitPoint {
        let at = (scene?.perch ?? .low).flower
        return UnitPoint(x: at.x / HomeFigures.stage.width, y: at.y / HomeFigures.stage.height)
    }

    /// 刚进来说最要紧的那件事；点过别的一摞之后，说的是那一摞
    private func said(_ scene: HomeBoardScene) -> HomeNudge? { picked != nil && !(scene.main && nudge != nil) ? HomeNudge(stack: scene.current) : nudge }

    @ViewBuilder private func page(_ scene: HomeBoardScene) -> some View {
        let touched = picked != nil, length = touched ? Self.swap : Self.enter, key = touched ? scene.picked : "enter"
        let said = said(scene).flatMap { $0.sentence.isEmpty ? nil : $0 }
        let speech = said.map { HomeSpeech($0.sentence, at: scene.perch) } ?? (settled ? HomeSpeech(["和小绘对话"], quiet: true, at: scene.perch) : nil)
        SketchTimeline(length, key: key) { time in
            DayGraph(scene: scene, open: openGraph).mask { DayIris(open: touched ? Ease.span(time, 0, Self.swap) : Ease.span(time, 150, 1350)) }
        }
        DayMastery(basis: HomeBoardText.basis(digest.basis))
        DayNext(board: board, practice: practice, prepare: prepare)
        ForEach(scene.piles.map { ($0, "\($0.focus)-\($0.id)") }, id: \.1) { pile, _ in
            DayPile(pile: pile, few: scene.few, dropping: touched) { if pile.id != scene.picked { picked = pile.id } }
        }
        if !scene.few, !scene.current.practice.isEmpty { DayPractice(points: Array(scene.current.practice.prefix(MockStart.practiceMax)), marks: scene.practice, practice: practice) }
        SketchTimeline(length, key: key) { time in
            SketchCanvas {
                HomePerson(walker: scene.few ? HomeArt.painter : HomeArt.carrier, time: touched ? .infinity : time, distance: 52, lasts: 1150)
                SketchLayer(HomeArt.floor)
                HomeXiaohui(perch: scene.perch, speech: speech, time: touched ? Self.arrive.to - 60 + time : time, from: Self.arrive.from, to: Self.arrive.to,
                            flying: flight.active, moved: { flower = $0 }) {
                    guard !flight.active else { return }
                    flight.start(from: flower, still: still) { talk(said) }
                }
            }
        }
    }
}

/// 图谱从正中的技术往外展开；全开以后不再遮。
private struct DayIris: View {
    let open: Double
    @Environment(\.sketchScale) private var k
    var body: some View {
        if open >= 1 { Rectangle() } else {
            let r = Ease.mix(52, 480, Ease.inOut(open))
            Circle().frame(width: r * 2 * k, height: r * 2 * k).position(x: HomeBoardScene.hub.x * k, y: HomeBoardScene.hub.y * k)
        }
    }
}

/// 折好的几行字，每行一样高。
struct HomeLines: View {
    let lines: [String]
    var size = 14.0, line = 20.0
    var align = HorizontalAlignment.center
    var color = V3.txt
    var bold = false
    @Environment(\.sketchScale) private var k
    var body: some View {
        let point = SketchType.size(size, k)
        VStack(alignment: align, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { Text(verbatim: $1).lineLimit(1).fixedSize().frame(height: line * point / size) }
        }.font(V3.sans(point, weight: bold ? .medium : .regular)).foregroundStyle(color)
    }
    /// 在画布上占多高
    static func height(_ count: Int, size: Double, line: Double, _ k: CGFloat) -> Double { Double(count) * line * SketchType.size(size, k) / size / k }
}

// MARK: 右上的知识图谱

/// 当前技术在中间，外面一圈是先练它们的理由，再外面是具体知识点。
private struct DayGraph: View {
    let scene: HomeBoardScene
    let open: (String?) -> Void
    @Environment(\.sketchScale) private var k
    @Environment(SessionStore.self) private var session

    var body: some View {
        let stack = scene.current, hub = HomeBoardScene.hub
        SketchCanvas {
            SketchLayer(scene.graph)
            if let icon = scene.icon, let image = BundledImage.named(icon, in: "Tech") {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: 64 * k, height: 64 * k).accessibilityHidden(true).sketchTop(hub.x - 32, hub.y - 32)
                SketchWords(stack.name, x: hub.x, y: 252, size: 16, from: .middle, bold: true)
            } else {
                SketchWords(stack.name, x: hub.x, y: hub.y + 7, size: 20, from: .middle, serif: true, width: scene.hubWidth)
            }
            ForEach(scene.rings, id: \.ring.key) { ring in
                icon(ring)
                name(ring)
                ForEach(ring.leaves, id: \.at.y) { leaf in
                    let left = ring.ring.slot == .left, lines = leaf.label.lines
                    HomeLines(lines: lines, size: 12, line: 17, align: left ? .trailing : .leading, color: MockPalette.sub)
                        .sketchTop(leaf.at.x + (left ? -11 : 11), leaf.at.y - HomeLines.height(lines.count, size: 12, line: 17, k) / 2, left ? .right : .left)
                }
            }
            SketchGoLink("知识图谱") { open(stack.kind == .tech ? stack.key : nil) }.titleRowControl().sketchTop(1143, 33, .right)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("知识图谱")
    }

    /// 图标说明这个主题为什么先练：简历经历是一页纸，下一场可能考察的是公司标志，上一场没答好的是对话框。
    @ViewBuilder private func icon(_ ring: HomeBoardScene.Ring) -> some View {
        switch ring.ring.reason {
        case .job: DayCompany(name: ring.ring.job?.company ?? "", logo: ring.ring.job?.logo ?? "", api: session.api).sketchTop(ring.at.x - 19, ring.at.y - 19)
        case .resume: DayIcon(ink: DayIcon.doc, red: DayIcon.docRed).sketchTop(ring.at.x - 30, ring.at.y - 30)
        case .session: DayIcon(ink: DayIcon.talk, red: DayIcon.talkRed).sketchTop(ring.at.x - 30, ring.at.y - 30)
        case .unknown: EmptyView()
        }
    }

    /// 没有图标的，名称在蜡笔底色正中，说明写在底色下面。
    @ViewBuilder private func name(_ ring: HomeBoardScene.Ring) -> some View {
        if let wash = ring.wash {
            HomeLines(lines: wash.lines, size: wash.size, line: 19, bold: true).help(ring.ring.label)
                .sketchTop(ring.at.x, ring.at.y - HomeLines.height(wash.lines.count, size: wash.size, line: 19, k) / 2, .middle)
            HomeLines(lines: [ring.ring.note], size: 12, line: 18, color: MockPalette.fnt).sketchTop(ring.at.x, ring.at.y + wash.ry + 4, .middle)
        } else {
            VStack(spacing: 0) {
                HomeLines(lines: ring.label.lines, bold: true)
                HomeLines(lines: [ring.ring.note], size: 12, line: 18, color: MockPalette.fnt)
            }.sketchTop(ring.at.x, ring.at.y + (ring.ring.reason == .job ? 28 : 33), .middle)
        }
    }
}

/// 一页纸、对话框两种手绘图标（Web `scene/GraphIcon.tsx`，64 画布画成 60）。
private struct DayIcon: View {
    let ink: [String], red: String
    @Environment(\.sketchScale) private var k
    private static let blob = "M15 34C13 24 24 20 35 22C47 24 54 30 52 40C50 50 38 54 28 52C18 51 16 43 15 34Z"
    static let doc = ["M44.4 21.6C44.6 30.8 44.5 41 44.2 50.4C34.6 51.2 25.4 51.2 16.4 50.5C16 38 16 25.6 16.4 12.9C22.6 12.3 29 12.2 35.4 12.5C38.4 15.4 41.4 18.4 44.4 21.6Z", "M35.2 12.8C35 15.8 35 18.6 35.4 21.6C38.4 21.9 41.4 21.9 44.2 21.7", "M22.4 29.4C27.6 28.9 32.8 28.9 38 29.2M22.4 36C27.6 35.6 32.8 35.6 38 35.9M22.4 42.6C25.6 42.3 28.8 42.3 32 42.5"]
    static let docRed = "M22.2 21.6C24.6 21.3 27 21.3 29.4 21.5"
    static let talk = ["M15.6 14.4C25 13.2 40 13.3 48.4 14.2C51.6 14.6 53 16.4 53.2 19.4C53.6 25.4 53.5 31.6 53 37.2C52.7 40.2 51 41.8 48 42C41.4 42.5 34.8 42.6 28.4 42.5C25.6 45.8 22 48.9 17.8 51C18.9 48.1 19.4 45.2 19.3 42.2C17.9 42.1 16.6 42 15.4 41.8C12.3 41.4 10.9 39.8 10.6 36.8C10.1 31 10.2 25 10.7 19.2C11 16.3 12.6 14.8 15.6 14.4Z", "M19 23.2C27 22.6 36 22.8 44.6 23.1M19.2 30.4C24 30 29.4 30.1 34.4 30.4"]
    static let talkRed = "M19.4 36C21 34.2 22.6 34.3 24 35.8C25.4 37.2 27 37.1 28.5 35.6C30 34.2 31.6 34.3 33.2 35.8"
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 64, y: size.height / 64)
            let pen = StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
            context.fill(SVGPath.parse(Self.blob), with: .color(SketchTone.sand.color))
            for d in ink { context.stroke(SVGPath.parse(d), with: .color(SketchTone.ink.color), style: pen) }
            context.stroke(SVGPath.parse(red), with: .color(SketchTone.accent.color), style: pen)
        }.frame(width: 60 * k, height: 60 * k).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 公司标志；没有图标时写公司名的第一个字，同一家公司颜色一样。
private struct DayCompany: View {
    let name: String, logo: String
    let api: any APIClient
    @Environment(\.sketchScale) private var k
    var body: some View {
        if logo.isEmpty {
            let company = name.trimmingCharacters(in: .whitespaces), tone = company.compactMap(\.utf16.first).reduce(0) { $0 + Int($1) } % 4
            Text(verbatim: String(company.prefix(1))).font(V3.sans(14 * k, weight: .medium)).foregroundStyle(.white).frame(width: 38 * k, height: 38 * k)
                .background([V3.blue, Color(hex: 0x3D8B67), V3.purple, Color(hex: 0xD9822B)][tone], in: RoundedRectangle(cornerRadius: 10 * k)).accessibilityHidden(true)
        } else {
            CompanyLogo(name: name, url: logo, api: api, size: 38 * k, corner: 10 * k)
        }
    }
}

// MARK: 左上

private struct DayMastery: View {
    let basis: String
    @Environment(\.sketchScale) private var k
    var body: some View {
        SketchCanvas {
            SketchLayer(HomeArt.legend)
            HStack(alignment: .firstTextBaseline, spacing: 14 * k) {
                Text("知识点掌握情况").font(V3.sans(SketchType.size(16, k), weight: .medium)).foregroundStyle(V3.txt).accessibilityAddTraits(.isHeader)
                Text(verbatim: basis).font(V3.sans(SketchType.size(13, k))).foregroundStyle(MockPalette.fnt)
            }.lineLimit(1).fixedSize().sketchPlace(.baseline(56, 424, .left, width: nil))
            ForEach(Array([HomeMastery.held, .partial, .weak, .none].enumerated()), id: \.offset) { SketchWords($1.label, x: 79 + Double($0) * 84, y: 456, size: 13, tone: .soft) }
        }
    }
}

/// 当前情况两行，加现在要做的一件事（页面上唯一的黑色按钮）。
private struct DayNext: View {
    let board: HomeBoard
    let practice: (MockPracticePlan) -> Void
    let prepare: (String?) -> Void

    var body: some View {
        let title = HomeBoardText.title(board.headline), line = 88 + 0.4325 * title.size
        SketchCanvas {
            HomeTitleLine(head: title.first, word: "", size: title.size).sketchPlace(.baseline(56, line, .left, width: nil))
            HomeTitleLine(head: title.head, word: title.tail, size: title.size).sketchPlace(.baseline(56, line + 46, .left, width: nil))
            if let next = board.next {
                if next.kind == .interview, let date = next.date.flatMap(HomeBoardText.calendar) {
                    let middle = HomeFigures.calendarAt.midX
                    SketchLayer(HomeArt.calendar)
                    SketchWords("\(date.month) 月", x: middle, y: 224, size: 12, from: .middle, tone: .white)
                    SketchWords("\(date.day)", x: middle, y: 275, size: 36, from: .middle, serif: true)
                    SketchWords(date.week, x: middle, y: 297, size: 12, from: .middle, tone: .faint)
                    words("准备\(next.company ?? "")\(next.round ?? "")", next)
                    Button("查看面试准备") { prepare(next.applicationId) }.buttonStyle(SketchButton(height: .lg, minWidth: 132)).sketchTop(184, 266)
                } else if let point = next.point {
                    SketchLayer(HomeArt.crayon)
                    words(HomeBoardText.tidy("练习 \(point.label)"), next)
                    Button("开始练习") { practice(HomeBoardText.plan([point])) }.buttonStyle(SketchButton(height: .lg, minWidth: 104)).sketchTop(184, 266)
                }
            }
        }
    }

    @ViewBuilder private func words(_ title: String, _ next: HomeBoard.Next) -> some View {
        SketchWords(title, x: 184, y: 217, size: 16, bold: true, width: 260)
        SketchWords(HomeBoardText.note(next), x: 184, y: 244, size: 13, tone: .soft)
    }
}

// MARK: 下方的方块

/// 一摞方块；不在右侧的可以点，点了换到右侧，悬停时整摞微微抬起。换了位置的那一摞从上往下落进来，最下面一行先落。
private struct DayPile: View {
    let pile: HomeBoardScene.Pile
    let few: Bool
    let dropping: Bool
    let pick: () -> Void
    @Environment(\.sketchScale) private var k
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false
    @State private var landed = false

    var body: some View {
        let down = landed || !dropping || still
        SketchCanvas {
            SketchCanvas {
                ForEach(Array(pile.rows.enumerated()), id: \.offset) { row, art in
                    SketchCanvas { SketchLayer(art) }
                        .offset(y: down ? 0 : -16 * k).opacity(down ? 1 : 0)
                        .animation(still ? nil : .timingCurve(0.3, 1.3, 0.5, 1, duration: 0.3).delay(Double(row) * 0.04), value: landed)
                }
                if few { ForEach(pile.blocks, id: \.point.key, content: label) }
            }
            .offset(y: hover ? -3 * k : 0).animation(still ? nil : .easeOut(duration: 0.18), value: hover)
            hit
            SketchWords(pile.stack.name, x: pile.x + pile.width / 2, y: 799, from: .middle, bold: true, width: few ? 118 : 110)
        }.onAppear { landed = true }
    }

    @ViewBuilder private func label(_ block: HomeBoardScene.Block) -> some View {
        if let name = block.name {
            let fresh = HomeFigures.status(block.point.status) == .none
            HomeLines(lines: name.lines, size: 12, line: 18, color: fresh ? MockPalette.sub : V3.txt, bold: !fresh)
                .sketchTop(block.x + block.size / 2, block.y + (block.size - HomeLines.height(name.lines.count, size: 12, line: 18, k)) / 2, .middle)
        }
    }

    /// 整摞都能点，悬停在某一块上显示它的名称和掌握情况。
    private var hit: some View {
        let x = pile.x - 6, y = pile.top - 6, width = pile.width + 12, height = HomeFigures.base - pile.top + 48
        return ZStack(alignment: .topLeading) {
            Color.white.opacity(0.001).frame(width: width * k, height: height * k)
            ForEach(pile.blocks, id: \.point.key) { block in
                Color.white.opacity(0.001).frame(width: block.size * k, height: block.size * k)
                    .help(few ? block.point.status.label : "\(block.point.label) · \(block.point.status.label)")
                    .offset(x: (block.x - x) * k, y: (block.y - y) * k)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !pile.focus { pick() } }
        .onHover { inside in
            guard !pile.focus else { return }
            hover = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onDisappear { if hover { NSCursor.pop() } }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(pile.focus ? .isImage : .isButton)
        .accessibilityAction { if !pile.focus { pick() } }
        .sketchTop(x, y)
    }

    private var spoken: String {
        let counts = [HomeMastery.held, .partial, .weak, .none].compactMap { status -> String? in
            let count = pile.stack.points.filter { $0.status == status }.count
            return count > 0 ? "\(status.label) \(count)" : nil
        }
        return "\(pile.stack.name)：\(counts.joined(separator: "、"))"
    }
}

/// 右下：当前技术先练哪几处。
private struct DayPractice: View {
    let points: [HomeBoard.Node]
    let marks: SketchArt
    let practice: (MockPracticePlan) -> Void
    var body: some View {
        let top = HomeBoardScene.practiceTop(points.count)
        SketchCanvas {
            SketchLayer(marks)
            SketchWords("优先练习", x: 992, y: top, bold: true)
            ForEach(Array(points.enumerated()), id: \.offset) { SketchWords($1.label, x: 1014, y: top + 30 + Double($0) * 29, size: 13, tone: .soft, width: 160) }
            Button("练习这 \(points.count) 处") { practice(HomeBoardText.plan(points)) }.buttonStyle(SketchButton(dark: false, height: .lg, minWidth: 116))
                .sketchTop(992, top + 22 + Double(points.count) * 29)
        }
    }
}
