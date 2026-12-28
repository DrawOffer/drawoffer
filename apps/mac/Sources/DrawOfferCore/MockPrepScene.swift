import Foundation

/// 准备页动画（Web `v2/prepScene.ts`）：全程一个画面——考点云里逐个选出这一场的考点，围成一圈，一个接一个进入中间的气泡写成题目，
/// 再一起出来逐个打勾；语音面试最后缩进两个方块，接上设备检查。这里只算每一刻各样东西在哪、多大、多淡，画法在 App 端。
///
/// 两条时间：`w` 是真实经过的秒数，`t` 是故事走到第几秒。每一步有最短时长（`MockPrep.plan`）；后端更慢时 `t` 停在
/// `firstGate`（等选题结果）和 `plan.gate`（等题目写完），画面按 `w` 继续转动。
public final class MockPrepScene {
    public static let size = CGSize(width: 1200, height: 740)
    public static let tileX = [440.0, 760.0], tileTop = 206.0, tileSide = 176.0
    public static let bubble = CGRect(x: 430, y: 302, width: 340, height: 180)
    private static let cx = 600.0, cy = 400.0, ringY = 396.0, bubbleY = 392.0, tileY = 294.0
    /// 云里的位置数：备选考点最多 40 个，多出来的留作没有名字的小点
    private static let spots = 44
    /// 名字出来后至少看这么久才开始挑
    private static let readSeconds = 2.2
    private static let longWait = 10.0

    // MARK: 一帧

    public struct Frame: Sendable {
        public struct Head: Sendable { public var title: String, desc: String, opacity: Double, dy: Double }
        public struct Legend: Sendable {
            public struct Item: Sendable { public var kind: MockPrep.Kind, count: Int?, opacity: Double, dy: Double }
            public var items: [Item], opacity: Double
        }
        public struct Timeline: Sendable { public var opacity: Double, rail: Double, dots: [Double], end: String, labels: [Double] }
        public struct Word: Sendable {
            public var name: String, kind: MockPrep.Kind?, held: Bool
            /// 中心
            public var x: Double, y: Double
            public var width: Double, scale: Double, opacity: Double, z: Double
            /// 名字出来了多少、小点还剩多少、勾长出了多少
            public var label: Double, dot: Double, mark: Double
        }
        public struct Chip: Sendable {
            public var name: String, kind: MockPrep.Kind, from: MockPrep.Kind
            public var x: Double, y: Double
            public var width: Double, scale: Double, opacity: Double, z: Double
            /// 从小点展开成标签的进度（会过头一点再回来）、底色换了多少、勾长出了多少
            public var spread: Double, tint: Double, ok: Double
        }
        /// 考点下面的原因：上边中点
        public struct Why: Sendable { public var text: String, kind: MockPrep.Kind?, x: Double, y: Double, opacity: Double, z: Double }
        public struct Bubble: Sendable { public var opacity: Double, sx: Double, sy: Double, dots: [Double] }
        public var heads: [Head] = [], legends: [Legend] = [], timeline: Timeline?
        public var words: [Word] = [], chips: [Chip] = [], whys: [Why] = []
        public var bubble: Bubble?, tile = 0.0
        /// 最下面一句：题目准备好后没有
        public var leave: String?
    }

    private struct Spot { var x = 0.0, y = 0.0, s = 1.0, z = 0.0, o = 0.0 }
    private struct WordNode { var spot: Int, word: MockPrep.Word?, width = 24.0, leaving = Double.infinity, held = 0.0, at = Spot(), size = 1.0 }
    private struct PickNode { var spot: Int, width: Double, whyWidth: Double, from: MockPrep.Kind, born: Double, at = Spot(), hot = 0.0 }

    // MARK: 算式

