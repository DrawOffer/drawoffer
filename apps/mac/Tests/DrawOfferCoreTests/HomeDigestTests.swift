import Foundation
import Testing
@testable import DrawOfferCore

// 全部虚构数据，和 Web `DigestHome.test.tsx` 同一套。
private let source = #"""
{"stage":"daily","today":"2026-12-12","basis":{"interviews":5,"resumes":2,"jobs":3},"focus_reason":"short",
 "focus":{"key":"g1","name":"G1 的回收过程","status":"weak","asked":3,"reached":0,"required_by":["星澜示例 · 后端开发","云帆示例 · 后端开发"],"tech":"JVM","reason":"short",
  "note":"混合回收怎么挑区域还讲不清。",
  "deadline":{"session":{"key":"session:real:9","kind":"real","source_id":"9","name":"二面","date":"2026-12-15","company":"星澜示例","title":"后端开发"},"days":3},
  "evidence":{"question":"讲讲 G1 的回收过程？","ref":"77","result":"missed","depth":1,"target":3,"errors":["没讲到混合回收阶段"],"session":{"key":"session:mock:m2","kind":"mock","source_id":"m2","name":"模拟面试","date":"2026-12-09","company":null,"title":null}}},
 "next":[{"key":"persist","name":"Redis 持久化","status":"weak","asked":1,"reached":0,"required_by":["云帆示例 · 后端开发"],"tech":"Redis","deadline":null,"evidence":null}],
 "mastery":{"totals":{"held":2,"partial":0,"weak":2,"none":1},"more_rows":0,"rows":[{"key":"redis","kind":"tech","name":"Redis","hidden":9,"total":11,"answered":2,"required":2,
  "points":[{"key":"penetrate","name":"缓存穿透","status":"held","asked":2,"reached":1,"required_by":[]}],
  "next":{"key":"session:real:9","kind":"real","source_id":"9","name":"二面","date":"2026-12-15","company":"星澜示例","title":"后端开发","days":3}}]},
 "graph":{"techs":[{"key":"jvm","name":"JVM","hidden":1},{"key":"redis","name":"Redis","hidden":9}],"hidden_techs":1,"hidden_points":20,
  "points":[{"key":"g1","name":"G1 的回收过程","status":"weak","asked":3,"reached":0,"required_by":[],"tech":"jvm","fresh":false,"adjacent":false},
   {"key":"cms","name":"一个名字特别长的知识点","status":"none","asked":0,"reached":0,"required_by":[],"tech":"jvm","fresh":false,"adjacent":true},
   {"key":"penetrate","name":"缓存穿透","status":"held","asked":2,"reached":2,"required_by":[],"tech":"redis","fresh":true,"adjacent":false}]},
 "likely":{"job":{"key":"app:1","company":"星澜示例","title":"后端开发"},"session":{"key":"session:real:9","kind":"real","source_id":"9","name":"二面","date":"2026-12-15","company":"星澜示例","title":"后端开发","days":3},
  "points":[{"key":"cluster","name":"Redis 集群","status":"none","asked":0,"reached":0,"required_by":["星澜示例 · 后端开发"],"tech":"Redis","probability":0.8}]},
 "jobs":[],"more_jobs":0,"last":null,"followups":[]}
