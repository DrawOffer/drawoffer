import AppKit
import DrawOfferCore
import SwiftUI

/// 日常首页右上的知识图谱：标题行、图、图例。点哪儿都进知识图谱，点到的节点在那边打开。
struct DigestGraphSection: View {
    @Environment(SessionStore.self) private var session
    let digest: HomeDigest
    let height: Double
    let open: (String?) -> Void

    private var user: User? { if case .signedIn(let user) = session.phase { return user }; return nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                DigestHeading(icon: .graph, title: "知识图谱", serif: true)
                if let hint = HomeDigestText.graphHint(digest) { Text(hint).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).padding(.top, 5) }
                Spacer(minLength: 0)
                Button { open(nil) } label: {
                    HoverRegion { hovering in
                        HStack(spacing: 4) {
                            Text("进入知识图谱")
                            Path { path in
                                path.move(to: CGPoint(x: 3, y: 8)); path.addLine(to: CGPoint(x: 13, y: 8))
                                path.move(to: CGPoint(x: 9, y: 4)); path.addLine(to: CGPoint(x: 13, y: 8)); path.addLine(to: CGPoint(x: 9, y: 12))
                            }
                            .applying(CGAffineTransform(scaleX: 14 / 16, y: 14 / 16))
                            .stroke(style: StrokeStyle(lineWidth: 1.5 * 14 / 16, lineCap: .round, lineJoin: .round)).frame(width: 14, height: 14)
                            .offset(x: hovering ? 2 : 0).animation(.easeInOut(duration: 0.16), value: hovering)
                        }
                    }
                }.buttonStyle(DigestTextButton(size: 13, weight: .medium, color: V3.sub, hover: V3.txt)).fixedSize()
            }.frame(height: 28)
            if let graph = digest.graph, !graph.techs.isEmpty {
                let nickname = user?.nickname ?? ""
                DigestGraphView(graph: HomeDigestGraph(graph, name: nickname.isEmpty ? "我" : nickname), user: user, open: open)
                    .frame(height: height).padding(.top, 8)
                HStack(spacing: 14) {
                    ForEach([HomeMastery.held, .partial, .weak], id: \.self) { status in
                        HStack(spacing: 5) { MasteryMark(status: status, size: 14); Text(HomeDigestText.label(status)).font(V3.sans(12)).foregroundStyle(V3.fnt) }
                    }
                    Spacer(minLength: 0)
                    if graph.hiddenPoints > 0 { Button("另有 \(graph.hiddenPoints) 个知识点") { open(nil) }.buttonStyle(DigestTextButton(hover: V3.txt)) }
                }.frame(height: 18).padding(.top, 6)
            } else {
                DigestEmpty("完成一场模拟面试或添加在投岗位后，这里画出你的知识图谱。")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 状态图标（Web `stSvg`）：深色实心圆抠空符号，未练习为虚线圈。
struct MasteryMark: View {
    let status: HomeMastery
    let size: CGFloat
    var body: some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
            let sign: String
            switch status {
            case .held: sign = "M7.6 12.2L10.6 15.2L16.4 9.2"
            case .partial: sign = "M7.8 12H16.2"
            case .weak: sign = "M8.8 8.8L15.2 15.2M15.2 8.8L8.8 15.2"
            case .none, .unknown:
                context.stroke(Path(ellipseIn: CGRect(x: 3, y: 3, width: 18, height: 18)), with: .color(status.tint), style: StrokeStyle(lineWidth: 2, dash: [3.2, 2.6]))
                return
            }
            context.fill(Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20)), with: .color(status.tint))
            context.blendMode = .destinationOut
            context.stroke(SVGPath.parse(sign), with: .color(.black), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// 图谱的动画状态：每帧变，只有画布读它。
@MainActor @Observable private final class DigestGraphStage {
    private(set) var motion = HomeGraphMotion()
    @ObservationIgnored private var last = 0.0

    func commit(_ items: [HomeGraphPlacement.Item], at places: [String: HomeGraphPlacement.Point], still: Bool) {
        last = Date.now.timeIntervalSinceReferenceDate
        motion.commit(items, at: places, now: last, still: still)
    }
    func tick(_ date: Date) {
        let now = date.timeIntervalSinceReferenceDate
        motion.step(to: now, by: now - last)
        last = now
    }
    func drag(_ id: String, _ by: CGSize) {
        if motion.settled { last = Date.now.timeIntervalSinceReferenceDate }
        motion.drag(id, x: by.width, y: by.height)
    }
    func release() { motion.release() }
}

/// 图谱画布：量字宽和排位置都在后台算，算完交给 `DigestGraphStage` 弹到位。
private struct DigestGraphView: View {
    let graph: HomeDigestGraph
    let user: User?
    let open: (String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = DigestGraphStage()

    private struct Key: Equatable { let graph: HomeDigestGraph; let size: CGSize }

    var body: some View {
        GeometryReader { geometry in
            let size = CGSize(width: geometry.size.width.rounded(), height: geometry.size.height.rounded())
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).onTapGesture { open(nil) }
                DigestGraphCanvas(graph: graph, user: user, stage: stage, open: open)
            }
            .task(id: Key(graph: graph, size: size)) {
                guard size.width > 0, size.height > 0 else { return }
                let graph = graph
                let result = await Task.detached(priority: .userInitiated) {
                    let items = graph.nodes.map(DigestNodeSize.item)
                    return (items, HomeGraphPlacement.place(items, width: size.width, height: size.height))
                }.value
                guard !Task.isCancelled else { return }
                stage.commit(result.0, at: result.1, still: reduceMotion)
            }
        }
        // 切走窗口时松手事件会漏掉：当作已经松手，节点弹回原位
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stage.release() }
        .accessibilityElement(children: .contain).accessibilityLabel("知识图谱")
    }
}