    private static func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, v)) }
    private static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
    /// t 在 a 到 b 之间走了多少；a 还没定（无穷大）时为 0
    private static func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { a == .infinity ? 0 : clamp((t - a) / (b - a)) }
    private static func out(_ k: Double) -> Double { 1 - pow(1 - k, 4) }
    private static func inOut(_ k: Double) -> Double { k < 0.5 ? 4 * k * k * k : 1 - 4 * pow(1 - k, 3) }
    private static func smooth(_ k: Double) -> Double { k * k * (3 - 2 * k) }
    private static func spring(_ k: Double, _ z: Double = 0.72, _ w: Double = 10) -> Double {
        if k <= 0 { return 0 }
        if k >= 1 { return 1 }
        let d = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * k) * (cos(d * k) + z * w / d * sin(d * k))
    }

    /// 球面上均匀分布的位置；转到正面时最适合看清的几处留给会被选中的考点
    private static let sphere: [(x: Double, y: Double, z: Double)] = (0..<spots).map { i in
        let y = 1 - (Double(i) + 0.5) * 2 / Double(spots), r = (1 - y * y).squareRoot(), a = Double(i) * .pi * (3 - 5.0.squareRoot())
        return (cos(a) * r, y, sin(a) * r)
    }
    static let front: [Int] = {
        let want = [(-0.1, 0.78), (-0.62, -0.42), (0.55, -0.5), (-0.55, 0.32), (0.6, 0.3), (0.02, -0.8), (0.08, -0.18), (-0.05, 0.3), (-0.72, -0.05), (0.72, -0.1)]
        var used = Set<Int>()
        return want.map { x, y in
            func far(_ i: Int) -> Double { hypot(sphere[i].x - x, sphere[i].y - y) + (sphere[i].z > 0 ? 0 : 9) }
            let best = sphere.indices.filter { !used.contains($0) }.min { far($0) < far($1) } ?? 0
            used.insert(best)
            return best
        }
    }()

    // MARK: 状态

    private let voice: Bool
    /// 一行文字按某个字号有多宽
    private let measure: (String, Double) -> Double
    private var words: [WordNode]
    private var picks: [PickNode] = []
    private var plan: MockPrep.Plan?
    private var ready = false
    private var headings = [MockPrep.Heading(at: 0, title: "正在梳理考察范围", desc: "")]
    private var cloudKinds: [MockPrep.Kind]?
    private var end = ""
    private var namedAt = -1.0
    public private(set) var w = 0.0
    public private(set) var t = 0.0
    private var rate = 1.0, waited = 0.0, focus = 0.0, turn = 0.0, turnSpeed = 0.0
    /// 选题结果到了之后，云顺势转回正面
    private var landing: (from: Double, to: Double, speed: Double, start: Double, length: Double)?
    private var ringTurn = 1.2, ringSpeed = 0.75
    private var eatenAt: [Double] = [], eaten = 0
    private var slots: [Int]?, sides: [Double]?
    private var pointer = CGPoint.zero
    /// 指针离画面中心多远（-0.5 到 0.5），画面跟着偏一点
    public var lean = CGPoint.zero

    public init(voice: Bool, measure: @escaping (String, Double) -> Double) {
        self.voice = voice; self.measure = measure
        words = (Self.front + Self.sphere.indices.filter { !Self.front.contains($0) }).map { WordNode(spot: $0, word: nil) }
    }

    /// 备选考点、选题结果和完成状态一到就交进来，每样只用第一次的。
    public func update(words next: [MockPrep.Word], plan incoming: MockPrep.Plan?, ready: Bool, now: Date = Date()) {
        self.ready = ready
        if namedAt < 0, !next.isEmpty { name(next) }
        if plan == nil, let incoming { choose(incoming, now: now) }
    }

    /// 这一段演完了：语音是两个方块已经就位，文字是“准备完成”看完了。
    public var finished: Bool { guard let plan, ready else { return false }; return t >= (voice ? plan.device + 0.05 : plan.done + 1.7) }
    /// 接上设备检查后画面不再变化
    public var settled: Bool { guard let plan, voice else { return false }; return t > plan.device + 1 }

    /// 不要动画时直接走到画面稳定的样子：没选好停在考点云，选好了停在那一圈，准备完就走到底。
    public func settle() {
        for _ in 0..<3000 {
            let there = plan.map { ready ? t >= $0.device + 1 : t >= $0.write - 0.3 } ?? (t >= MockPrep.firstGate && w > 4)
            if there { return }
            advance(1 / 30)
        }
    }

    private func name(_ list: [MockPrep.Word]) {
        // 每类的第一个放到正面的位置（多半会被选中），其余按顺序铺开；剩下的位置留作没有名字的小点
        var queues = MockPrep.Kind.allCases.map { kind in list.indices.filter { list[$0].kind == kind && !list[$0].held } }
        var ahead: [Int] = []
        while ahead.count < Self.front.count, queues.contains(where: { !$0.isEmpty }) {
            for i in queues.indices where !queues[i].isEmpty && ahead.count < Self.front.count { ahead.append(queues[i].removeFirst()) }
        }
        let others = list.indices.filter { !ahead.contains($0) }
        // 同一来源的考点分散到整个球面，不挤在一处
        let spread = (Self.front.count..<words.count).map { ($0, (Double($0 - Self.front.count) * 0.618).truncatingRemainder(dividingBy: 1)) }.sorted { $0.1 < $1.1 }.map(\.0)
        for (slot, index) in Array(zip(ahead.indices, ahead)) + Array(zip(spread, others)) {
            words[slot].word = list[index]
            words[slot].width = min(300, 20 + measure(list[index].name, 22))
        }
        namedAt = w
        cloudKinds = MockPrep.Kind.allCases.filter { kind in list.contains { $0.kind == kind } }
    }

    private func choose(_ next: MockPrep.Plan, now: Date) {
        plan = next
        let instant = namedAt < 0 || w - namedAt < 0.1
        // 选中的考点已经在正面的，就地选中；其余补到剩下的正面位置，原来在那里的词让开
        var free = Array(Self.front.prefix(max(next.picks.count, 8)))
        let own = next.picks.map { pick -> Int? in
            guard let found = words.first(where: { item in item.word.map { free.contains(item.spot) && MockPrep.samePoint(pick.name, $0.name) } ?? false }) else { return nil }
            free.removeAll { $0 == found.spot }
            return found.spot
        }
        picks = next.picks.enumerated().map { i, pick in
            let matched = own[i] != nil
            let spot = own[i] ?? (free.isEmpty ? Self.front[i % Self.front.count] : free.removeFirst())
            let standing = words.first { $0.spot == spot }?.word?.kind
            for j in words.indices {
                let here = words[j].spot == spot
                guard here || words[j].word.map({ MockPrep.samePoint(pick.name, $0.name) }) == true else { continue }
                words[j].leaving = matched && here ? w - 1 : min(words[j].leaving, instant ? w - 1 : w)
            }
            return PickNode(spot: spot, width: min(330, measure(pick.name, 22)) + 44, whyWidth: measure(pick.why, 15), from: matched ? standing ?? pick.kind : pick.kind == .new ? .job : pick.kind,
                            born: matched || instant ? w - 1 : w)
        }
        eatenAt = picks.map { _ in .infinity }
        // 第一句已经在画面上，只接上后面的
        headings = [headings[0]] + next.headings.dropFirst()
        if let days = next.days {
            let date = Beijing.calendar.dateComponents([.month, .day], from: now.addingTimeInterval(Double(days) * 86_400))
            end = "\(date.month ?? 1) 月 \(date.day ?? 1) 日"
        }
    }

    // MARK: 位置

    private func spotAt(_ spot: Int, _ push: Double) -> Spot {
        let p = Self.sphere[spot], a = turn + pointer.x * 0.45, list = plan?.list ?? .infinity
        let c = 0.2 * sin(w * 0.5) * (1 - Self.seg(t, list - 1.5, list)) + pointer.y * 0.3
        let x1 = p.x * cos(a) + p.z * sin(a), z1 = -p.x * sin(a) + p.z * cos(a)
        let y2 = p.y * cos(c) - z1 * sin(c), z2 = p.y * sin(c) + z1 * cos(c)
        let from = 0.08 + (Double(spot) * 0.618).truncatingRemainder(dividingBy: 1) * 0.9, k = Self.seg(w, from, from + 1)
        let days = plan?.daysAt ?? .infinity
        let tight = Self.smooth(Self.seg(t, days + 0.5, days + 2.3)) * (plan?.near == true ? 0.2 : 0.06)
        let drop = 30 * Self.smooth(Self.seg(t, days, days + 0.8))
        let r = Self.mix(1.9, 1, Self.out(k)) * (1 - tight) * (1 + push), q = 1 / (1.75 - z2 * 0.6)
        return Spot(x: Self.cx + x1 * r * q * 640, y: Self.cy + drop + y2 * r * q * 385, s: Self.mix(0.5, 1.12, (z2 + 1) / 2), z: z2, o: Self.smooth(k))
    }

    private func ringAt(_ index: Int) -> Spot {
        let n = max(1, picks.count), a = Double(slots?[index] ?? index) * 2 * .pi / Double(n) - ringTurn
        let rx: Double = n >= 6 ? 455 : n >= 3 ? 380 : n == 2 ? 280 : 0, z = n == 1 ? 1 : cos(a)
        return Spot(x: Self.cx + sin(a) * rx, y: Self.ringY + z * (n == 1 ? 0 : 172), s: Self.mix(0.8, 1.28, (z + 1) / 2) * min(1, 8.6 / Double(n)), z: z,
                    o: Self.mix(0.5, 1, Self.smooth((z + 1) / 2)))
    }

    /// 进圈时各走最近的位置，保持原来的左右次序，互不穿插
    private func assignSlots() {
        func angle(_ p: Spot) -> Double { atan2((p.x - Self.cx) / 455, (p.y - Self.ringY) / 172) }
        let n = picks.count
        let from = picks.indices.map { ($0, spotAt(picks[$0].spot, 0.1)) }.sorted { angle($0.1) < angle($1.1) }
        let to = picks.indices.map { ($0, ringAt($0)) }.sorted { angle($0.1) < angle($1.1) }
        func cost(_ shift: Int) -> Double { from.indices.reduce(0) { sum, j in let goal = to[(j + shift) % n].1; return sum + pow(goal.x - from[j].1.x, 2) + pow(goal.y - from[j].1.y, 2) } }
        let best = (0..<n).min { cost($0) < cost($1) } ?? 0
        var found = Array(repeating: 0, count: n)
        for j in from.indices { found[from[j].0] = to[(j + best) % n].0 }
        slots = found
    }

    // MARK: 往前走

    public func advance(_ dt: Double) {
        pointer.x += (lean.x - pointer.x) * min(1, dt * 4)
        pointer.y += (lean.y - pointer.y) * min(1, dt * 4)
        let gate = MockPrep.firstGate
        let chosen = plan != nil && (namedAt < 0 || w - namedAt >= Self.readSeconds)
        var want = 1.0
        if !chosen && t >= gate { want = 0 }
        if let plan, !ready, t >= plan.eat - 0.1 { want = t >= plan.gate ? 0 : 0.24 }
        rate = want == 0 ? 0 : rate + (want - rate) * min(1, dt * 7)
        w += dt
        var next = t + rate * dt
        if !chosen { next = min(next, max(gate, t)) }
        if let plan, !ready { next = min(next, max(plan.gate, t)) }
        t = next
        waited = want == 1 ? 0 : waited + dt
        focus += ((!chosen && t >= gate - 0.2 && namedAt >= 0 ? 1 : 0) - focus) * min(1, dt * 3)

        // 云的转动：开场快、随后匀速；选题结果到了就顺势转回正面停下，选中的考点刚好在前面
        if let plan, chosen, landing == nil, t >= gate {
            let length = plan.list - 0.6 - t
            if length > 1.5 {
                var to = ((turn + turnSpeed * length * 0.5 - 1) / (2 * .pi)).rounded(.up) * 2 * .pi
                if to - turn < 0.8 { to += 2 * .pi }
                landing = (turn, to, turnSpeed, t, length)
            }
        }
        if let landing {
            let k = Self.seg(t, landing.start, landing.start + landing.length)
            turn = landing.from + (landing.to - landing.from) * (3 * k * k - 2 * k * k * k) + landing.speed * landing.length * (k * k * k - 2 * k * k + k)
        } else {
            turnSpeed = 0.42 + 2.4 * pow(1 - Self.seg(w, 0, 2.6), 2)
            turn += turnSpeed * (plan.map { 1 - Self.seg(t, $0.list - 0.3, $0.list + 0.5) } ?? 1) * dt
        }
        guard let plan else { return }
        let speed = t < plan.write ? 0.72 : t < plan.review ? 0.95 : t < plan.done ? 1.15 : 0.12
        ringSpeed += (speed - ringSpeed) * min(1, dt * 2.2)
        if t > plan.list - 0.3 { ringTurn += ringSpeed * dt }
        if slots == nil, t >= plan.list - 0.02 { assignSlots() }
        // 转到最前面的先进气泡；题目没写完时停在最后两三个
        while eaten < picks.count, t >= plan.eat + Double(eaten) * MockPrep.gap {
            if let front = picks.indices.filter({ eatenAt[$0] == .infinity }).max(by: { ringAt($0).z < ringAt($1).z }) { eatenAt[front] = w }
            eaten += 1
        }
        if sides == nil, t >= plan.device - 0.66 {
            let row = picks.indices.sorted { ringAt($0).x < ringAt($1).x }
            var found = Array(repeating: 0.0, count: picks.count)
            for (k, i) in row.enumerated() { found[i] = Self.tileX[Double(k) < Double(row.count) / 2 ? 0 : 1] }
            sides = found
        }
    }

    // MARK: 这一刻的画面

    public func frame() -> Frame {
        var frame = Frame()
        let seg = Self.seg, mix = Self.mix, smooth = Self.smooth, out = Self.out
        let p = plan
        let last = p.map { voice ? $0.device - 0.25 : .infinity } ?? .infinity
        for (i, heading) in headings.enumerated() where t >= heading.at {
            let to = i + 1 < headings.count ? headings[i + 1].at : last
            let k = out(seg(t, heading.at + 0.18, heading.at + 0.7)), x = seg(t, to, to + 0.16)
            let opacity = k * (1 - x)
            if opacity > 0.004 { frame.heads.append(.init(title: heading.title, desc: heading.desc, opacity: opacity, dy: (1 - k) * 14 - x * 10)) }
        }
        let list = p?.list ?? .infinity, pastAt = p?.past ?? .infinity, daysAt = p?.daysAt ?? .infinity
        let past = pastAt < .infinity, day = smooth(seg(t, daysAt + 0.5, daysAt + 2.3)), go = smooth(seg(t, list - 0.05, list + 0.45))

        // 等选题结果时，按来源轮流点亮
        let groups = Double(max(1, cloudKinds?.count ?? 1)), cycle = (w / 1.5).truncatingRemainder(dividingBy: groups)
        func lit(_ kind: MockPrep.Kind) -> Double {
            if groups < 2 || focus < 0.01 { return 1 }
            let order = Double(max(0, cloudKinds?.firstIndex(of: kind) ?? 0))
            let d = abs((cycle - order - 0.5 + groups * 1.5).truncatingRemainder(dividingBy: groups) - groups / 2)
            return mix(1, mix(1, 0.22, smooth(Self.clamp((d - 0.4) / 0.35))), focus)
        }
        if let cloudKinds {
            let end = min(pastAt, daysAt, list), opacity = 1 - seg(t, end, end + 0.16)
            if opacity > 0.004 {
                frame.legends.append(.init(items: cloudKinds.enumerated().map { i, kind in
                    let k = out(seg(w - namedAt, 0.12 + Double(i) * 0.3, 0.7 + Double(i) * 0.3))
                    return .init(kind: kind, count: nil, opacity: k * mix(0.45, 1, (lit(kind) - 0.22) / 0.78), dy: (1 - k) * 10)
                }, opacity: opacity))
            }
        }
        if let p {
            let opacity = out(seg(t, p.list + 0.2, p.list + 0.7)) * (1 - seg(t, p.write, p.write + 0.16))
            if opacity > 0.004 {
                frame.legends.append(.init(items: p.kinds.map { kind in
                    .init(kind: kind, count: p.all.indices.filter { p.all[$0].kind == kind && t >= p.landAt[$0] }.count, opacity: 1, dy: 0)
                }, opacity: opacity))
            }
            if let days = p.days {
                let opacity = seg(t, p.daysAt + 0.25, p.daysAt + 0.5) * (1 - seg(t, p.list - 0.05, p.list + 0.15))
                if opacity > 0.004 {
                    // 时间轴：从今天到面试当天，一格一天；超过三周只留两端
                    let count = days <= 21 ? days + 1 : 2, from = p.daysAt + 0.35
                    frame.timeline = .init(opacity: opacity, rail: Self.inOut(seg(t, from, from + 0.9)), dots: (0..<count).map { i in
                        let k = Double(i) / Double(max(1, count - 1)), a = from + 0.9 * (k < 0.5 ? cbrt(k / 4) : 1 - cbrt((1 - k) / 4))
                        return Self.spring(seg(t, a, a + 0.5), 0.55, 10)
                    }, end: end, labels: (0..<2).map { out(seg(t, from + Double($0) * 0.8, from + 0.4 + Double($0) * 0.8)) })
                }
            }
        }

        // 考点云：先算位置，再让被前面挡住的让开，最后落到画面上
        let cloud = t < list + 0.5
        var boxes: [(x: Double, y: Double, w: Double, h: Double, z: Double, o: Double)] = []
        for i in picks.indices {
            let hotAt = p!.hot[i], hot = smooth(seg(t, hotAt, hotAt + 0.5)), q = spotAt(picks[i].spot, hot * 0.1)
            picks[i].at = q; picks[i].hot = hot
            let s = q.s * (1 + 0.24 * hot), label = hotAt < list ? hot * (1 - go) : 0
            let top = mix(14, 26, hot) * s, bottom = max(top, (31 * s + 24) * label)
            boxes.append((q.x, q.y + (bottom - top) / 2, max((picks[i].width - mix(24, 0, hot)) * s, picks[i].whyWidth * label), top + bottom, q.z + hot * 9, q.o * smooth(seg(w, picks[i].born, picks[i].born + 0.5))))
        }
        if cloud {
            for j in words.indices {
                let lag = Double(j % 9) * 0.09
                let g = words[j].word?.held == true && past ? smooth(seg(t, pastAt + 0.45 + lag, pastAt + 0.95 + lag)) : 0
                let q = spotAt(words[j].spot, -0.1 * g), size = q.s * (1 - 0.12 * g) * (1 - go * 0.3)
                words[j].at = q; words[j].held = g; words[j].size = size
                boxes.append((q.x, q.y, words[j].width * size, 28 * size, q.z - g * 0.5, words[j].word == nil ? 0 : q.o * (1 - seg(w, words[j].leaving, words[j].leaving + 0.5))))
            }
        }
        func clear(_ index: Int) -> Double {
            let a = boxes[index]
            var m = 1.0
            for i in boxes.indices where i != index {
                let b = boxes[i], dz = b.z - a.z
                if dz < -0.12 || b.o <= 0 { continue }
                let ox = (a.w + b.w) / 2 + 10 - abs(a.x - b.x), oy = (a.h + b.h) / 2 + 3 - abs(a.y - b.y)
                if ox <= 0 || oy <= 0 { continue }
                m *= 1 - smooth(min(Self.clamp(ox / 22), Self.clamp(oy / 12))) * smooth(Self.clamp((dz + 0.12) / 0.24)) * b.o
            }
            return m
        }
        if cloud {
            for (j, item) in words.enumerated() {
                let q = item.at
                var o = q.o * Self.clamp((q.z + 1.25) / 1.9, 0.12, 1) * (1 - go) * clear(j + picks.count) * (1 - seg(w, item.leaving, item.leaving + 0.5))
                var named = 0.0
                if let word = item.word {
                    o *= lit(word.kind)
                    if let p, p.days != nil {
                        o *= word.held && past ? 1 - seg(day, 0.1 + Double(j % 7) * 0.06, 0.35 + Double(j % 7) * 0.06)
                            : p.near ? 1 - seg(day, 0.3 + Double(j % 9) * 0.07, 0.55 + Double(j % 9) * 0.07) : mix(1, 0.45, day)
                    }
                    o *= mix(1, 0.5, item.held)
                    let lag = Double(j % 11) * 0.05
                    named = smooth(seg(w - namedAt, lag, 0.45 + lag))
                } else { o *= mix(1, 0.6, namedAt < 0 ? 0 : seg(w, namedAt, namedAt + 0.6)) * (1 - day) }
                if o <= 0.004 { continue }
                frame.words.append(.init(name: item.word?.name ?? "", kind: item.word?.kind, held: item.word?.held == true, x: q.x, y: q.y, width: item.width, scale: item.size, opacity: o,
                                         z: q.z * 40 + 50, label: named, dot: 1 - item.held, mark: Self.spring(item.held, 0.6, 8)))
            }
        }
        frame.leave = ready ? nil : waited > Self.longWait ? "本次准备时间较长，可离开此页面，完成后将通知你" : "可离开此页面，准备完成后将通知你"
        guard let p else { return frame }

        // 面试官的气泡：考点转到前面就进去，写成题再一起出来
        let gulp = eatenAt.reduce(0) { $0 + ($1 < .infinity ? sin(seg(w, $1 + 0.4, $1 + 0.82) * .pi) : 0) }
        let rise = Self.spring(seg(t, p.write + 0.1, p.write + 0.85), 0.66, 10), leave = seg(t, p.out - 0.25, p.out + 0.2)
        let grow = mix(0.8, 1.08, smooth(seg(t, p.eat + 0.3, p.eat + Double(max(0, picks.count - 1)) * MockPrep.gap + 0.6)))
        let shown = t > p.write + 0.1 ? 1 - smooth(seg(leave, 0.55, 1)) : 0
        if shown > 0.004 {
            let size = rise * grow * (1 + 0.13 * sin(leave * .pi * 0.9))
            frame.bubble = .init(opacity: shown, sx: size * (1 + gulp * 0.05), sy: size * (1 - gulp * 0.035), dots: (0..<3).map { -15 * max(0, sin(w * 7.5 - Double($0) * 0.8)) })
        }

        for (i, pick) in picks.enumerated() {
            let q = pick.at, hot = pick.hot, r = ringAt(i), point = p.picks[i]
            let open = t < p.list + 1.4 ? clear(i) : 1
            let enter = p.list + 0.05 + Double((i * 3) % picks.count) * 0.035, g = smooth(seg(t, enter, enter + 1.25))
            let eat = Self.inOut(seg(w, eatenAt[i], eatenAt[i] + 0.6))
            var x = mix(q.x, r.x, g), y = mix(q.y, r.y, g)
            var s = mix(q.s * (1 + 0.24 * hot), r.s, g) * (1 + 0.09 * sin(seg(t, p.landAt[i], p.landAt[i] + 0.4) * .pi))
            var o = smooth(seg(w, pick.born, pick.born + 0.5)) * q.o * mix(mix(Self.clamp((q.z + 1.25) / 1.9, 0.12, 1) * lit(point.kind), 1, hot) * open, r.o, g)
            var z = mix(q.z * 40 + 50 + (hot > 0.5 ? 60 : 0), r.z * 50 + 100, g)
            if t < p.out {
                if eat > 0 {
                    x = mix(x, Self.cx, eat); y = mix(y, Self.bubbleY, eat); s = mix(s, 0.35, eat)
                    o *= 1 - seg(eat, 0.5, 0.8); z = 170
                }
            } else {
                let start = p.out + Double((i * 5) % 8) * 0.008, k = Self.spring(seg(t, start, start + 1), 0.7, 9)
                x = Self.cx + (r.x - Self.cx) * k; y = Self.bubbleY + (r.y - Self.bubbleY) * k
                s = r.s * mix(0.35, 1, k); o = r.o * smooth(seg(t, start, start + 0.2))
                if voice {
                    let e = Self.inOut(seg(t, p.device - 0.65, p.device + 0.05))
                    x = mix(x, sides?[i] ?? x, e); y = mix(y, Self.tileY, e); s = mix(s, 0.3, e); o *= 1 - seg(e, 0.7, 0.95)
                }
            }
            // 理由：云里写在刚选出的考点下面，圈上只写在转到前面的考点下面
            let front = smooth(seg(r.z, 0.15, 0.6)) * smooth(seg(t, p.list + 1, p.list + 1.5)) * (1 - seg(t, p.write - 0.1, p.write + 0.15))
            if front > 0.004 { frame.whys.append(.init(text: point.why, kind: nil, x: x, y: y + 31 * s, opacity: front, z: z)) }
            let picked = (p.hot[i] < p.list ? smooth(seg(t, p.hot[i] + 0.3, p.hot[i] + 0.7)) : 0) * (1 - seg(t, p.list - 0.1, p.list + 0.1)) * open
            if picked > 0.004 { frame.whys.append(.init(text: point.why, kind: point.kind, x: q.x, y: q.y + 31 * s, opacity: picked, z: 130)) }
            if o <= 0.004 { continue }
            let checked = p.out + 0.42 + Double(i) * 0.055
            frame.chips.append(.init(name: point.name, kind: point.kind, from: pick.from, x: x, y: y, width: pick.width, scale: s, opacity: o, z: z, spread: Self.spring(hot, 0.7, 8),
                                     tint: smooth(Self.clamp(hot * 3)), ok: Self.spring(seg(t, checked, checked + 0.5), 0.55, 11)))
        }
        if voice { frame.tile = Self.spring(seg(t, p.device - 0.35, p.device + 0.45), 0.68, 10) }
        return frame
    }
}
