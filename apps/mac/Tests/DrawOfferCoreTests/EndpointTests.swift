import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ source: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8)) }

/// 固定返回一份内容，并记下收到的请求。
private actor FixedAPI: APIClient {
    let answer: JSONValue
    private(set) var sent: [String] = []
    init(_ source: String) throws { answer = try json(source) }
    func careerRequest(path: String, method: String, query: [String: String], body: JSONValue?) async throws -> JSONValue {
        sent.append(method + " " + path); return answer
    }
    func currentUser() async throws -> User? { nil }
    func listResumes() async throws -> [ResumeSummary] { [] }
    func listResumeTemplates() async throws -> [ResumeTemplate] { [] }
    func signOut() async throws {}
}

// MARK: 路由表

@Test func routeTableMatchesTemplatesAndPrefersLiterals() {
    #expect(DesktopRoutes.all.count > 200)
    #expect(DesktopRoutes.match(path: "/api/job-pool/summary", method: "GET")?.template == "/api/job-pool/summary")
    #expect(DesktopRoutes.match(path: "/api/job-pool/34", method: "GET")?.template == "/api/job-pool/{id}")
    #expect(DesktopRoutes.match(path: "/api/agent/sessions/s1/messages/12:switch", method: "POST") != nil)
    for path in ["/api/job-pool/034", "/api/job-pool/0", "/api/job-pool/３４", "/api/job-pool//34", "/api/job-pool/34/", "/api/job-pool/34?x=1", "/api/../admin", "api/job-pool/34", ""] {
        #expect(DesktopRoutes.match(path: path, method: "GET") == nil, "\(path)")
    }
    #expect(DesktopRoutes.match(path: "/api/job-pool/summary", method: "DELETE") == nil)
}

@Test func streamingRoutesNeedTheirOwnMethods() {
    for (path, method) in [("/api/agent/sessions/s1/messages", "POST"), ("/api/agent/sessions/s1/messages/3:edit", "POST"),
                           ("/api/agent/sessions/s1/compact", "POST"), ("/api/agent/runs/r1/events", "GET"), ("/api/events", "GET")] {
        #expect(DesktopRoutes.match(path: path, method: method) != nil, "\(path)")
        #expect(DesktopRoutes.streams(path: path, method: method), "\(path)")
        #expect(!DesktopRoutes.allowed(path: path, method: method), "\(path)")
    }
    #expect(DesktopRoutes.allowed(path: "/api/agent/suggestions", method: "GET"))
}

/// 后端已经删掉的接口不能再回到表里。
@Test func removedRoutesStayOut() {
    for (path, method) in [("/api/job-applications/1/archive", "POST"), ("/api/job-applications/1/restore", "POST"), ("/api/resumes/1/review:layout", "POST"),
                           ("/api/resumes/1/section-review:rewrite", "POST"), ("/api/resumes/1/editor-chat", "GET")] {
        #expect(DesktopRoutes.match(path: path, method: method) == nil, "\(method) \(path)")
    }
    #expect(DesktopRoutes.unknownQuery(path: "/api/job-applications", method: "GET", query: ["scope", "lifecycle_status", "limit"]) == ["scope"])
    #expect(DesktopRoutes.unknownQuery(path: "/api/interview-sessions", method: "GET", query: ["include_archived"]) == ["include_archived"])
}

private func check<T>(_ endpoint: Endpoint<T>, _ expected: String, query: [String: String] = [:]) {
    #expect(endpoint.method + " " + endpoint.path == expected)
    #expect(endpoint.query == query, "\(expected)")
    #expect(DesktopRoutes.allowed(path: endpoint.path, method: endpoint.method), "\(expected)")
    #expect(DesktopRoutes.unknownQuery(path: endpoint.path, method: endpoint.method, query: endpoint.query.keys).isEmpty, "\(expected)")
}

