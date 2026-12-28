import Foundation
import Testing
@testable import DrawOfferCore

private func raw(_ source: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(source.utf8))
}

private let utc: Calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!; return calendar }()

private func app(_ id: String, _ fields: String) throws -> CareerApplication {
    CareerApplication(try raw("{\"id\":\"\(id)\",\"status\":\"active\",\"offer_status\":\"none\",\(fields)}"))
}
private func pending(_ id: String) throws -> CareerApplication { try app(id, #""phase":"pending","current_stage_type":"screening","created_at":"2030-01-02T03:04:00Z""#) }
private func stage(_ id: String, _ type: String, _ label: String, _ more: String = "") throws -> CareerApplication {
    try app(id, #""phase":"applied","current_stage_type":"\#(type)","current_stage_label":"\#(label)""# + (more.isEmpty ? "" : "," + more))
}

@Test func progressLabelFollowsWebProjection() throws {
    let now = CareerApplication.date("2030-01-05T08:00:00Z")!, later = CareerApplication.date("2030-01-05T12:00:00Z")!
    let today = try raw(#"{"status":"active","phase":"applied","current_stage":{"id":"1","stage_type":"interview","stage_label":"技术二面"},"current_stage_type":"interview","stage_state":"scheduled","next_session_start_at":"2030-01-05T10:00:00Z","next_session_end_at":"2030-01-05T11:00:00Z"}"#)
    #expect(CareerBoard.progressLabel(today, completed: false, now: now) == "技术二面 · 2 小时后")
    #expect(CareerBoard.progressLabel(today, completed: false, now: later) == "技术二面 · 等待结果")
    #expect(CareerBoard.progressLabel(today, completed: true, now: later) == "技术二面 · 已完成")
    let rejected = try raw(#"{"status":"rejected","lifecycle_status":"terminated","termination_reason":"company_rejected","current_stage":{"stage_type":"interview","stage_label":"一面"}}"#)
    #expect(CareerBoard.progressLabel(rejected, completed: false, now: now) == "一面 · 未通过")
}

/// 卡片底部那一行，日期按北京时间。
@Test func cardScheduleShowsTheTimeThatMattersNext() throws {
    let now = CareerApplication.date("2030-01-05T08:00:00Z")!
    func line(_ item: CareerApplication, completed: Bool = false) -> [String] {
        let value = CareerBoard.cardSchedule(item.raw, completed: completed, now: now)
        return [value.text, value.relative ?? "", "\(value.tone)"]
    }
    #expect(line(try pending("1")) == ["01-02 加入", "还没投递", "muted"])
    #expect(line(try stage("1", "screening", "筛选中", #""applied_at":"2030-01-01T08:00:00Z""#)) == ["01-01 投递", "等了 4 天", "muted"])
    #expect(line(try stage("1", "written_test", "笔试", #""next_session_end_at":"2030-01-06T04:00:00Z""#)) == ["01-06 12:00 前", "还有 20 小时", "near"])
    #expect(line(try stage("1", "assessment", "测评")) == ["还没记测评时间", "", "muted"])
    #expect(line(try stage("1", "interview", "一面", #""next_session_mode":"video","next_session_start_at":"2030-01-07T06:00:00Z","next_session_end_at":"2030-01-07T07:00:00Z""#)) == ["01-07 周一 14:00 · 线上", "2 天后", "normal"])
    #expect(line(try stage("1", "interview", "一面", #""next_session_start_at":"2030-01-05T07:30:00Z","next_session_end_at":"2030-01-05T08:30:00Z""#)) == ["今天 15:30", "进行中", "near"])
    #expect(line(try stage("1", "interview", "二面", #""stage_state":"awaiting_schedule""#)) == ["还没约时间", "", "muted"])
    let ended = CareerApplication(try raw(#"{"id":"1","status":"rejected","current_stage_type":"interview","terminated_at":"2030-01-03T08:00:00Z"}"#))
    #expect(line(ended) == ["未通过 01-03", "", "ended"])
}

@Test func boardColumnsSplitInterviewRoundsAndKeepUserOrder() throws {
    let items = [try stage("1", "interview", "二面"), try stage("2", "interview", "一面"), try pending("3"), try stage("4", "interview", "终面")]
    let columns = CareerBoard.columns(items)
    #expect(columns.map(\.label) == ["待投递", "筛选中", "测评", "笔试", "一面", "二面", "终面", "Offer", "已结束"])
    #expect(CareerBoard.columns([]).map(\.label) == ["待投递", "筛选中", "测评", "笔试", "面试中", "Offer", "已结束"])
    let moved = CareerBoard.moving("offer", to: "pending", after: false, in: columns.map(\.id))
    #expect(CareerBoard.arranged(columns, order: moved).first?.id == "offer")
    // 后来才出现的列插回默认的前一列后面
    #expect(CareerBoard.arranged(columns, order: moved.filter { $0 != "interview:二面" }).map(\.label) == ["Offer", "待投递", "筛选中", "测评", "笔试", "一面", "二面", "终面", "已结束"])
}

@Test func boardDropOnlyMovesForward() throws {
    let first = try stage("1", "interview", "一面"), waiting = try pending("2"), offer = try stage("3", "offer", "Offer"), screening = try stage("4", "screening", "筛选中")
    let second = try stage("5", "interview", "二面")
    let columns = CareerBoard.columns([first, waiting, offer, screening, second])
    func drop(_ item: CareerApplication, _ label: String) -> CareerDrop { CareerBoard.drop(item, on: columns.first { $0.label == label }!, columns: columns) }
    #expect(drop(waiting, "一面") == .apply(stage: "interview", label: "一面"))
    #expect(drop(waiting, "Offer") == .blocked("先记录投递，再记录 Offer。"))
    #expect(drop(screening, "笔试") == .advance(stage: "written_test", label: "笔试"))
    #expect(drop(first, "测评") == .blocked("当前已经在面试中，不能退回测评。"))
    #expect(drop(first, "笔试") == .advance(stage: "written_test", label: "笔试"))
    #expect(drop(first, "二面") == .advance(stage: "interview", label: "二面"))
    #expect(drop(second, "一面") == .blocked("不能拖回当前或更早的面试阶段。"))
    #expect(drop(offer, "笔试") == .blocked("该求职流程已经进入 Offer 阶段，只能拖到「已结束」。"))
    #expect(drop(offer, "已结束") == .terminate)
}

@Test func boardSortsAndSummarizes() throws {
    let a = try stage("10", "interview", "一面", #""created_at":"2030-01-01T00:00:00Z","updated_at":"2030-01-03T00:00:00Z","next_session_start_at":"2030-01-04T00:00:00Z""#)
    let b = try stage("2", "screening", "筛选中", #""created_at":"2030-01-01T00:00:00Z","updated_at":"2030-01-05T00:00:00Z""#)
    #expect(CareerBoard.sorted([a, b], by: .recentUpdated).map(\.id) == ["2", "10"])
    #expect(CareerBoard.sorted([b, a], by: .upcoming).map(\.id) == ["10", "2"])
    #expect(CareerBoard.sorted([a, b], by: .earliestAdded).map(\.id) == ["2", "10"])
    let funnel = CareerFunnel([a, b, try pending("3")])
    #expect(funnel.applied == 2 && funnel.interviewRate == "50%" && funnel.offerRate == "0%")
    #expect(CareerFunnel([]).interviewRate == nil)
}

@Test func acceptedOfferStaysInOfferColumn() throws {
    let accepted = CareerApplication(try raw(#"{"id":"1","status":"closed","current_stage_type":"offer","offer_status":"accepted"}"#))
    #expect(accepted.column == "offer" && CareerBoard.columnID(accepted.raw) == "offer")
    #expect(!accepted.movable)
}

@Test func duplicateJobErrorReadsTheExistingRecord() throws {
    let body = try raw(#"{"error":"JD_SOURCE_DUPLICATE","duplicate":{"existing":{"id":"7","job_title":"后端开发工程师","lock_version":3}}}"#)
    let found = try #require(JobDuplicateError(body: body))
    #expect(found.jobID == "7" && found.title == "后端开发工程师" && found.lockVersion == 3)
    #expect(JobDuplicateError(body: try raw(#"{"error":"INVALID_JOB_DESCRIPTION"}"#)) == nil)
}

@Test func relativeDayMatchesListCopy() {
    let now = CareerApplication.date("2030-01-05T08:00:00Z")!
    #expect(CareerBoard.relativeDay("2030-01-05T07:05:00Z", now: now, calendar: utc) == "今天 07:05")
    #expect(CareerBoard.relativeDay("2030-01-04T07:05:00Z", now: now, calendar: utc) == "昨天 07:05")
    #expect(CareerBoard.relativeDay("2029-12-24T07:05:00Z", now: now, calendar: utc) == "12月24日")
}
