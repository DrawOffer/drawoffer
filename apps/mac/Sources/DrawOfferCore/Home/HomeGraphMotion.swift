import Foundation

/// 首页图谱的手感，照抄 Web `home/map/stage.ts` 的静止模式：位置用弹簧追目标，按层依次从上级长出；
/// 拖动越拉越紧（最远 90），松手弹回，下级跟着歪一点；平时不晃，停稳后对齐整点，小字不发虚。
/// 时间由调用方给（秒），这里不碰时钟；`settled` 为真时可以停掉每帧刷新。
public struct HomeGraphMotion: Sendable {
    public struct Body: Sendable {
        public let id: String
        public let parent: String?
        public let hop: Int
        /// 半宽半高
        public var half: HomeGraphPlacement.Point
        var target: HomeGraphPlacement.Point
        var at: HomeGraphPlacement.Point
        var speed = HomeGraphPlacement.Point(x: 0, y: 0)
        var pull = HomeGraphPlacement.Point(x: 0, y: 0)
        var pullSpeed = HomeGraphPlacement.Point(x: 0, y: 0)
        var due: Double
        /// 长出来的程度 0…1（不透明度，也决定大小 0.8…1）
        public fileprivate(set) var shown: Double
        /// 画在哪（中心）、多大
        public fileprivate(set) var view: HomeGraphPlacement.Point
        public var scale: Double { 0.8 + 0.2 * shown }
    }

    public static let dragLimit = 90.0
    public private(set) var bodies: [Body] = []
    public private(set) var settled = true
    private var dragged: String?

    public init() {}

    /// 新的一组位置：已经在画面上的弹过去，新出现的从上级当前位置长出来。`still`（减少动态效果）时直接就位。
    public mutating func commit(_ items: [HomeGraphPlacement.Item], at places: [String: HomeGraphPlacement.Point], now: Double, still: Bool) {
        let old = Dictionary(bodies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard let center = items.first.flatMap({ places[$0.id] }) else { bodies = []; settled = true; return }
        dragged = nil
        bodies = items.compactMap { item in
            guard let target = places[item.id] else { return nil }
            let half = HomeGraphPlacement.Point(x: item.width / 2, y: item.height / 2)
            let turn = (atan2(target.y - center.y, target.x - center.x) + .pi) / (2 * .pi), hop = Double(min(item.hop, 3))
            if still { return Body(id: item.id, parent: item.parent, hop: item.hop, half: half, target: target, at: target, due: 0, shown: 1, view: target) }
            if var body = old[item.id], body.parent == item.parent, body.shown >= 0.05 {
                body.half = half; body.target = target; body.due = now + hop * 0.07 + turn * 0.09
                return body
            }
            let from = item.parent.flatMap { old[$0] }.flatMap { $0.shown > 0.3 ? $0.at : nil } ?? old[items[0].id]?.at ?? center
            return Body(id: item.id, parent: item.parent, hop: item.hop, half: half, target: target, at: from, due: now + hop * 0.11 + turn * 0.12, shown: 0, view: from)
        }
        settled = still
        place()
    }

    public mutating func step(to now: Double, by elapsed: Double) {
        guard !settled else { return }
        let dt = min(0.05, max(0, elapsed))
        var quiet = dragged == nil
        for i in bodies.indices {
            if now >= bodies[i].due {
                bodies[i].speed.x += (120 * (bodies[i].target.x - bodies[i].at.x) - 15 * bodies[i].speed.x) * dt
                bodies[i].speed.y += (120 * (bodies[i].target.y - bodies[i].at.y) - 15 * bodies[i].speed.y) * dt
                bodies[i].at.x += bodies[i].speed.x * dt; bodies[i].at.y += bodies[i].speed.y * dt
                bodies[i].shown += (1 - bodies[i].shown) * (1 - exp(-dt * 5))
            }
            if bodies[i].id != dragged {
                bodies[i].pullSpeed.x += (-130 * bodies[i].pull.x - 13 * bodies[i].pullSpeed.x) * dt
                bodies[i].pullSpeed.y += (-130 * bodies[i].pull.y - 13 * bodies[i].pullSpeed.y) * dt
                bodies[i].pull.x += bodies[i].pullSpeed.x * dt; bodies[i].pull.y += bodies[i].pullSpeed.y * dt
            }
            let b = bodies[i]
            let rest = max(abs(b.target.x - b.at.x), abs(b.target.y - b.at.y), abs(b.pull.x), abs(b.pull.y))
            let speed = max(abs(b.speed.x), abs(b.speed.y), abs(b.pullSpeed.x), abs(b.pullSpeed.y))
            if now < b.due || rest > 0.05 || speed > 0.5 || b.shown < 0.998 { quiet = false }
        }
        if quiet {
            let none = HomeGraphPlacement.Point(x: 0, y: 0)
            for i in bodies.indices { bodies[i].at = bodies[i].target; bodies[i].speed = none; bodies[i].pull = none; bodies[i].pullSpeed = none; bodies[i].shown = 1 }
            settled = true
        }
        place()
    }

    /// 拖动：`x`、`y` 是指针移动的距离。
    public mutating func drag(_ id: String, x: Double, y: Double) {
        guard let i = bodies.firstIndex(where: { $0.id == id }) else { return }
        let length = hypot(x, y)
        let k = length == 0 ? 0 : Self.dragLimit * (1 - exp(-length / Self.dragLimit)) / length
        dragged = id; settled = false
        bodies[i].pull = .init(x: x * k, y: y * k); bodies[i].pullSpeed = .init(x: 0, y: 0)
        place()
    }

    /// 松手（包括拖动被打断）：交给弹簧弹回。
    public mutating func release() { dragged = nil }

    /// 一条线两头各停在文字框边上（最多到线段的 48%）。
    public static func edge(from a: Body, to b: Body) -> (HomeGraphPlacement.Point, HomeGraphPlacement.Point) {
        func stop(_ from: Body, _ to: Body) -> HomeGraphPlacement.Point {
            let dx = to.view.x - from.view.x, dy = to.view.y - from.view.y
            let t = min(from.half.x * from.scale / abs(dx == 0 ? 1e-6 : dx), from.half.y * from.scale / abs(dy == 0 ? 1e-6 : dy), 0.48)
            return .init(x: from.view.x + dx * t, y: from.view.y + dy * t)
        }
        return (stop(a, b), stop(b, a))
    }

    private mutating func place() {
        let index = Dictionary(bodies.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in bodies.indices {
            // 上级歪六成、再上一级歪三成
            var lean = HomeGraphPlacement.Point(x: 0, y: 0)
            if let up = bodies[i].parent.flatMap({ index[$0] }) {
                lean.x += bodies[up].pull.x * 0.6; lean.y += bodies[up].pull.y * 0.6
                if let top = bodies[up].parent.flatMap({ index[$0] }) { lean.x += bodies[top].pull.x * 0.3; lean.y += bodies[top].pull.y * 0.3 }
            }
            bodies[i].view = .init(x: bodies[i].at.x + bodies[i].pull.x + lean.x, y: bodies[i].at.y + bodies[i].pull.y + lean.y)
        }
    }
}
