import AVFoundation
import DrawOfferCore
import SwiftUI

/// 全场录音：我的每段回答按顺序接着放（Web `useSessionPlayer`）。
@MainActor @Observable
final class MockSessionPlayer {
    private(set) var index: Int?
    /// 这一段放到第几毫秒
    private(set) var at = 0.0
    private(set) var playing = false
    private(set) var rate: Float = 1
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var task: Task<Void, Never>?
    private static let rates: [Float] = [1, 1.25, 1.5, 0.75]

    func stop() { task?.cancel(); task = nil; player?.stop(); player = nil; playing = false }

    func play(from start: Int, segments: [MockReviewRecord.Segment], load: @escaping (String) async -> Data?, failed: @escaping () -> Void) {
        stop()
        task = Task { [weak self] in
            var played = false
            for index in segments.indices where index >= start {
                guard let data = await load(segments[index].turnID), !Task.isCancelled else { if Task.isCancelled { return }; continue }
                guard let self, let player = try? AVAudioPlayer(data: data) else { continue }
                player.enableRate = true; player.rate = self.rate
                player.currentDevice = AudioRoute.chosen(.output)?.id
                self.player = player; self.index = index; self.at = 0
                guard player.play() else { continue }
                played = true; self.playing = true
                // 暂停时 playing 是 false，停在这里等；放完时播放器自己停下
                while player.isPlaying || !self.playing {
                    if player.isPlaying { self.at = player.currentTime * 1000 }
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.player = nil; self.playing = false; self.task = nil
            if played { self.at = segments.last?.ms ?? 0 } else { self.index = nil; failed() }
        }
    }

    /// 正在放就暂停，暂停着就接着放；都没有时返回 false，由外面从头开始
    func toggle() -> Bool {
        guard let player else { return false }
        if playing { player.pause(); playing = false } else { playing = player.play() }
        return true
    }

    func cycle() {
        rate = Self.rates[((Self.rates.firstIndex(of: rate) ?? 0) + 1) % Self.rates.count]
        player?.rate = rate
    }
}

/// 完整问答记录（Figma 09 · 09；Web `review/MockRecord.tsx`）：原话按题排下来，左边窄栏写“问 / 追问 / 答”；
/// 复盘里引到的原话用荧光笔标出、编号，右边同一高度写批注，鼠标停在任一边两边一起加深。语音场次底部有一条全场播放条。
struct MockReviewRecordPage: View {
    let detail: JSONValue
    let items: [MockReviewItem]
    let initial: String?
    let back: () -> Void
    let open: (String) -> Void
    let load: (String) async -> Data?
    let failed: () -> Void

    @State private var blocks: [MockReviewRecord.Block] = []
    @State private var texts: [String: MockRecordText] = [:]
    @State private var player = MockSessionPlayer()
    @State private var menu = false
    @State private var at: String?
    @State private var hot: Int?

    private var deleted: Bool { detail["recordings_deleted"]?.bool == true }
    private var voice: Bool { detail.text("answer_mode") == "voice" }
    private var segments: [MockReviewRecord.Segment] { voice && !deleted ? MockReviewRecord.segments(blocks) : [] }

    var body: some View {
        let segments = segments
        GeometryReader { geometry in
            let gutter = V3Page<EmptyView>.gutter(card: geometry.size.width), split = V3Page<EmptyView>.split(card: geometry.size.width)
            let width = max(0, geometry.size.width - gutter * 2), narrow = width < 900
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            MockBackCrumb(label: "返回复盘", action: back)
                            Spacer(minLength: 0)
                            jump(proxy)
                        }.frame(height: 20)
                        head.padding(.top, 28).padding(.bottom, 16)
                        ForEach(blocks) { block in
                            if block.id != blocks.first?.id { Rectangle().fill(V3.line).frame(height: 1) }
                            section(block, segments, split, narrow).padding(.vertical, 32).id(block.id)
                        }
                    }
                    .frame(width: width, alignment: .leading).frame(maxWidth: .infinity).pageTop(38).padding(.bottom, segments.isEmpty ? 60 : 112)
                }
                .onChange(of: blocks.isEmpty) { _, empty in
                    guard !empty, let initial else { return }
                    // 等这一轮排好版再定位
                    DispatchQueue.main.async { proxy.scrollTo(initial, anchor: .top) }
                }
            }
            .overlay(alignment: .bottom) { if !segments.isEmpty { bar(segments, narrow).frame(width: width).padding(.bottom, 24) } }
        }
        .background(.white)
        .onChange(of: items, initial: true) { _, items in
            let next = MockReviewRecord.blocks(items)
            texts = Dictionary(next.flatMap(\.turns).compactMap { turn in turn.turn.answer.map { (turn.id, MockRecordText($0, notes: turn.notes)) } }, uniquingKeysWith: { a, _ in a })
            blocks = next
        }
        .onAppear { at = initial }
        .onDisappear { player.stop() }
    }

    // MARK: 页头

    private var head: some View {
        let notes = blocks.reduce(0) { $0 + $1.turns.reduce(0) { $0 + $1.notes.count } }, follows = items.reduce(0) { $0 + $1.follows }
        let annotated = items.contains(where: \.annotated)
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: MockReviewModel.recordMeta(detail)).frame(height: 18)
            Text("完整问答记录").font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 36, .serif).accessibilityAddTraits(.isHeader)
            HStack(spacing: 14) {
                Text(verbatim: ["\(items.count) 题", follows > 0 ? "追问 \(follows) 次" : nil, annotated ? "批注 \(notes) 条" : nil].compactMap { $0 }.joined(separator: " · "))
                if annotated { legend(.bad, "事实错误"); legend(.warn, "待改进"); legend(.good, "表现较好") }
            }.frame(height: 18).padding(.top, 10)
        }.font(V3.sans(12)).foregroundStyle(V3.fnt)
    }
    private func legend(_ tone: MockReviewTone, _ text: String) -> some View { HStack(spacing: 5) { MockDot(tone: tone); Text(verbatim: text) } }

    private func jump(_ proxy: ScrollViewProxy) -> some View {
        Button { menu.toggle() } label: {
            HStack(spacing: 5) {
                Text(verbatim: items.first { $0.id == at }.map { "跳到第 \($0.no) 题" } ?? "跳到某一题")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
            }
        }
        .buttonStyle(MockLinkStyle(size: 14, color: V3.link)).titleRowControl()
        .anchoredPanel(isPresented: $menu, placement: .below, trailing: true, width: 260, corner: 12) { room in
            HeightLimit(limit: min(room, 420)) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(items) { item in
                            MockJumpRow(text: "第 \(item.no) 题 · \(item.title)", on: item.id == at) {
                                menu = false; at = item.id
                                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(item.id, anchor: .top) }
                            }
                        }
                    }.padding(6)
                }
            }
        }
    }

    // MARK: 一题

    private func section(_ block: MockReviewRecord.Block, _ segments: [MockReviewRecord.Segment], _ split: (side: CGFloat, gap: CGFloat), _ narrow: Bool) -> some View {
        let item = block.item, unanswered = block.turns.allSatisfy { $0.turn.answer == nil }
        return VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                Text(verbatim: "第 \(item.no) 题").font(V3.number(14, weight: .medium)).foregroundStyle(V3.fnt).fixedSize()
                Text(verbatim: item.title).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).lineHeight(16, 24).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                if let score = item.score { Text(verbatim: "\(score) 分").font(V3.number(14, weight: .medium)).foregroundStyle(V3.txt).fixedSize() }
                HStack(spacing: 6) { MockDot(tone: item.outcome.tone); Text(verbatim: item.outcome == .unrecorded && unanswered ? "未作答" : item.outcome.name) }.font(V3.sans(12)).foregroundStyle(V3.sub).fixedSize()
                Button("本题复盘 ›") { open(item.id) }.buttonStyle(MockLinkStyle(size: 12, color: V3.link))
            }
            VStack(alignment: .leading, spacing: 34) { ForEach(block.turns) { turn($0, segments, split, narrow) } }
        }
    }

    private func turn(_ turn: MockReviewRecord.Turn, _ segments: [MockReviewRecord.Segment], _ split: (side: CGFloat, gap: CGFloat), _ narrow: Bool) -> some View {
        let tag: CGFloat = narrow ? 44 : 56, side = narrow ? 0 : split.side + split.gap
        return VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 0) {
                self.tag(turn.follow > 0 ? "追问 \(turn.follow)" : "问").frame(width: tag, alignment: .leading)
                Text(verbatim: turn.turn.ask).font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt).lineHeight(15, 24).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.trailing, side)
            HStack(alignment: .top, spacing: 0) {
                aside(turn, segments).frame(width: tag, alignment: .leading)
                if let text = texts[turn.id] {
                    MockAnswerLayout(text: text, ids: turn.notes.map(\.id), side: narrow ? nil : split.side, gap: split.gap) {
                        MockRecordTextView(text: text, hot: hot) { hot = $0 }
                        ForEach(turn.notes) { note($0) }
                    }
                } else {
                    Text(verbatim: turn.turn.skipped ? "本题跳过，没有作答记录。" : "没有作答记录。").font(V3.sans(14)).foregroundStyle(V3.fnt).frame(height: 24)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func tag(_ text: String) -> some View { Text(verbatim: text).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.fnt).lineLimit(1).fixedSize().frame(height: 24) }

    private func aside(_ turn: MockReviewRecord.Turn, _ segments: [MockReviewRecord.Segment]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            tag("答")
            Group {
                if let time = turn.turn.time { Text(verbatim: time) }
                if turn.turn.answer != nil { if !voice { Text("文字作答") } else if deleted { Text("录音已删除") } }
            }.font(V3.sans(11)).foregroundStyle(V3.quiet).lineLimit(1).fixedSize().frame(height: 16)
            if let index = segments.firstIndex(where: { $0.turnID == turn.id }) {
                Button { start(index) } label: {
                    HStack(spacing: 4) { Image(systemName: "play.fill").font(.system(size: 8)); Text(verbatim: MockReviewModel.duration(segments[index].ms)).monospacedDigit() }
                }.buttonStyle(MockLinkStyle(size: 12, color: V3.link)).frame(height: 18).accessibilityLabel("播放这段回答")
            }
        }
    }

    private func note(_ note: MockReviewRecord.Note) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 6) {
                Text(verbatim: note.mark).foregroundStyle(note.tone.color).frame(minWidth: 14)
                Text(verbatim: note.title).foregroundStyle(V3.txt).fixedSize(horizontal: false, vertical: true)
            }.font(V3.sans(14, weight: .medium)).lineHeight(14, 22)
            if let detail = note.detail { Text(verbatim: detail).font(V3.sans(12)).foregroundStyle(V3.sub).lineHeight(12, 18).fixedSize(horizontal: false, vertical: true).padding(.leading, 20) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 8).fill(note.tone.color.opacity(hot == note.id ? 0.07 : 0)).padding(.horizontal, -12).padding(.vertical, -8) }
        .contentShape(Rectangle()).onHover { hot = $0 ? note.id : hot == note.id ? nil : hot }
        .accessibilityElement(children: .combine)
    }

    // MARK: 播放条

    private func start(_ index: Int) { player.play(from: index, segments: segments, load: load, failed: failed) }

    private func bar(_ segments: [MockReviewRecord.Segment], _ narrow: Bool) -> some View {
        let index = min(player.index ?? 0, segments.count - 1), current = segments[index]
        let elapsed = player.index == nil ? 0 : segments[..<index].reduce(0) { $0 + $1.ms } + player.at
        let groups = MockReviewRecord.groups(segments), total = segments.reduce(0) { $0 + $1.ms }
        return HStack(spacing: 14) {
            Button { if !player.toggle() { start(index < segments.count - 1 ? index : 0) } } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 12)).foregroundStyle(.white).frame(width: 34, height: 34).background(V3.txt, in: Circle()).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel(player.playing ? "暂停" : "播放")
            if !narrow {
                Text(verbatim: "第 \(current.no) 题 · " + (current.follow > 0 ? "追问 \(current.follow) 的回答" : "我的回答")).font(V3.sans(12, weight: .medium)).foregroundStyle(V3.txt).fixedSize().frame(minWidth: 102, alignment: .leading)
            }
            GeometryReader { box in
                let room = max(0, box.size.width - CGFloat(groups.count - 1) * 3), sum = max(1, groups.reduce(0) { $0 + max($1.ms, 1) })
                HStack(spacing: 3) {
                    ForEach(groups, id: \.no) { group in
                        let width = room * max(group.ms, 1) / sum, done = max(0, min(1, (elapsed - group.from) / max(group.ms, 1)))
                        Button { start(group.first) } label: {
                            ZStack(alignment: .leading) { Capsule().fill(V3.line); Capsule().fill(V3.txt).frame(width: width * done) }.frame(width: width, height: 4).frame(height: 12).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("从第 \(group.no) 题开始播放")
                    }
                }.frame(maxHeight: .infinity)
            }
            Text(verbatim: "\(MockReviewModel.duration(elapsed)) / \(MockReviewModel.duration(total))").font(V3.number(14, weight: .medium)).foregroundStyle(V3.sub).fixedSize()
            Button { player.cycle() } label: { Text(verbatim: String(format: player.rate == 1.25 || player.rate == 0.75 ? "%.2f×" : "%.1f×", player.rate)).monospacedDigit() }
                .buttonStyle(MockLinkStyle(size: 12, color: V3.sub)).accessibilityLabel("播放速度")
        }
        .padding(.leading, 10).padding(.trailing, 20).frame(height: 54)
        .background { Capsule().fill(.white).shadow(color: .black.opacity(0.08), radius: 12, y: 6) }.overlay(Capsule().strokeBorder(V3.cl))
        .accessibilityElement(children: .contain).accessibilityLabel("全场录音")
    }
}

