import DrawOfferCore
import SwiftUI

/// 有一场没结束或还在出复盘时，先去那一场。
struct MockPending: Equatable {
    enum State { case active, evaluating, failed }
    let id: String
    let state: State

    init?(_ list: [JSONValue]) {
        if let active = list.first(where: { ["in_progress", "preparing"].contains($0.text("status")) }) { id = active.display("id"); state = .active; return }
        guard let recent = list.max(by: { $0.text("created_at") < $1.text("created_at") }) else { return nil }
        switch recent.text("status") {
        case "evaluating": state = .evaluating
        case "evaluation_failed": state = .failed
        default: return nil
        }
        id = recent.display("id")
    }
    var label: String { state == .active ? "继续上一场面试" : "查看上一场" }
    var hint: String { switch state { case .active: "这一场结束以后，才能开始新的面试"; case .evaluating: "正在生成复盘，约 2 分钟"; case .failed: "复盘没有生成，可以重新生成" } }
}

/// 模拟面试首页（Web `room/MockRoom.tsx`，Figma 09 页 01）：面试官问白板上当前那一条，求职者那边引上次的回答、面经或简历原文，
/// 点白板上的另一条就换成那条的问题。还没有任何面试时，面试官先请用户自我介绍，开始第一场。
struct MockRoomView: View {
    let board: MockBoard
    let hasResume: Bool
    /// 还没有任何一场面试
    let first: Bool
    /// 全部面试记录里有没有东西：还没复盘的真实面试、没有作答的场次也算
    let recorded: Bool
    /// 面试官刚读完简历：第一句换成“看完了，”，白板上的字不再淡入一次
    let justRead: Bool
    let pending: MockPending?
    let start: (MockStart.Plan, _ resumeID: String?) -> Void
    let resume: () -> Void
    let follow: (MockBoard.Link) -> Void
    let showNotes: () -> Void
    let showRecords: () -> Void

    @State private var pickedTab: MockBoard.Tab?
    @State private var pickedKey: String?
    @Environment(\.sketchScale) private var k

    private var tab: MockBoard.Tab { pickedTab ?? board.opening(first: first) }
    private var rows: [MockBoard.Row] { board.rows(tab) }
    private var row: MockBoard.Row? { rows.first { $0.key == pickedKey } ?? (first ? nil : rows.first) }

    var body: some View {
        SketchCanvas {
            SketchZoom(at: RoomFigures.askTip) {
                if let row {
                    SketchLayer(RoomArt.askQuestion)
                    asked(row).id(row.key).sketchFadeIn()
                } else {
                    SketchLayer(RoomArt.askGreeting)
                    greeting.sketchFadeIn(!justRead)
                }
            }
            if let row {
                SketchZoom(at: RoomFigures.sayTip) {
                    SketchLayer(row.said.title == nil ? RoomArt.sayLine : RoomArt.sayQuote)
                    MockSaidView(said: row.said, follow: follow).id(row.key).sketchFadeIn()
                }
                if tab == .missed { SketchLayer(RoomArt.tangle) }
            }
            MockWhiteboard(tab: tab, rows: rows, current: row?.key, fade: !justRead, pickTab: { pickedTab = $0; pickedKey = nil }, pick: { pickedTab = tab; pickedKey = $0 })
            if rows.isEmpty {
                Text(verbatim: MockBoard.empty(tab, first: first, hasResume: hasResume)).font(V3.sans(SketchType.size(14, k))).foregroundStyle(MockPalette.sub).lineSpacing(7 * k)
                    .fixedSize(horizontal: false, vertical: true).sketchTop(827, RoomFigures.Row.at(0) - 6, width: 282)
            }
            if tab == .missed, let together = board.together, pending == nil {
                Button("一起练这 \(together.count) 题") { start(together.plan, nil) }.buttonStyle(SketchButton(dark: false, minWidth: 116)).sketchTop(827, 647)
            }
            if tab == .notes { SketchGoLink("更多面经", action: showNotes).sketchTop(827, 655) }
            if !first || recorded { SketchGoLink("全部面试记录", action: showRecords).titleRowControl().sketchTop(1143, 34, .right) }
        }
    }

