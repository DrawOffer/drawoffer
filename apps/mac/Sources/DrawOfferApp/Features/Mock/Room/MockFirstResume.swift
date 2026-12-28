import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 还没有简历时用到的图层。
enum FirstResumeArt {
    static let pinnedBack = SketchArt(RoomFigures.pinnedBack), pinnedSheet = SketchArt(RoomFigures.pinnedSheet)
    static let pins = RoomFigures.pins.map { SketchArt(RoomFigures.pin($0)) }
    static let held = SketchArt(RoomFigures.heldSheet), heldRead = RoomFigures.heldRead.map { SketchArt([$0]) }
    static let file = SketchArt(RoomFigures.fileSheet), fileRead = RoomFigures.fileRead.map { SketchArt([$0]) }
    static let grip = SketchArt(RoomFigures.grip)
    static let waits = RoomFigures.placeholders.map { (square: SketchArt($0.square), bar: SketchArt([$0.bar])) }
    static let squares = (0..<RoomFigures.readLines).map { SketchArt(RoomFigures.square($0, .none)) }
    static let label = SketchArt([Sketch.inkLine(MockWhiteboard.places[0].x, 413, MockWhiteboard.places[2].w, 31)])
    static func warm() -> Int { [pinnedBack, pinnedSheet, held, file, grip, label].count + pins.count + heldRead.count + fileRead.count + waits.count + squares.count }
}