private struct MockJumpRow: View {
    let text: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: text).font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(1)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .medium)).foregroundStyle(V3.txt) }
            }.padding(.horizontal, 10).frame(height: 32).background(hover ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 回答在左、批注在右：批注和画线的那句话同一高度，挨得太近时往下让；窄时批注排在回答下面。
/// 第一个子视图是回答，后面依次是批注。
private struct MockAnswerLayout: Layout {
    let text: MockRecordText
    let ids: [Int]
    /// 批注列宽；空表示窄屏
    let side: CGFloat?
    let gap: CGFloat

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> (height: CGFloat, rects: [CGRect]) {
        guard !subviews.isEmpty else { return (0, []) }
        let main = max(1, width - (side.map { $0 + gap } ?? 0)), measured = text.measure(main)
        var rects = [CGRect(x: 0, y: 0, width: main, height: measured.height)]
        var bottom: CGFloat = side == nil ? measured.height + 12 : 0
        for (index, view) in subviews.dropFirst().enumerated() {
            let wide = side ?? width, height = view.sizeThatFits(ProposedViewSize(width: wide, height: nil)).height
            let top = side == nil ? bottom : max(bottom, (ids.indices.contains(index) ? measured.tops[ids[index]] : nil) ?? bottom)
            rects.append(CGRect(x: side == nil ? 0 : main + gap, y: top, width: wide, height: height))
            bottom = top + height + (side == nil ? 12 : 16)
        }
        return (rects.map(\.maxY).max() ?? 0, rects)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 600
        return CGSize(width: width, height: frames(width, subviews).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, rect) in zip(subviews, frames(bounds.width, subviews).rects) {
            view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY), proposal: ProposedViewSize(rect.size))
        }
    }
}