    private func main(_ action: MockBoard.Action, _ height: SketchButton.Height) -> some View {
        let label = pending?.label ?? action.label
        return Button(label) { if pending != nil { resume() } else { start(action.plan, row?.resumeID) } }
            .buttonStyle(SketchButton(height: height, minWidth: SketchText.width(label) * 14 + (height == .xl ? 52 : 56)))
    }
    private func hint(_ text: String) -> some View {
        Text(verbatim: text).font(V3.sans(SketchType.size(13, k))).foregroundStyle(MockPalette.fnt).lineLimit(1).fixedSize().padding(.leading, 4 * k)
    }

    private func asked(_ row: MockBoard.Row) -> some View {
        let fit = SketchText.asked(row.ask)
        return SketchCanvas {
            SketchWords(row.from, x: 92, y: 138, size: 13, tone: .faint, width: 494)
            ForEach(Array(fit.lines.enumerated()), id: \.offset) { i, line in
                SketchWords(line, x: 92, y: (fit.lines.count < 2 ? 212 : fit.first) + Double(i) * fit.line, size: fit.size, serif: true).accessibilityHidden(i > 0)
                    .accessibilityLabel(row.ask.replacingOccurrences(of: "\n", with: "")).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 12 * k) {
                main(row.start, .lg)
                if let single = row.single, pending == nil {
                    Button("只练这道题") { start(single, nil) }.buttonStyle(SketchButton(dark: false, height: .lg, minWidth: 116))
                }
                hint(pending?.hint ?? row.start.hint)
            }.sketchTop(92, 258)
        }
    }

    private var greeting: some View {
        let action = first ? MockBoard.first : MockBoard.full
        return SketchCanvas {
            SketchWords(justRead ? "看完了，" : "你好，", x: 92, y: 165, size: 36, serif: true)
            SketchWords("请先做一个自我介绍。", x: 92, y: 211, size: 36, serif: true)
            HStack(spacing: 12 * k) { main(action, .xl); hint(pending?.hint ?? action.hint) }.sketchTop(92, 246)
        }
    }
}

/// 求职者那边：引一段话，没说到的那几个字下面画波浪线；或者只说一句。
private struct MockSaidView: View {
    let said: MockBoard.Said
    let follow: (MockBoard.Link) -> Void

    var body: some View {
        SketchCanvas {
            if let title = said.title {
                let fit = SketchText.pair(said.text, box: 238, sizes: [14, 13])
                SketchWords(title, x: 688, y: 193, size: 12, tone: .faint)
                ForEach(Array(fit.lines.enumerated()), id: \.offset) { i, line in SketchWords(line, x: 688, y: 220 + Double(i) * 28, size: fit.size).help(said.text) }
                if let missing = said.missing { SketchLayer(under(fit, missing)) }
                if let foot = said.foot { SketchWords(foot, x: 688, y: 290, size: 13, tone: .soft) }
                SketchGoLink(said.linkLabel, size: 13) { follow(said.link) }.sketchTop(926, 275, .right)
            } else {
                SketchWords(said.text, x: 688, y: 253)
                SketchGoLink(said.linkLabel, size: 13) { follow(said.link) }.sketchTop(688, 269)
            }
        }
    }

    /// 它跨了两行或不在这句话里时，画在最后一行下面。
    private func under(_ fit: SketchText.Fit, _ missing: String) -> SketchArt {
        for (row, line) in fit.lines.enumerated() {
            guard let range = line.range(of: missing) else { continue }
            return SketchArt([Sketch.wave(688 + SketchText.width(String(line[..<range.lowerBound])) * fit.size, 231 + Double(row) * 28, SketchText.width(missing) * fit.size)])
        }
        let last = fit.lines.last ?? "", words = last.replacingOccurrences(of: "[。.…]+$", with: "", options: .regularExpression)
        return SketchArt([Sketch.wave(688, 231 + Double(max(0, fit.lines.count - 1)) * 28, max(20, SketchText.width(words) * fit.size))])
    }
}