/// 每个带类型的接口：路径、方法和查询参数后端都认识。
@Test func endpointsExistOnTheBackend() {
    check(JobPoolAPI.summary(), "GET /api/job-pool/summary")
    check(JobPoolAPI.matchScores(["1", "2"]), "GET /api/job-pool/match-scores", query: ["id": JobPool.multi(["1", "2"])])
    check(JobPoolAPI.match("7"), "GET /api/job-pool/7/match")
    check(JobPoolAPI.similar("7", limit: 4), "GET /api/job-pool/7/similar", query: ["limit": "4"])

    var filters = NoteFilters()
    filters.direction = "后端"; filters.company = "虚构科技"; filters.rounds = [.first]; filters.employment = [.campus]
    filters.since = .quarter; filters.source = .mock; filters.hasFollowUp = true; filters.keyword = " 缓存 "
    let all = ["direction": "后端", "company": "虚构科技", "round": "round_1", "employment": "campus", "since": "3m", "source": "mock", "has_follow_up": "true", "q": "缓存"]
    check(InterviewNotesAPI.feed(filters, sort: .likes, cursor: "c"), "GET /api/interview-notes", query: all.merging(["sort": "likes", "cursor": "c"]) { $1 })
    check(InterviewNotesAPI.feed(), "GET /api/interview-notes")
    check(InterviewNotesAPI.feed(sort: .latest), "GET /api/interview-notes", query: ["sort": "latest"])
    check(InterviewNotesAPI.companies(filters), "GET /api/interview-notes/companies", query: all.filter { $0.key != "company" })
    check(InterviewNotesAPI.detail("9"), "GET /api/interview-notes/9")
    check(InterviewNotesAPI.like("9", on: true), "PUT /api/interview-notes/9/like")
    check(InterviewNotesAPI.like("9", on: false), "DELETE /api/interview-notes/9/like")
    check(InterviewNotesAPI.favorite("9", on: true), "PUT /api/interview-notes/9/favorite")
    check(InterviewNotesAPI.favorite("9", on: false), "DELETE /api/interview-notes/9/favorite")
    check(InterviewNotesAPI.favorites(cursor: "c"), "GET /api/interview-notes/favorites", query: ["cursor": "c"])
    check(InterviewNotesAPI.mine(.pending), "GET /api/interview-notes/mine", query: ["status": "pending"])
    check(InterviewNotesAPI.draft(.interview, id: "3"), "GET /api/interview-notes/draft", query: ["source_type": "interview", "source_id": "3"])
    check(InterviewNotesAPI.submit(.interview, id: "3", agreed: true), "POST /api/interview-notes")
    check(InterviewNotesAPI.withdraw("9"), "POST /api/interview-notes/9/withdraw")

    check(BillingAPI.plans(), "GET /api/billing/plans")
    check(BillingAPI.order("DO20301005ABCDEF"), "GET /api/billing/orders/DO20301005ABCDEF")
    check(BillingAPI.ledger(direction: .use, cursor: "c"), "GET /api/billing/ledger", query: ["direction": "use", "cursor": "c", "limit": "20"])
    check(BillingAPI.inviteCode(), "GET /api/billing/invite-code")
    check(BillingAPI.inviteRewards(), "GET /api/billing/invite-rewards", query: ["limit": "20"])
    check(BillingAPI.promoter(), "GET /api/billing/promoter")

    check(HomeAPI.nudge(), "GET /api/xiaohui/home/nudge")
    check(HomeAPI.openNudge("5"), "POST /api/xiaohui/home/nudges/5/open")
    check(HomeAPI.suggestions(), "GET /api/agent/suggestions")
    check(HomeAPI.suggestions(wait: true), "GET /api/agent/suggestions", query: ["wait": "true"])
    check(HomeAPI.mockHook(topic: "缓存一致性"), "GET /api/mock-interviews/home-hook",
          query: ["topic": "缓存一致性"])
    check(ProfileAPI.jobReadiness(), "GET /api/account/career-profile/job-readiness")
    check(LibraryAPI.datasets(), "GET /api/datasets")
    check(LibraryAPI.dataset("7"), "GET /api/datasets/7")
    check(LibraryAPI.rename("7", name: "笔记"), "PATCH /api/datasets/7")
    check(LibraryAPI.move(["7", "8"], to: "3"), "POST /api/datasets/move-batch")
    check(LibraryAPI.delete("7"), "DELETE /api/datasets/7")
    check(LibraryAPI.retry(DatasetRecord(.object(["id": .string("7")]))), "POST /api/datasets/7/retry")
    check(LibraryAPI.retry(DatasetRecord(.object(["id": .string("7"), "asset_kind": .string("audio")]))), "POST /api/datasets/7/transcribe")
    check(LibraryAPI.attach("7", to: "5"), "POST /api/interview-sessions/5/assets/attach")
    check(LibraryAPI.detach("7", from: "5"), "DELETE /api/interview-sessions/5/assets/7")
    check(LibraryAPI.folders(), "GET /api/datasets/folders")
    check(LibraryAPI.createFolder(name: "笔记", color: .green), "POST /api/datasets/folders")
    check(LibraryAPI.updateFolder("3", color: .red), "PATCH /api/datasets/folders/3")
    check(LibraryAPI.deleteFolder("3"), "DELETE /api/datasets/folders/3", query: ["confirm_contents": "true"])
    check(LibraryAPI.jobArchives(), "GET /api/datasets/job-archives")
    check(LibraryAPI.updateJobArchive("12", color: .blue), "PUT /api/datasets/job-archives/12")
    check(ResumesAPI.saveThumbnail("4", lockVersion: 2, jpeg: Data([0xFF, 0xD8])), "PUT /api/resumes/4/thumbnail")
    check(AssistantAPI.attach(uploadID: "u", to: "s1", key: "k"), "POST /api/agent/sessions/s1/attachments/from-upload")
}

