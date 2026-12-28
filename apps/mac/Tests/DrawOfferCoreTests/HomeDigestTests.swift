import Foundation
import Testing
@testable import DrawOfferCore

// 全部虚构数据。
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
 "jobs":[],"more_jobs":0,"last":null,"followups":[],
 "board":{"scale":"daily","current":"tech:redis","headline":{"of":"tech","strong":"Java","weak":"Redis","state":"weak"},
  "next":{"kind":"interview","application_id":"7","company":"星澜示例","round":"二面","date":"2026-12-15","time":"14:00","days":3,"point":null,"tech":"Redis","note":""},
  "stacks":[{"key":"tech:redis","kind":"tech","name":"Redis","status":"weak","say":{"sentence":"先补 Redis 持久化。","opening":"从 AOF 讲起。"},
    "points":[{"key":"persist","name":"Redis 持久化（RDB/AOF）","label":"持久化","status":"weak"},{"key":"cluster","name":"Redis 集群","label":"集群","status":"none"}],
    "rings":[{"key":"persist","label":"持久化","status":"weak","slot":"left","reason":"session","note":"上一场没答好","job":null,"leaves":[]},{"key":"cluster","label":"集群","status":"none","slot":"top","reason":"none","note":"还没有练过","job":null,"leaves":[]}],
    "practice":[{"key":"persist","name":"Redis 持久化（RDB/AOF）","label":"持久化","status":"weak"}]},
   {"key":"tech:java","kind":"tech","name":"Java","status":"held","points":[],"rings":[],"practice":[],"say":{"sentence":"","opening":""}},
   {"key":"tech:mysql","kind":"tech","name":"MySQL","status":"partial","points":[],"rings":[],"practice":[],"say":{"sentence":"","opening":""}}]}}
"""#

private func digest(_ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> HomeDigest {
    guard case .object(var fields) = try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8)) else { throw APIError.invalidResponse }
    change(&fields)
    return try JSONValue.object(fields).decoded(HomeDigest.self)
}

@Test func boardSwapsThePickedStackWithTheCurrentOne() throws {
    let board = try #require(try digest().board)
    #expect(board.order(picked: board.current).map(\.name) == ["Redis", "Java", "MySQL"])
    #expect(board.order(picked: "tech:mysql").map(\.name) == ["MySQL", "Java", "Redis"])
    #expect(board.order(picked: "没有这一摞").map(\.name) == ["Redis", "Java", "MySQL"])
    // 有图标的三种理由之外都是掌握情况，画蜡笔底色
    #expect(board.stacks[0].rings.map(\.reason) == [.session, .unknown])
    #expect(HomeNudge(stack: board.stacks[0]).stack == "tech:redis")
}

@Test func boardTextFollowsTheWeb() throws {
    let digest = try digest(), board = try #require(digest.board), next = try #require(board.next)
    let title = HomeBoardText.title(board.headline)
    #expect(title.first == "Java 基础扎实，" && title.head == "Redis " && title.tail == "是当前短板" && title.size == 36)
    #expect(HomeBoardText.note(next) == "3 天后 14:00，先补 Redis")
    #expect(HomeBoardText.basis(digest.basis) == "基于 5 场面试、2 份简历、3 个在投岗位")
    #expect([0, 1, 2, 5].map(HomeBoardText.day) == ["今天", "明天", "后天", "5 天后"])
    let date = try #require(HomeBoardText.calendar("2026-12-15"))
    #expect(date.month == 12 && date.day == 15 && date.week == "周二" && HomeBoardText.calendar("坏日期") == nil)
    // 两边都是中文时不留空格
    #expect(HomeBoardText.tidy("消息队列 是当前短板") == "消息队列是当前短板" && HomeBoardText.tidy("先补 Redis") == "先补 Redis")
    let plan = HomeBoardText.plan(board.stacks[0].points)
    #expect(plan.items.map(\.label) == ["Redis 持久化（RDB/AOF）", "Redis 集群"] && plan.items.map(\.basis) == ["retest", "required"])
}

@Test func topicsKeepTheShortNameAndPickWhatCanBeCircled() {
    let topic = HomeTopic(title: "示例问答", fullTitle: "示例问答 - 智能客服平台")
    #expect(topic.name == "示例问答" && topic.aliases == ["示例问答"])
    #expect(HomeTopic.mentioned("讲讲示例问答的检索", in: [topic]) == 0 && HomeTopic.mentioned("自我介绍", in: [topic]) == nil)
    // 先挑露出来的，按纸上的先后；太靠下、挨得太近的往后放；不够两段用圈不到的补
    #expect(HomeTopic.pick(count: 3, found: [500, nil, 300]) == [2, 0])
    #expect(HomeTopic.pick(count: 3, found: [700, 300, 310]) == [1, 0])
    #expect(HomeTopic.pick(count: 2, found: []) == [0, 1] && HomeTopic.pick(count: 0, found: []) == [])
}

@Test func firstStepsAgainWhenThereIsNothingToDraw() throws {
    func graph(_ conclusions: Bool) throws -> HomeGraph {
        guard case .object(var fields) = try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8)) else { throw APIError.invalidResponse }
        fields["board"] = .null
        return HomeGraph(json: .object(["resume": .object(["id": .string("r"), "title": .string("t")]), "has_conclusions": .bool(conclusions), "digest": .object(fields)]))
    }
    #expect(HomeStage.pick(graph: try graph(true), mocks: nil, reportSeen: true, guideOn: false) == .firstSteps(.again))
    #expect(HomeStage.pick(graph: try graph(false), mocks: nil, reportSeen: true, guideOn: false) == .firstSteps(.start))
}

@Test func resumeSkillsMatchWholeWords() {
    #expect(ResumeReading.skills("熟悉 Java、Redis 和 Vuex").map(\.word) == ["Java", "Redis", "Vuex"])
    #expect(ResumeReading.skills("excel at teamwork").isEmpty && ResumeReading.skills("专业技能").isEmpty)
}

@Test func technologyIcons() {
    #expect(HomeDigestGraph.icon("tech:spring-boot") == "spring" && HomeDigestGraph.icon("kafka") == "apachekafka" && HomeDigestGraph.icon("dubbo") == nil)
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

@Test func graphOpensTheNodeOnlyWhenItIsThere() throws {
    let graph = HomeGraph(json: try JSONDecoder().decode(JSONValue.self, from: Data(#"{"resume":{"id":"r","title":"t"},"graph":{"nodes":[{"key":"redis","kind":"technology","name":"Redis"}],"edges":[]}}"#.utf8)))
    #expect(HomeDigestGraph.focus("redis", in: graph.nodes) == "redis" && HomeDigestGraph.focus("g1", in: graph.nodes) == nil && HomeDigestGraph.focus(nil, in: graph.nodes) == nil)
    // 接口没给 digest 时不崩，由界面画空状态
    #expect(graph.digest == nil && HomeStage.pick(graph: graph, mocks: nil, reportSeen: true, guideOn: true) == .daily)
}