"""#

private func digest(_ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> HomeDigest {
    guard case .object(var fields) = try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8)) else { throw APIError.invalidResponse }
    change(&fields)
    return try JSONValue.object(fields).decoded(HomeDigest.self)
}

private func focus(_ over: [String: JSONValue]) -> (inout [String: JSONValue]) -> Void {
    { fields in if case .object(var focus)? = fields["focus"] { focus.merge(over) { $1 }; fields["focus"] = .object(focus) } }
}

@Test func digestTextFollowsTheWeb() throws {
    let digest = try digest(), card = try #require(digest.focus)
    #expect(HomeDigestText.greeting(digest) == "距星澜示例二面还有 3 天，「JVM」尚未达标")
    #expect(HomeDigestText.basis(digest.basis) == "基于 5 场面试、2 份简历、3 个在投岗位")
    #expect(HomeDigestText.eyebrow(card) == "当前优先补强 · 距星澜示例二面 3 天")
    #expect(HomeDigestText.summary(digest) == "混合回收怎么挑区域还讲不清。")
    #expect(HomeDigestText.source(try #require(card.evidence)) == "模拟面试 · 12月9日 · 没讲到混合回收阶段")
    #expect(HomeDigestText.focusFoot(card) == "考察 3 次，均未达标。星澜示例、云帆示例的岗位要求 JVM。")
    #expect(HomeDigestText.cardStatus(digest.next[0]) == "考察 1 次，未掌握")
    #expect(HomeDigestText.required(digest.next[0].requiredBy) == "云帆示例的岗位要求" && HomeDigestText.required([]) == nil)
    #expect(HomeDigestText.graphHint(digest) == "5 个知识点 · 3 个技术")
    let likely = try #require(digest.likely)
    #expect(HomeDigestText.likelyTitle(likely) == "下一场面试可能考察" && HomeDigestText.likelyTitle(nil) == "在投岗位可能考察")
    #expect(HomeDigestText.likelyWhere(likely) == "星澜示例 · 后端开发 · 二面 12月15日")
    #expect(HomeDigestText.likelyWhy(likely.points[0]) == "未练习 · 岗位要求 Redis")
    #expect([0.6, 0.59, 0.3, 0.29].map(HomeDigestText.chance) == ["可能性高", "可能性中", "可能性中", "可能性低"])
    #expect(HomeDigestText.rowNote(digest.mastery.rows[0]) == "2 个在投岗位要求 · 星澜示例二面 12月15日")
    #expect(HomeDigestText.tip(digest.mastery.rows[0].points[0]) == "已掌握 · 考察 2 次，达标 1 次")
    #expect(HomeDigestText.monthDay("坏日期") == nil && HomeDigestText.monthDay(nil) == nil)
}

@Test func digestTextWhenThingsAreMissing() throws {
    // 没有近期面试：开头是「，要往左收半个字
    let plain = HomeDigestText.greeting(try digest(focus(["deadline": .null])))
    #expect(plain == "「JVM」尚未达标，建议优先补强" && HomeDigestText.quoted(plain))
    // 总结还没写好：整段不出现，不退回去贴题目原文
    #expect(HomeDigestText.summary(try digest(focus(["note": .null]))) == nil)
    let fresh = try digest(focus(["deadline": .null, "evidence": .null, "note": .null, "asked": .number(0), "status": .string("none"), "reason": .string("unpractised")]))
    #expect(HomeDigestText.greeting(fresh) == "「JVM」尚未练习，建议先练一次")
    #expect(HomeDigestText.summary(fresh) == "在投岗位要求这一项，目前还没有练习记录。")
    #expect(HomeDigestText.focusFoot(try #require(fresh.focus)) == "未练习。星澜示例、云帆示例的岗位要求 JVM。")
    let held = try digest { $0["focus"] = .null; $0["focus_reason"] = .string("all_held") }
    #expect(HomeDigestText.greeting(held) == "已考察的知识点均已掌握" && HomeDigestText.summary(held) == "继续练习可以考察更多知识点。")
    #expect(HomeDigestText.eyebrow(nil) == "当前优先补强")
    let empty = try digest { $0["focus"] = .null; $0["focus_reason"] = .string("no_data"); $0["basis"] = .object(["interviews": .number(0), "resumes": .number(0), "jobs": .number(0)]) }
    #expect(HomeDigestText.greeting(empty) == "暂无可判断的知识点" && HomeDigestText.basis(empty.basis) == nil)
}

@Test func doodlesStayStableAndNeverRepeat() {
    func pick(_ cards: [(String, String?)]) -> [String] { HomeDoodle.pick(cards.map { (name: $0.0, tech: $0.1) }) }
    // 期望值由 Web `pickDoodles` 实际跑出
    #expect(pick([("G1 的回收过程", "JVM"), ("Redis 持久化", "Redis"), ("线程池参数", "Java 并发")]) == ["t:jvm", "t:redis", "a:jvm"])
    #expect(pick([("缓存穿透", "Redis"), ("缓存击穿", "Redis"), ("缓存雪崩", "Redis")]) == ["t:redis", "a:redis", "g:0"])
    #expect(pick([("行为面试 STAR", nil), ("自我介绍", nil), ("高并发限流", nil)]) == ["g:3", "g:1", "t:design"])
    // 英文整词挨着汉字也要认得出
    #expect(HomeDoodle.kind(of: "MQ选型") == "mq" && HomeDoodle.kind(of: "Go语言") == "lang" && HomeDoodle.kind(of: "Google") == nil)
    #expect(HomeDoodle.named("t:jvm")?.strokes.count == 6 && HomeDoodle.named("g:9") == nil)
}

@Test func digestLayoutFollowsTheCSS() {
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }
    // 和 Web 在同样内容区宽度下量到的尺寸一致
    let desk = HomeDigestLayout(width: 1199)
    #expect(near(desk.gutter, 47.96) && near(desk.left, 571.66) && near(desk.right, 491.42) && near(desk.graphHeight, 408.96) && desk.cardColumns == 2 && !desk.single)
    let wide = HomeDigestLayout(width: 1660)
    #expect(wide.gutter == 130 && near(wide.body, 1400) && near(wide.right, 628.66) && near(wide.graphHeight, 523.17))
    // 右栏最小 447，左栏让；纸片叠成一列
    let tight = HomeDigestLayout(width: 960)
    #expect(tight.right == 447 && near(tight.left, 396.2) && tight.cardColumns == 1)
    let narrow = HomeDigestLayout(width: 800)
    #expect(narrow.single && narrow.gutter == 32 && narrow.left == 736 && narrow.right == 736 && narrow.graphHeight == 372 && narrow.cardColumns == 2)
    #expect(HomeDigestLayout(width: 900).single && !HomeDigestLayout(width: 901).single)
}

@Test func digestGraphNodesCarryLabels() throws {
    let graph = HomeDigestGraph(try #require(try digest().graph), name: "周行")
    #expect(graph.nodes.map(\.id) == ["me", "jvm", "redis", "g1", "cms", "penetrate"])
    #expect(graph.nodes[0].more == 1 && graph.nodes[0].parent == nil && graph.nodes[2].more == 9)
    let g1 = graph.nodes[3], cms = graph.nodes[4], held = graph.nodes[5]
    #expect(g1.label == "考察 3 次" && g1.tone == .red && g1.strong && g1.parent == "jvm")
    #expect(cms.name == "一个名字特别长的…" && cms.label == "可接着练" && cms.dashed)
    #expect(held.label == "新掌握" && held.tone == .green)
    #expect(HomeDigestGraph.icon("tech:spring-boot") == "spring" && HomeDigestGraph.icon("kafka") == "apachekafka" && HomeDigestGraph.icon("dubbo") == nil)
}

private let sizes: [(String, String?, Double, Double)] = [
    ("me", nil, 125, 50), ("java", "me", 90, 34), ("redis", "me", 108, 34), ("mysql", "me", 116, 34), ("spring-boot", "me", 110, 34), ("kafka", "me", 105, 34),
    ("g1", "java", 189, 26), ("cms", "java", 171, 26), ("iso", "mysql", 154, 26), ("backlog", "kafka", 141, 26), ("penetrate", "redis", 141, 26),
]
private func items(_ ids: [String]? = nil) -> [HomeGraphPlacement.Item] {
    sizes.filter { ids?.contains($0.0) ?? true }.map { id, parent, width, height in
        .init(id: id, parent: parent, hop: parent == nil ? 0 : parent == "me" ? 1 : 2, rank: parent == "me" ? 0 : 3, width: width, height: height)
    }
}

/// 期望坐标由 Web `map/layout.ts` 原代码用同样的输入跑出来。
@Test func graphPlacementMatchesTheWeb() {
    let cases: [([String]?, Double, Double, [String: (Double, Double)])] = [
        (nil, 491, 409, ["me": (245.5, 204.5), "java": (269.994, 93.656), "redis": (394.203, 197.920), "mysql": (231.498, 309.633), "spring-boot": (94.964, 249.247), "kafka": (89.839, 182.820),
                         "g1": (170.127, 33), "cms": (381.5, 43.442), "iso": (151.393, 376), "backlog": (94.5, 85.286), "penetrate": (396.5, 303.977)]),
        (nil, 768, 372, ["me": (384, 186), "java": (407.151, 90.114), "redis": (590.172, 171.299), "spring-boot": (226.721, 262.153), "g1": (316.614, 33), "penetrate": (673.5, 278.632)]),
        (["me", "java", "redis", "mysql", "g1", "cms", "iso"], 447, 372, ["java": (268.988, 89.426), "redis": (369, 178.794), "mysql": (236.091, 294.235), "g1": (117.039, 104.612), "cms": (183.393, 33)]),
        (["me", "java", "redis", "g1", "penetrate"], 447, 372, ["java": (358.724, 242.826), "redis": (87.189, 215.733), "g1": (327.477, 339), "penetrate": (94.5, 118.421)]),
        (["me", "java", "g1", "cms"], 447, 372, ["java": (155.945, 111.574), "g1": (118.5, 255.56), "cms": (283.201, 33)]),
    ]
    for (ids, width, height, expected) in cases {
        let placed = HomeGraphPlacement.place(items(ids), width: width, height: height)
        for (id, spot) in expected {
            let got = placed[id]!
            #expect(abs(got.x - spot.0) < 0.01 && abs(got.y - spot.1) < 0.01, "\(ids?.count ?? 11) 个节点 \(id)：\(got) ≠ \(spot)")
        }
    }
    #expect(HomeGraphPlacement.place(items(["me"]), width: 400, height: 300) == ["me": .init(x: 200, y: 150)])
    #expect(HomeGraphPlacement.place([], width: 400, height: 300).isEmpty)
}

@Test func graphMotionGrowsPullsBackAndStops() {
    let all = items(), places = HomeGraphPlacement.place(all, width: 491, height: 409)
    var motion = HomeGraphMotion()
    motion.commit(all, at: places, now: 0, still: false)
    #expect(!motion.settled && motion.bodies.allSatisfy { $0.shown == 0 })
    var now = 0.0
    func run(_ seconds: Double) { let end = now + seconds; while now < end { now += 1.0 / 60; motion.step(to: now, by: 1.0 / 60) } }
    func view(_ id: String) -> HomeGraphPlacement.Point { motion.bodies.first { $0.id == id }!.view }
    run(4)
    #expect(motion.settled && view("java") == places["java"]! && motion.bodies.allSatisfy { $0.shown == 1 })
    // 拖得再远也不超过 90，下级跟着歪六成；松手弹回原位
    motion.drag("java", x: 1000, y: 0)
    #expect(!motion.settled && view("java").x - places["java"]!.x > 80 && view("java").x - places["java"]!.x <= 90)
    #expect(abs((view("g1").x - places["g1"]!.x) - 0.6 * (view("java").x - places["java"]!.x)) < 0.001)
    run(1)
    #expect(!motion.settled)
    motion.release(); run(4)
    #expect(motion.settled && view("java") == places["java"]!)
    // 减少动态效果：直接就位
    var still = HomeGraphMotion()
    still.commit(all, at: places, now: 0, still: true)
    #expect(still.settled && still.bodies.allSatisfy { $0.shown == 1 && $0.view == places[$0.id]! })
}

@Test func graphOpensTheNodeOnlyWhenItIsThere() throws {
    let graph = HomeGraph(json: try JSONDecoder().decode(JSONValue.self, from: Data(#"{"resume":{"id":"r","title":"t"},"graph":{"nodes":[{"key":"redis","kind":"technology","name":"Redis"}],"edges":[]}}"#.utf8)))
    #expect(HomeDigestGraph.focus("redis", in: graph.nodes) == "redis" && HomeDigestGraph.focus("g1", in: graph.nodes) == nil && HomeDigestGraph.focus(nil, in: graph.nodes) == nil)
    // 接口没给 digest 时不崩，由界面画空状态
    #expect(graph.digest == nil && HomeStage.pick(graph: graph, mocks: nil, reportSeen: true, guideOn: true) == .daily)
}