private struct DigestGraphCanvas: View {
    let graph: HomeDigestGraph
    let user: User?
    let stage: DigestGraphStage
    let open: (String?) -> Void

    var body: some View {
        let bodies = stage.motion.bodies
        let nodes = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                let index = Dictionary(bodies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for body in bodies {
                    guard let node = nodes[body.id], let up = node.parent.flatMap({ index[$0] }) else { continue }
                    let shown = min(body.shown, up.shown)
                    guard shown >= 0.02 else { continue }
                    let (a, b) = HomeGraphMotion.edge(from: up, to: body)
                    var path = Path(); path.move(to: CGPoint(x: a.x, y: a.y)); path.addLine(to: CGPoint(x: b.x, y: b.y))
                    let trunk = node.parent == HomeDigestGraph.home
                    context.stroke(path, with: .color(Color(hex: trunk ? 0xCFCCC2 : 0xD9D6CD).opacity(shown)), style: StrokeStyle(lineWidth: trunk ? 1.3 : 1, dash: node.dashed ? [3, 4] : []))
                }
            }.allowsHitTesting(false)
            ForEach(bodies, id: \.id) { body in
                if let node = nodes[body.id] {
                    DigestNodeView(node: node, user: user, open: { open(node.kind == .me ? nil : node.id) }, drag: { stage.drag(node.id, $0) }, release: { stage.release() })
                        .frame(width: body.half.x * 2, height: body.half.y * 2)
                        .scaleEffect(body.scale).opacity(body.shown)
                        // 左上角对齐整点，停稳后小字不发虚
                        .offset(x: (body.view.x - body.half.x).rounded(), y: (body.view.y - body.half.y).rounded())
                        .allowsHitTesting(body.shown > 0.5)
                        .zIndex(node.kind == .me ? 1 : 0)
                }
            }
        }
        .background {
            // 停稳后不再每帧刷新
            TimelineView(.animation(paused: stage.motion.settled)) { context in
                Color.clear.onChange(of: context.date) { _, date in stage.tick(date) }
            }
        }
    }
}

/// 图上的一个节点：技术图标或状态图标、名字、标签、右上角的 +N。
private struct DigestNodeView: View {
    let node: HomeDigestGraph.Node
    let user: User?
    let open: () -> Void
    let drag: (CGSize) -> Void
    let release: () -> Void
    @GestureState private var dragging = false