@Test func endpointBodiesCarryOnlyWhatChanged() {
    #expect(LibraryAPI.updateFolder("3", name: "笔记").body == .object(["name": .string("笔记")]))
    #expect(LibraryAPI.updateJobArchive("12", hidden: true).body == .object(["hidden": .bool(true)]))
    #expect(InterviewNotesAPI.submit(.mock, id: "3", agreed: false).body == .object(["source_type": .string("mock"), "source_id": .string("3"), "agreed": .bool(false)]))
    #expect(HomeAPI.nudge().body == nil)
    let attach = AssistantAPI.attach(uploadID: "u", to: "s1", key: "k").body
    #expect(attach == .object(["upload_id": .string("u"), "__idempotency_key": .string("k")]))
    #expect(ResumesAPI.saveThumbnail("4", lockVersion: 2, jpeg: Data([0xFF, 0xD8])).body?.text("data_url") == "data:image/jpeg;base64,/9g=")
}

// MARK: 解码（全部虚构数据）

@Test func jobPoolResponsesDecode() async throws {
    let summary = try await FixedAPI(#"{"company_count":12,"open_count":340,"today_new":5,"later_field":1}"#).send(JobPoolAPI.summary())
    #expect(summary == PoolSummary(companyCount: 12, openCount: 340, todayNew: 5))
    let scores = try await FixedAPI(#"{"scores":{"11":82.4,"12":null}}"#).send(JobPoolAPI.matchScores(["11", "12", "13"]))
    #expect(scores.score("11") == 82 && scores.score("12") == nil && scores.score("13") == nil)
    let similar = try await FixedAPI(#"""
    {"basis":"brand_new_basis","items":[{"id":"21","company":{"id":"3","name":"虚构科技","logo_url":null},"title":"后端开发","category":null,"recruitment_channel":"campus",
     "employment_type":"full_time","salary_text":null,"locations":{"cities":["杭州"]},"availability_status":"active","published_at":null,"deadline":"2030-10-05","education":null,
     "new_at":null,"source_url":"https://jobs.example.test/21","joined_application_id":null,"department":null,"summary":null}]}
    """#).send(JobPoolAPI.similar("7"))
    // 后端以后加的新取值落到 unknown，不让整页失败
    #expect(similar.basis == .unknown)
    #expect(similar.items.first?.employmentType == .fullTime && similar.items.first?.locations.cities == ["杭州"])
}

@Test func interviewNoteResponsesDecode() async throws {
    let card = #""id":"9","title":"虚构科技 后端一面","company_name":"虚构科技","logo_url":null,"job_title":"后端开发","round_label":"一面","source_type":"system","question_count":3,"follow_up_count":2,"interview_date":"2030-10-05","like_count":4"#
    let feed = try await FixedAPI("{\"items\":[{\(card)}],\"next_cursor\":null,\"directions\":[{\"name\":\"后端\",\"count\":3}],\"total\":1,\"favorite_count\":0,\"mine_count\":2}").send(InterviewNotesAPI.feed())
    #expect(feed.items.first?.sourceType == .system && feed.directions.first?.count == 3 && feed.mineCount == 2)
    let detail = try await FixedAPI("{\(card),\"liked\":true,\"favorited\":false,\"is_mine\":false,\"status\":\"published\",\"result_text\":null,\"job\":null," +
        "\"content\":{\"version\":1,\"questions\":[{\"text\":\"缓存和数据库怎么保持一致？\",\"follow_ups\":[\"删缓存失败呢？\"],\"answer\":\"先更新库再删缓存。\",\"follow_up_answers\":[null],\"answer_kind\":\"answer\",\"follow_up_answer_kinds\":[null]}]}}").send(InterviewNotesAPI.detail("9"))
    #expect(detail.card.id == "9" && detail.liked && detail.status == .published && detail.job == nil)
    #expect(detail.content.questions.first?.followUps == ["删缓存失败呢？"] && detail.content.questions.first?.answerKind == .answer)
    let mine = try await FixedAPI("{\"items\":[{\(card),\"status\":\"taken_down\",\"submitted_at\":\"2030-10-06T02:00:00Z\",\"result_text\":\"虚构说明\"}],\"next_cursor\":\"n\",\"counts\":{\"all\":1,\"published\":0}}").send(InterviewNotesAPI.mine())
    #expect(mine.items.first?.status == .takenDown && mine.count(.all) == 1 && mine.count(.rejected) == 0)
    #expect(InterviewNotesAPI.errorMessage(APIError.server(status: 409, code: "INTERVIEW_NOTE_EXISTS"), fallback: "x") == "这场面试已经投稿过了。")
}

@Test func homeResponsesDecode() async throws {
    #expect(try await FixedAPI(#"{"nudge":null}"#).send(HomeAPI.nudge()) == nil)
    let nudge = try await FixedAPI(#"{"nudge":{"id":"5","topic":"缓存","sentence":"上次卡在缓存一致性。","opening":"接着聊聊？"}}"#).send(HomeAPI.nudge())
    #expect(nudge?.sentence == "上次卡在缓存一致性。")
    let readiness = try await FixedAPI(#"{"ready":false,"missing":[{"key":"target_role","label":"目标岗位"}]}"#).send(ProfileAPI.jobReadiness())
    #expect(!readiness.ready && readiness.missing.map(\.key) == ["target_role"])
    let archives = try await FixedAPI(#"{"archives":[{"application_id":"12","name":"","color":"blue","hidden":false,"updated_at":"2030-10-05T00:00:00Z"}]}"#).send(LibraryAPI.jobArchives())
    #expect(archives.first?.id == "12" && archives.first?.color == .blue)
}

/// 以数据为键的字典（岗位键带下划线）不能被 snake_case 转换改名；`[日期, 状态]` 两项数组按位置取。
@Test func homeMapKeepsDataKeysAndPairs() throws {
    let map = try json(#"""
    {"start":{"date":"2030-09-01","kind":"resume"},"today":"2030-10-05","techs":[{"key":"redis","name":"Redis","status":"weak","on_resume":true}],
     "topics":[{"key":"cache_sync","name":"缓存一致性","tech":"redis","area":null,"status":"partial","importance":0.8,"points":[],"history":[["2030-09-20","weak"],["2030-10-01","partial"]],"required_by":["job_1_a"]}],
     "experiences":[],"jobs":[],"sessions":[],"resume":null,"predictions":{"job_1_a":[{"topic":"cache_sync","probability":0.6}]}}
    """#).decoded(HomeMap.self)
    #expect(map.predictions["job_1_a"]?.first?.topic == "cache_sync")
    #expect(map.topics.first?.history.map(\.status) == [.weak, .partial] && map.topics.first?.history.first?.date == "2030-09-20")
    #expect(map.techs.first?.onResume == true)
}

@Test func billingResponsesDecode() async throws {
    let ledger = try await FixedAPI(#"{"items":[],"nextCursor":null,"month":{"used":"12.5","gained":"100"}}"#).send(BillingAPI.ledger())
    #expect(ledger.month?.used == "12.5")
    let order = try await FixedAPI(#"{"ticket":"t","status":"done","text":"已到账","order":null}"#).send(BillingAPI.order("DO20301005ABCDEF"))
    #expect(order.status == .done && order.order == nil)
}

@Test func mismatchedResponseIsInvalidNotACrash() async throws {
    let api = try FixedAPI(#"{"company_count":"many"}"#)
    await #expect(throws: APIError.invalidResponse) { try await api.send(JobPoolAPI.summary()) }
    #expect(await api.sent == ["GET /api/job-pool/summary"])
}
