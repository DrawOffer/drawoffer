import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ source: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8)) }
private func at(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

private let application = #"""
{"id":"7","status":"active","lifecycle_status":"active","phase":"applied","stage_state":"scheduled",
 "offer_status":"none","company_name_snapshot":"示例科技","job_title_snapshot":"后端工程师",
 "applied_at":"2030-09-28T02:00:00Z","applied_channel":"官网","resume_title_snapshot":"后端简历","created_at":"2030-09-27T02:00:00Z","updated_at":"2030-10-05T02:00:00Z",
 "current_stage":{"id":"13","stage_type":"interview","stage_label":"一面"},
 "stages":[
  {"id":"11","sequence_no":1,"stage_type":"screening","stage_label":"筛选中","stage_result":"passed","entered_at":"2030-09-28T02:00:00Z","completed_at":"2030-09-30T02:00:00Z"},
  {"id":"12","sequence_no":2,"stage_type":"written_test","stage_label":"笔试","stage_result":"passed","entered_at":"2030-09-30T02:00:00Z","completed_at":"2030-10-05T02:00:00Z"},
  {"id":"13","sequence_no":3,"stage_type":"interview","stage_label":"一面","stage_result":"pending","current_marker":1,"entered_at":"2030-10-05T02:00:00Z"}]}
"""#
private let sessions = #"""
[{"id":"31","application_id":"7","application_stage_id":"13","status":"scheduled","stage_type":"interview","stage_label":"一面","round_no":1,
  "start_at":"2030-10-08T06:00:00Z","end_at":"2030-10-08T07:00:00Z","mode":"video","schedule_kind":"fixed_slot"},
 {"id":"30","application_id":"7","application_stage_id":"12","status":"completed","stage_type":"written_test","stage_label":"笔试",
  "start_at":"2030-10-04T12:10:00Z","end_at":"2030-10-04T13:25:00Z","mode":"other","schedule_kind":"fixed_slot"}]
"""#

private func scene(_ now: Date, sessions list: String = sessions, importing: CareerScene.ImportStep? = nil, _ edit: (inout [String: JSONValue]) -> Void = { _ in }) throws -> (CareerScene, CareerDeck) {
    var app = try json(application)
    if case .object(var object) = app { edit(&object); app = .object(object) }
    let deck = CareerDeck(application: app, sessions: try json(list).items, now: now)
    return (.build(application: app, deck: deck, station: deck.now, viewing: false, now: now, detail: nil, importing: importing), deck)
}

@Test func sceneBeforeInterviewOffersMockAndCopiesLink() throws {
    let linked = sessions.replacingOccurrences(of: #""mode":"video","schedule_kind""#, with: #""mode":"video","meeting_url":"https://meet.example.com/1","schedule_kind""#)
    let (scene, deck) = try scene(at("2030-10-06T02:00:00Z"), sessions: linked)
    #expect(scene.kind == .interview && scene.lead == "一面，")
    #expect(scene.buttons.map(\.label) == ["模拟一面", "复制会议链接"] && scene.buttons.map(\.dark) == [true, false])
    #expect(scene.meta.last == "视频面试" && scene.pose == .climb(0.5))
    #expect(scene.studyRound(deck) == .early)
    #expect(CareerScene.stops(deck).map(\.label) == ["投递", "筛选", "笔试", "一面"])
}

@Test func placeKeepsReservedCharactersInMapSearch() throws {
    let place = try #require(CareerRound.placeOf(try json(#"{"mode":"onsite","location":"A&B 大厦+3 层"}"#)))
    #expect(place.url?.absoluteString.contains("A%26B") == true && place.url?.absoluteString.contains("%2B3") == true)
}

@Test func sceneOnInterviewDayEntersTheMeeting() throws {
    let linked = sessions.replacingOccurrences(of: #""mode":"video","schedule_kind""#, with: #""mode":"video","meeting_url":"https://meet.example.com/1","schedule_kind""#)
    let (scene, _) = try scene(at("2030-10-08T03:00:00Z"), sessions: linked)
    #expect(scene.kind == .interviewDay && scene.buttons.map(\.action) == [.enter, .copyPlace])
    let (running, _) = try DrawOfferCoreTests.scene(at("2030-10-08T06:30:00Z"))
    #expect(running.title == "一面，正在进行" && running.buttons.isEmpty)
}

@Test func sceneAfterInterviewFollowsTheRecord() throws {
    let after = at("2030-10-09T02:00:00Z")
    let (empty, _) = try scene(after)
    #expect(empty.title == "一面已结束，等待通知" && empty.buttons.map(\.label) == ["导入录音"] && empty.phase == CareerScene.Phase.none)
    let (uploading, _) = try scene(after, importing: .uploading)
    #expect(uploading.title == "一面已结束，正在上传" && uploading.buttons.isEmpty)
    func with(_ extra: String) -> String { sessions.replacingOccurrences(of: #""round_no":1,"#, with: #""round_no":1,"# + extra) }
    let record = #""questions_markdown":"面试官：讲讲订单服务\n\n我：按领域拆","#
    #expect(try scene(after, sessions: with(record)).0.buttons.map(\.label) == ["生成一面复盘", "查看面试记录"])
    #expect(try scene(after, sessions: with(record + #""review_status":"generating","#)).0.title == "一面已结束，正在复盘")
    let failed = try scene(after, sessions: with(record + #""review_status":"failed","#)).0
    #expect(failed.title == "一面复盘未生成" && failed.buttons.map(\.label) == ["重新复盘", "查看面试记录"])
}

@Test func scenePendingScreeningAndEnded() throws {
    let now = at("2030-10-03T02:00:00Z")
    let pending = try json(#"{"id":"1","status":"active","lifecycle_status":"active","phase":"pending","offer_status":"none","created_at":"2030-10-01T02:00:00Z","stages":[]}"#)
    let deck = CareerDeck(application: pending, sessions: [], now: now)
    let first = CareerScene.build(application: pending, deck: deck, station: deck.now, viewing: false, now: now, detail: nil)
    #expect(first.kind == .pending && first.title == "岗位已保存，等待投递" && first.buttons.map(\.action) == [.recordApplied] && first.pose == .climb(0.1))

    let (ended, _) = try scene(now, sessions: "[]") {
        $0["lifecycle_status"] = .string("terminated"); $0["status"] = .string("withdrawn"); $0["termination_reason"] = .string("withdrawn")
    }
    #expect(ended.kind == .ended && ended.buttons.isEmpty && ended.pose == .down)
}

@Test func sceneFormalOfferAsksForAnAnswer() throws {
    let offer = #"{"id":"14","sequence_no":4,"stage_type":"offer","stage_label":"Offer","stage_result":"pending","current_marker":1,"entered_at":"2030-10-12T02:00:00Z"}"#
    let now = at("2030-10-14T02:00:00Z")
    let (scene, _) = try scene(now, sessions: "[]") { object in
        object["stages"] = .array((object["stages"]?.items ?? []).map { stage in
            guard case .object(var fields) = stage else { return stage }
            fields["current_marker"] = .null; return .object(fields)
        } + [try! json(offer)])
        object["current_stage"] = try! json(offer); object["offer_status"] = .string("pending"); object["stage_state"] = .string("negotiating")
        object["offer_received_on"] = .string("2030-10-12"); object["offer_reply_due_on"] = .string("2030-10-20"); object["offer_salary"] = .string("30000")
    }
    #expect(scene.kind == .offer && scene.pose == .summit && scene.mark.hasSuffix("前") && scene.tail == "答复")
    #expect(scene.buttons.map(\.action) == [.acceptOffer, .declineOffer])
}

@Test func scenePastRoundGoesBackToNow() throws {
    let now = at("2030-10-06T02:00:00Z")
    let app = try json(application)
    let deck = CareerDeck(application: app, sessions: try json(sessions).items, now: now)
    let written = try #require(deck.stations.first { $0.kind == .written })
    let past = CareerScene.build(application: app, deck: deck, station: written, viewing: true, now: now, detail: nil)
    #expect(past.kind == .pastRound && past.title == "笔试，已通过")
    #expect(past.buttons.map(\.label) == ["记录笔试题", "返回一面"])
    // 山上的人还在现在这一站
    #expect(past.pose == .climb(0.5) && past.studyRound(deck) == nil)
}

@Test func sceneColumnsFillFromJobAndDelivery() throws {
    let (scene, _) = try scene(at("2030-10-06T02:00:00Z"))
    #expect(scene.columns([.missed, .weak, .notes, .asked]) == [.missed, .weak, .notes, .asked])
    #expect(scene.columns([.asked, .notes, .weak, .job]) == [.asked, .notes, .weak])
    // 首栏是要求的原文时，旁边放考点，不再放岗位描述
    #expect(scene.columns([.requirements, .skills, .job]) == [.requirements, .skills, .delivery])
    #expect(scene.columns([.job]) == [.job, .delivery])
    #expect(scene.columns([]) == [.delivery])
}

@Test func sceneBankButtonOnlyWithoutAnotherMainButton() throws {
    let written = sessions.replacingOccurrences(of: #""status":"completed","stage_type":"written_test""#, with: #""status":"scheduled","stage_type":"written_test""#)
    let now = at("2030-10-02T02:00:00Z")
    let app = try json(application)
    let deck = CareerDeck(application: app, sessions: try json(written).items, now: now)
    let station = try #require(deck.stations.first { $0.kind == .written })
    let scene = CareerScene.build(application: app, deck: deck, station: station, viewing: false, now: now, detail: nil)
    #expect(scene.kind == .written && scene.buttons(bank: "示例科技").first?.label == "查看示例科技笔试题")
    #expect(scene.buttons(bank: nil) == scene.buttons)
    #expect(scene.columns([.companyExam, .otherExams, .skills]) == [.companyExam, .otherExams, .skills])
}