    var body: some View {
        HoverRegion { hovering in
            HStack(spacing: 6) {
                icon
                HStack(spacing: 4) {
                    Text(node.name).font(DigestNodeSize.font(node)).foregroundStyle(V3.txt)
                    if let label = node.label { Text(label).font(V3.sans(13, weight: .medium)).foregroundStyle(tone).padding(.leading, 8) }
                    if node.more > 0 {
                        Text("+\(node.more)").font(V3.sans(11)).foregroundStyle(V3.fnt).frame(height: 14).padding(.leading, 1)
                            .offset(y: -(DigestNodeSize.line(node) - 14) / 2)
                    }
                }
            }
            .fixedSize().frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(hovering ? 1.06 : 1)
            // 点击判定比文字框宽一圈
            .contentShape(Rectangle().inset(by: -8))
        }
        .onTapGesture(perform: open)
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global).updating($dragging) { _, on, _ in on = true }.onChanged { drag($0.translation) })
        .onChange(of: dragging) { _, on in if !on { release() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([node.name, node.label].compactMap { $0 }.joined(separator: " · "))
        .accessibilityAddTraits(.isButton).accessibilityAction { open() }
    }

    @ViewBuilder private var icon: some View {
        switch node.kind {
        case .me:
            if let user, user.avatarURL?.isEmpty == false { UserAvatar(user: user, size: 40) } else {
                Text(node.name.prefix(1)).font(V3.sans(17, weight: .medium)).foregroundStyle(V3.txt).frame(width: 40, height: 40)
                    .background(.white, in: Circle()).overlay(Circle().strokeBorder(V3.line))
            }
        case .tech:
            // 没有官方图标的技术不放图标，只留文字
            if let name = HomeDigestGraph.icon(node.id), let image = BundledImage.named(name, in: "Tech") {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: 24, height: 24)
            }
        case .know: MasteryMark(status: node.status, size: 16)
        }
    }

    private var tone: Color {
        switch node.tone {
        case .red: V3.red
        case .green: V3.green
        case .plain: V3.fnt
        }
    }
}

/// 节点占多大：按实际字体量字宽，可以在后台算。内边距 6 / 5，图标和文字隔 6。
private enum DigestNodeSize {
    static func item(_ node: HomeDigestGraph.Node) -> HomeGraphPlacement.Item {
        let icon: Double = switch node.kind {
        case .me: 40
        case .tech: HomeDigestGraph.icon(node.id) == nil ? 0 : 24
        case .know: 16
        }
        var width = 12 + (icon > 0 ? icon + 6 : 0) + measure(node.name, nsFont(node))
        if let label = node.label { width += 12 + measure(label, .systemFont(ofSize: 13, weight: .medium)) }
        if node.more > 0 { width += 5 + measure("+\(node.more)", .systemFont(ofSize: 11)) }
        return .init(id: node.id, parent: node.parent, hop: node.hop, rank: node.kind == .tech ? 0 : 3,
                     width: width.rounded(.up), height: (10 + max(icon, line(node))).rounded())
    }

    static func font(_ node: HomeDigestGraph.Node) -> Font {
        switch node.kind {
        case .me: V3.serif(24)
        case .tech: V3.sans(16, weight: .medium)
        case .know: V3.sans(14, weight: node.strong ? .medium : .regular)
        }
    }

    /// 名字的行高（字号 × 1.15）
    static func line(_ node: HomeDigestGraph.Node) -> Double { (node.kind == .me ? 24 : node.kind == .tech ? 16 : 14) * 1.15 }

    private static func nsFont(_ node: HomeDigestGraph.Node) -> NSFont {
        switch node.kind {
        case .me:
            _ = LibraryTypography.registered
            return NSFont(name: "LinkResumeLibrarySerif-SemiBold", size: 24) ?? .systemFont(ofSize: 24, weight: .semibold)
        case .tech: return .systemFont(ofSize: 16, weight: .medium)
        case .know: return .systemFont(ofSize: 14, weight: node.strong ? .medium : .regular)
        }
    }

    private static func measure(_ text: String, _ font: NSFont) -> Double { NSAttributedString(string: text, attributes: [.font: font]).size().width }
}