/// 模拟面试首页还没有简历时（Web `room/FirstResume.tsx`，Figma 09 页 01）：白板上钉着一张空白简历，点它或把文件拖上来就开始导入。
/// 面试官接过这张纸一行行看，读到一段经历，白板上就写一条；读完放下纸，直接请用户开始第一场，不跳去编辑页。
/// 接口不给解析进度：看完一遍还没解析好，就从头再慢慢看，解析好了再收尾。
struct MockFirstResume: View {
    let intake: ResumeIntake
    /// 首页数据里已经有简历了
    let ready: Bool
    let creating: Bool
    let choose: () -> Void
    let drop: (URL) -> Void
    let create: () -> Void
    let start: () -> Void
    let settled: () -> Void

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.sketchScale) private var k
    @State private var clock = Clock()
    @State private var hovered = false
    @State private var dragging = false
    @State private var cost: String?
    @Environment(SessionStore.self) private var session

    // 时间表（毫秒）：接过简历；每行多久，其中眼睛扫过一行、名字飞到白板；全部读完再歇一下；再看一遍时每行更慢；放下纸
    private static let start = 2500.0, each = 1650.0, scan = 760.0, fly = 820.0, rest = 1000.0, slow = 2300.0, fade = 900.0, closing = 3200.0
    private static let lines = RoomFigures.readLines

    /// 画面走到哪了：只在画每一帧时往前推。
    private final class Clock {
        var last: Date?, T = 0.0, close = -1.0, running = false
        func step(_ now: Date, intake: (active: Bool, uploading: Bool, waiting: Bool), count: Int, done: Bool, still: Bool) {
            let passed = last.map { min(100, max(0, now.timeIntervalSince($0) * 1000)) } ?? 0
            last = now
            guard intake.active else { T = 0; close = -1; running = false; return }
            // 刚选的文件从接过简历放起；进页面时已经在读的，直接从第一行开始
            if !running { running = true; T = intake.uploading ? 0 : MockFirstResume.start; close = -1 }
            let read = MockFirstResume.start + Double(max(1, count)) * MockFirstResume.each + MockFirstResume.rest
            if still { T = intake.waiting ? MockFirstResume.start : read; close = done ? MockFirstResume.closing : -1; return }
            if close < 0 {
                T = intake.waiting ? max(T, min(MockFirstResume.start, T + passed)) : T + passed
                if done, T >= read { close = 0 }
            } else { close = min(MockFirstResume.closing, close + passed) }
        }
    }

    var body: some View {
        let names = intake.names ?? []
        TimelineView(.animation(minimumInterval: intake.active ? nil : 1.0 / 12, paused: still && !intake.active)) { context in
            let _ = clock.step(context.date, intake: (intake.active, intake.uploading, intake.names == nil || intake.uploading), count: names.count, done: intake.parsed && ready, still: still)
            Frame(T: clock.T, close: clock.close, names: names, active: intake.active, glance: still || intake.active ? 0 : pow(max(0, sin(context.date.timeIntervalSinceReferenceDate / 2.3)), 6),
                  fileName: intake.fileName, hint: hint, creating: creating, choose: choose, create: create, start: start)
                .onChange(of: clock.close >= Self.closing) { _, over in if over { settled() } }
        }
        .overlay {
            if !intake.active {
                SketchCanvas {
                    Button(action: choose) { Color.white.opacity(0.001).frame(width: RoomFigures.pinned.width * k, height: RoomFigures.pinned.height * k).contentShape(Rectangle()) }
                        .buttonStyle(.plain).disabled(creating).onHover { hovered = $0 }.accessibilityLabel("放进你的简历").sketchTop(RoomFigures.pinned.minX, RoomFigures.pinned.minY)
                }
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { dragging }, set: { dragging = $0 && !intake.active })) { providers in
            guard !intake.active, !creating, let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in dragging = false; drop(url) }
            }
            return true
        }
        .task {
            await RoomArt.warmArms()
            let prices = try? await session.api.careerRequest(path: "/api/billing/feature-prices", method: "GET", query: [:], body: nil)
            cost = (prices?["items"]?.items.first { $0.text("featureCode") == "resume_import" }).map { FeatureCostLabel.label($0) }
        }
    }

    private var hint: String {
        if dragging { return "松手，开始读这份简历" }
        return hovered ? ["支持 PDF、Word、Markdown", cost].compactMap { $0 }.joined(separator: "，") : "点一下这张纸，或者把简历文件拖上来"
    }

    /// 第 T 毫秒的样子；close 是开始收尾后的毫秒数，没到收尾时为负。
    private struct Frame: View {
        let T: Double, close: Double
        let names: [String]
        let active: Bool
        let glance: Double
        let fileName: String?
        let hint: String
        let creating: Bool
        let choose: () -> Void, create: () -> Void, start: () -> Void
        @Environment(\.sketchScale) private var k

        private typealias F = RoomFigures
        private typealias Art = FirstResumeArt
        private static let eye = F.k * 0.72
        private static let sheet = pt(F.held.midX, F.held.midY), pinnedAt = pt(F.pinned.midX, F.pinned.midY)
        /// 桌上那摞纸的最上面
        private static let pile = pt(F.answererX - 97 * F.k, F.table - 6.4 * F.k)
        private static func arc(_ from: Double, _ by: Double, _ to: Double, _ u: Double) -> Double { (1 - u) * (1 - u) * from + 2 * u * (1 - u) * by + u * u * to }
        private static func shift(_ x: Double, _ y: Double) -> CGAffineTransform { CGAffineTransform(translationX: x, y: y) }

        private func at(_ from: Double, _ to: Double) -> Double { Ease.span(T, from, to) }
        private func end(_ from: Double, _ to: Double) -> Double { Ease.span(close, from, to) }
        private var now: Double { T - MockFirstResume.start }
        private var count: Int { names.count }

        // 读到哪一行；看完一遍就从头再慢慢看
        private var again: Double {
            let spare = now - Double(MockFirstResume.lines) * MockFirstResume.each
            return spare < 0 ? -1 : spare.truncatingRemainder(dividingBy: MockFirstResume.fade + Double(MockFirstResume.lines) * MockFirstResume.slow)
        }
        private func swept(_ i: Int) -> Double {
            let from = Double(i)
            if again < 0 { return Ease.out(Ease.span(now, from * MockFirstResume.each, from * MockFirstResume.each + MockFirstResume.scan)) }
            return again < MockFirstResume.fade ? 1 : Ease.out(Ease.span(again - MockFirstResume.fade, from * MockFirstResume.slow, from * MockFirstResume.slow + MockFirstResume.scan * 1.5))
        }

        // 纸从白板飞到面试官手里
        private var flown: Double { Ease.swing(at(330, 1430)) }
        private var hold: Double { (0.5 * Ease.swing(at(560, 1300)) + 0.5 * Ease.swing(at(1430, 1950))) * (1 - Ease.swing(end(250, 1250))) }
        private var hand: CGPoint { F.hand(at: hold) }
        private var holding: Bool { active && T > 1330 && close < 640 }
        private struct Flight { var x, y, turn, scale, small: Double }
        private var flight: Flight {
            let rest = F.hand(at: 1), hand = hand, u = flown
            let to = pt(Self.sheet.x + (hand.x - rest.x) * F.k, Self.sheet.y + (hand.y - rest.y) * F.k)
            let small = F.held.height / F.pinned.height
            return Flight(x: Self.arc(Self.pinnedAt.x, 700, to.x, u), y: Self.arc(Self.pinnedAt.y, 262, to.y, u), turn: Ease.mix(F.pinnedTilt, F.heldTilt, u) - 9 * sin(.pi * u),
                          scale: Ease.mix(1, small, min(1, u * 1.12)), small: small)
        }

        private var pose: RoomPose {
            var pose = RoomPose()
            guard active else { pose.askGaze = CGSize(width: 1.6 * glance * Self.eye, height: -0.52 * glance * Self.eye); return pose }
            let start = F.hand(at: 0), hand = hand
            pose.arm = Int((Ease.clamp(hold) * 2 * Double(F.half)).rounded())
            pose.hand = CGSize(width: (hand.x - start.x) * F.k, height: (hand.y - start.y) * F.k)
            pose.handShown = !holding
            pose.lid = Ease.mix(F.lidOpen, F.lidShut, Ease.swing(at(620, 1150)) - Ease.swing(end(800, 1350)))
            // 面试官：抬头看纸飞过来，再低头一行行读
            let again = again, reading = now >= 0 && close < 0
            let line = again < 0 ? Ease.clamp((now / MockFirstResume.each).rounded(.down), 0, Double(MockFirstResume.lines - 1))
                : again < MockFirstResume.fade ? 0 : min(Double(MockFirstResume.lines - 1), ((again - MockFirstResume.fade) / MockFirstResume.slow).rounded(.down))
            let into = again < 0 ? now - line * MockFirstResume.each : again - MockFirstResume.fade - line * MockFirstResume.slow
            let pace = again < 0 ? MockFirstResume.scan : MockFirstResume.scan * 1.5
            let across = into < pace ? Ease.mix(-1.5, 1.7, Ease.swing(Ease.clamp(into / pace))) : Ease.mix(1.7, -1.5, Ease.swing(Ease.span(into, pace, pace + 260)))
            let lookUp = at(300, 620) * (1 - at(1350, 1800)), bowed = at(1800, 2400) * (1 - end(0, 350))
            pose.askGaze = CGSize(width: (reading ? across : 1.6 * lookUp) * Self.eye, height: (reading ? 1.1 + line * 0.22 : -1.3 * lookUp) * Self.eye)
            pose.askTurn = Ease.mix(0, 4 + (now >= 0 ? line * 1.1 : 0), bowed) - 7 * Ease.swing(lookUp)
            // 对面的人：目光跟着飞过去的纸和字，收尾时看着对方把纸放下
            var x = 0.0, y = 0.0, tilt = 0.0
            if T > 250, T < 1700 { let u = at(250, 1700), wave = sin(.pi * u); x = Ease.mix(-1.6, 1.2, Ease.swing(u)) * wave; y = -1.5 * wave; tilt = -6 * wave }
            if close > 300, close < 1500 { let wave = sin(.pi * end(300, 1500)); x = 0.9 * wave; y = 0.7 * wave }
            for i in 0..<count {
                let leave = leave(i)
                guard now > leave, now < leave + MockFirstResume.fly + 320 else { continue }
                let seen = Ease.span(now, leave, leave + MockFirstResume.fly + 320), wave = sin(.pi * seen)
                x += Ease.mix(1, -1.8, seen) * wave; y -= 1.5 * wave; tilt -= 6 * wave
            }
            pose.otherGaze = CGSize(width: x * Self.eye, height: y * Self.eye); pose.otherTurn = tilt
            return pose
        }
        /// 第 i 个名字从纸上飞出去的时刻
        private func leave(_ i: Int) -> Double { Double(i) * MockFirstResume.each + MockFirstResume.scan - 60 }

        var body: some View {
            let flight = flight
            SketchCanvas {
                MockRoomScene(pose: pose)
                SketchZoom(at: F.askTip) { SketchLayer(RoomArt.askGreeting); bubble }
                if active { SketchCanvas { whiteboard } }
                let lifted = at(300, 620)
                SketchLayer(Art.pinnedBack, move: Self.shift(0, 22 * Ease.swing(lifted)).concatenating(.rotate(F.pinnedTilt, F.pinned.midX, F.pinned.minY)), opacity: 1 - lifted)
                SketchWords(hint, x: F.pinned.midX, y: 672, size: 13, from: .middle, tone: .soft).opacity(1 - at(60, 300))
                if active { SketchCanvas { heldPaper(flight) } }
                SketchCanvas {
                    SketchLayer(Art.pinnedSheet, move: CGAffineTransform.scale(at: Self.pinnedAt.x, Self.pinnedAt.y, flight.scale * Ease.mix(1, F.held.width / (F.pinned.width * flight.small), flown), flight.scale)
                        .concatenating(.rotate(flight.turn, Self.pinnedAt.x, Self.pinnedAt.y)).concatenating(Self.shift(flight.x - Self.pinnedAt.x, flight.y - Self.pinnedAt.y)),
                                opacity: 1 - Ease.span(flown, 0.72, 0.9))
                    ForEach(0..<Art.pins.count, id: \.self) { i in
                        let u = at(120 + Double(i) * 70, 420 + Double(i) * 70), pin = F.pins[i]
                        SketchLayer(Art.pins[i], move: CGAffineTransform.scale(at: pin.x, pin.y, 1 - 0.5 * u).concatenating(Self.shift((i > 0 ? 16 : -16) * u, -34 * u + 58 * u * u)), opacity: 1 - Ease.span(u, 0.55, 1))
                    }
                }
                if active { SketchCanvas { found } }
            }
        }

        // MARK: 气泡里的话和按钮

        @ViewBuilder private var bubble: some View {
            let go = at(150, 400), bye = 1 - end(150, 400)
            if go < 1 {
                SketchCanvas {
                    say("你好，", "请先给我看一下你的简历。", 1, 1)
                    HStack(spacing: 12 * k) {
                        Button("导入简历", action: choose).buttonStyle(SketchButton(height: .xl)).disabled(active)
                        Button("新建一份", action: create).buttonStyle(SketchButton(dark: false, height: .xl)).disabled(active || creating)
                    }.sketchTop(92, 246)
                }.opacity(1 - go)
            }
            if active, T > 460, bye > 0 {
                SketchCanvas {
                    say("稍等，", "我先看一下你的简历。", at(470, 680), at(1480, 2040))
                    fileSlip.opacity(at(2150, 2450)).offset(y: 8 * k * (1 - Ease.out(at(2150, 2500))))
                }.opacity(bye)
            }
            if close > 470 {
                SketchCanvas {
                    say("看完了，", "请先做一个自我介绍。", end(480, 760), end(1000, 1560))
                    HStack(spacing: 16 * k) {
                        Button(MockBoard.first.label, action: start).buttonStyle(SketchButton(height: .xl, minWidth: 136))
                            .scaleEffect(0.9 + 0.1 * Ease.pop(end(1600, 1900)), anchor: .leading).opacity(end(1600, 1900))
                        Text(verbatim: MockBoard.first.hint).font(V3.sans(SketchType.size(13, k))).foregroundStyle(MockPalette.fnt).lineLimit(1).fixedSize().opacity(end(1850, 2150))
                    }.sketchTop(92, 246)
                }
            }
        }

        private func say(_ one: String, _ two: String, _ first: Double, _ second: Double) -> some View {
            SketchCanvas {
                SketchWords(one, x: 92, y: 165, size: 36, serif: true, reveal: first)
                SketchWords(two, x: 92, y: 211, size: 36, serif: true, reveal: second)
            }
        }

        private var fading: Double { again >= 0 && again < MockFirstResume.fade ? 1 - Ease.span(again, 200, 700) : 1 }
        private var fileSlip: some View {
            SketchCanvas {
                SketchLayer(Art.file)
                ForEach(0..<Art.fileRead.count, id: \.self) { i in
                    let from = F.fileLine(i), u = swept(i)
                    SketchLayer(Art.fileRead[i], move: .scale(at: from.x, from.y, max(0.001, u), 1), opacity: u > 0 ? fading : 0)
                }
                SketchWords(fileName ?? "你的简历", x: 142, y: 264, bold: true, width: 380)
                SketchWords("读完就可以开始，可以先去别处看看", x: 142, y: 285, size: 13, tone: .soft)
            }
        }

        // MARK: 面试官手里的纸

        @ViewBuilder private func heldPaper(_ flight: Flight) -> some View {
            // 读完：纸离手，平放到桌上那摞纸最上面
            let laid = Ease.swing(end(620, 1150)), near = flown < 1 ? flight.scale / flight.small : 1
            let move = Self.shift(-Self.sheet.x, -Self.sheet.y).concatenating(CGAffineTransform(scaleX: near * Ease.mix(1, 1.25, laid), y: near * Ease.mix(1, 0.05, laid)))
                .concatenating(CGAffineTransform(rotationAngle: Ease.mix(flight.turn, 0, laid) * .pi / 180))
                .concatenating(Self.shift(Self.arc(flight.x, (flight.x + Self.pile.x) / 2, Self.pile.x, laid), Self.arc(flight.y, flight.y - 26, Self.pile.y, laid)))
            let shown = (T > 1000 ? Ease.span(flown, 0.62, 0.8) : 0) * (1 - Ease.span(laid, 0.93, 1))
            SketchLayer(Art.held, move: move, opacity: shown)
            ForEach(0..<Art.heldRead.count, id: \.self) { i in
                let line = F.heldLine(i), u = swept(i)
                SketchLayer(Art.heldRead[i], move: CGAffineTransform.scale(at: line.x, line.y, max(0.001, u), 1).concatenating(move), opacity: u > 0 ? fading * shown : 0)
            }
            SketchLayer(Art.grip, move: Self.shift(hand.x * F.k, hand.y * F.k), opacity: holding ? 1 : 0)
        }

        // MARK: 白板：先写下标题，读到的经历飞过来落进一行

        @ViewBuilder private var whiteboard: some View {
            let places = MockWhiteboard.places, slide = (places[2].x - places[0].x) * Ease.swing(end(700, 1200)), shown = at(1500, 1800)
            ForEach(0..<Art.waits.count, id: \.self) { i in
                let come = at(1700 + Double(i) * 90, 2100 + Double(i) * 90)
                let taken = i < count ? 1 - Ease.span(now, leave(i) + MockFirstResume.fly * 0.7, leave(i) + MockFirstResume.fly * 0.95) : 1 - end(300, 700)
                SketchLayer(Art.waits[i].square, opacity: come * taken)
                SketchLayer(Art.waits[i].bar, move: .scale(at: F.Row.text, F.Row.at(i), max(0.001, Ease.out(come)), 1), opacity: come * taken)
            }
            SketchWords(places[2].tab.label, x: places[0].x + slide, y: 405, bold: true).opacity(shown)
            SketchLayer(Art.label, move: CGAffineTransform.scale(at: places[0].x, 413, max(0.001, Ease.out(at(1500, 1900))), 1).concatenating(Self.shift(slide, 0)), opacity: shown)
            ForEach(places.prefix(2), id: \.tab) { SketchWords($0.tab.label, x: $0.x, y: 405, tone: .soft).opacity(end(1000, 1400)) }
        }

        @ViewBuilder private var found: some View {
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                let leave = leave(i), u = Ease.span(now, leave, leave + MockFirstResume.fly), e = Ease.swing(u), landed = Ease.span(now, leave + MockFirstResume.fly - 90, leave + MockFirstResume.fly + 260)
                let width = min(MockWhiteboard.nameBox, SketchText.width(name) * 14), from = F.heldLine(i)
                let home = pt(F.Row.text + width / 2, F.Row.at(i) + 6.5), out = pt(from.x + from.w / 2 + 8, from.y)
                let dx = Self.arc(out.x, (out.x + home.x) / 2, home.x, e) - home.x, dy = Self.arc(out.y, 280, home.y, e) - home.y
                let turn = -7 * sin(.pi * e), scale = Ease.mix(0.42, 1, Ease.out(Ease.span(u, 0, 0.6))), shown = u > 0 ? Ease.span(u, 0, 0.12) : 0
                // 刚读到的一条用荧光笔标着，下一条落下时让出来
                let over = i < count - 1 ? Double(i + 1) * MockFirstResume.each + MockFirstResume.scan + MockFirstResume.fly - 160 : Double(count) * MockFirstResume.each + MockFirstResume.rest - 300
                FoundMark(index: i, name: name, move: CGAffineTransform.scale(at: home.x, home.y, scale).concatenating(.rotate(turn, home.x, home.y)).concatenating(Self.shift(dx, dy)), opacity: shown * (1 - Ease.span(now, over, over + 300)))
                SketchLayer(Art.squares[i], move: .scale(at: F.Row.x + 6.5, F.Row.at(i) + 6.5, max(0.001, Ease.pop(landed))), opacity: landed > 0 ? 1 : 0)
                Text(verbatim: name).font(V3.sans(SketchType.size(14, k))).foregroundStyle(V3.txt).lineLimit(1).frame(height: 20 * k)
                    .scaleEffect(scale).rotationEffect(.degrees(turn)).offset(x: dx * k, y: dy * k).opacity(shown)
                    .sketchTop(F.Row.text, F.Row.at(i) - 3.5, width: MockWhiteboard.nameBox)
                SketchWords("还没有被问过", x: F.Row.right, y: F.Row.at(i) + 11, size: 12, from: .right, tone: .faint).opacity(end(1300 + Double(i) * 110, 1600 + Double(i) * 110))
            }
        }
    }

    /// 荧光笔那一道只画一次。
    private struct FoundMark: View {
        let index: Int
        let name: String
        let move: CGAffineTransform
        let opacity: Double
        @State private var art: SketchArt
        init(index: Int, name: String, move: CGAffineTransform, opacity: Double) {
            self.index = index; self.name = name; self.move = move; self.opacity = opacity
            _art = State(wrappedValue: Self.make(index, name))
        }
        @MainActor private static var cache: [String: SketchArt] = [:]
        @MainActor private static func make(_ index: Int, _ name: String) -> SketchArt {
            let key = "\(index):\(name)"
            if let made = cache[key] { return made }
            let made = MockWhiteboard.swept(index, name)
            if cache.count > 20 { cache = [:] }
            cache[key] = made
            return made
        }
        var body: some View { SketchLayer(art, move: move, opacity: opacity) }
    }
}