/// 白板上写的内容（Web `room/Whiteboard.tsx`）：三个标签，下面一行一条，当前那条用荧光笔标出。
struct MockWhiteboard: View {
    let tab: MockBoard.Tab
    let rows: [MockBoard.Row]
    let current: String?
    var fade = true
    let pickTab: (MockBoard.Tab) -> Void
    let pick: (String) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(\.sketchScale) private var k

    /// 名称最宽多少，右边要留给说明
    nonisolated static let nameBox = 168.0
    nonisolated static let places: [(tab: MockBoard.Tab, x: Double, w: Double)] = {
        var x = 827.0
        return MockBoard.Tab.allCases.map { tab in let w = SketchText.width(tab.label) * 14; defer { x += w + 26 }; return (tab, x, w) }
    }()
    static let lines = Dictionary(uniqueKeysWithValues: places.map { ($0.tab, SketchArt([Sketch.inkLine($0.x, 413, $0.w, 31)])) })
    static func swept(_ index: Int, _ name: String) -> SketchArt {
        SketchArt(Sketch.highlighter(851, RoomFigures.Row.at(index) + 6.5, min(nameBox, SketchText.width(name) * 14) + 13, 21 + index))
    }

    var body: some View {
        SketchCanvas {
            ForEach(Self.places, id: \.tab) { place in
                MockWhiteboardTab(label: place.tab.label, on: place.tab == tab, x: place.x) { pickTab(place.tab) }
            }
            if let line = Self.lines[tab] { SketchSweep(art: line).id(tab) }
            if let at = rows.firstIndex(where: { $0.key == current }) { SketchSweep(art: Self.swept(at, rows[at].name)).id(rows[at].key) }
            SketchCanvas {
                ForEach(Array(rows.enumerated()), id: \.element.key) { i, row in
                    if case .status(let status) = row.mark { SketchLayer(Self.square(i, status)) }
                    MockWhiteboardRow(row: row, on: row.key == current, api: session.api) { pick(row.key) }.sketchTop(RoomFigures.Row.x, RoomFigures.Row.at(i) - 9.5)
                }
            }.id("rows-\(tab.rawValue)").sketchFadeIn(fade)
        }
    }

    static func square(_ index: Int, _ status: MockBoard.Status) -> SketchArt {
        let status: Sketch.Status = switch status { case .held: .held; case .partial: .partial; case .weak: .weak; case .none: .none }
        return SketchArt(RoomFigures.square(index, status))
    }
}

private struct MockWhiteboardTab: View {
    let label: String
    let on: Bool
    let x: Double
    let action: () -> Void
    @Environment(\.sketchScale) private var k
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: label).font(V3.sans(SketchType.size(14, k), weight: on ? .medium : .regular)).foregroundStyle(on || hover ? V3.txt : MockPalette.sub).lineLimit(1).fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
        .sketchPlace(.baseline(x, 405, .left, width: nil))
    }
}

private struct MockWhiteboardRow: View {
    let row: MockBoard.Row
    let on: Bool
    let api: any APIClient
    let action: () -> Void
    @Environment(\.sketchScale) private var k
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Group { if case .company(let name, let logo) = row.mark { CompanyLogo(name: name, url: logo ?? "", api: api, size: 20 * k, corner: 5 * k).offset(x: -2 * k) } else { Color.clear } }
                    .frame(width: 29 * k, height: 20 * k, alignment: .leading)
                Text(verbatim: row.name).font(V3.sans(SketchType.size(14, k))).foregroundStyle(V3.txt).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(row.name)
                Text(verbatim: row.note).font(V3.sans(SketchType.size(12, k))).foregroundStyle(hover ? MockPalette.sub : MockPalette.fnt).lineLimit(1)
                    .frame(maxWidth: 112 * k, alignment: .trailing).fixedSize(horizontal: SketchText.width(row.note) * 12 < 108, vertical: false).padding(.leading, 10 * k).help(row.note)
            }
            .frame(width: (RoomFigures.Row.right - RoomFigures.Row.x) * k, height: 32 * k).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}
