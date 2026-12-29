import AppKit
import DrawOfferCore
import SwiftUI

/// 新建排期：从日历上双击或拖出时间段时带着时间，从页头按钮新建时没有。
private struct ScheduleCreate: Identifiable {
    let id = UUID()
    var start: Date?
    var end: Date?
}

/// 08 · 面试日程（Figma `5:20`；Web `InterviewCenterPage` 的 `ScheduleView`）：月 / 周两种日历占满整页，页头右侧是月 | 周、「‹ 日期 ›」和「新建排期」。
/// 单击一场打开详情；双击或按住空白时间拖动新建；拖动卡片改期，拖上下边缘改起止，15 分钟一档，松手直接保存。
struct InterviewScheduleView: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @State private var anchor = Date()
    @State private var mode = "week"
    @State private var interviews: [ScheduledInterview] = []
    @State private var applications: [CareerApplication] = []
    @State private var creating: ScheduleCreate?
    /// 正在拖出、或新建弹窗开着的那一段：日历上画一块「新面试」。
    @State private var draft: (start: Date, end: Date)?
    @State private var notice: NoticeToastItem?
    @State private var detail: ScheduledInterview?
    @State private var record: CareerApplication?
    @State private var recordAction: JobAction?
    @State private var refresh = UUID()
    @State private var loading = false
    /// 正在保存拖动的改期：存完之前不接受下一次拖动。
    @State private var moving = false
    /// 已经读到过哪个账号的日程：只有首次加载才画骨架，之后刷新保留现有日历（Web `loading && !hasLoadedData`）。
    @State private var loadedAccount: String?
    @State private var failure: String?
    @State private var datePicker = false
    @State private var overflow: Date?
    @State private var showAllWindows = false
    @State private var pageGutter: CGFloat = 32
    private let calendar = Beijing.calendar
    /// 周视图每小时 64 高；时间刻度居中压在整点线上，网格顶部留 6。
    private static let hourHeight: CGFloat = 64
    private static let gridInset: CGFloat = 6
    private static let gutter: CGFloat = 55
    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var week: Date { ScheduleCalendar.weekStart(anchor) }
    private var month: Date { calendar.dateInterval(of: .month, for: anchor)!.start }
    private func plus(_ date: Date, _ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }
    private func format(_ date: Date, _ pattern: String) -> String { ScheduleInk.format(date, pattern) }
    private func at(_ day: Date, minute: Int) -> Date { calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)! }
    private var heading: String { SchedulePage.title(month: mode == "month", anchor: anchor) }
    /// 首次加载、还没有任何日程数据。
    private var firstLoad: Bool { !account.isEmpty && loading && loadedAccount != account }
    /// 从来没有安排过面试：不画日历（Web `blank`）。
    private var blank: Bool { loadedAccount == account && interviews.isEmpty && failure == nil }

    var body: some View {
        Group {
            if let record {
                CareerApplicationDetailView(application: record, api: session.api, others: applications, reload: refresh, back: { self.record = nil; refresh = UUID() }, perform: { kind, app in
                    recordAction = JobAction(kind: kind, application: app,
                        stage: kind == "apply" ? "screening" : kind == "schedule-current" ? app.stage : CareerStage.nextStages(app).first(where: { $0 == "interview" }) ?? CareerStage.nextStages(app).first ?? "screening",
                        label: kind == "stage" ? JobsBoardView.roundLabel((app.raw["current_round_no"]?.integer ?? 0) + 1) : app.stageLabel,
                        round: kind == "schedule-current" ? app.raw["current_round_no"]?.integer : nil)
                }).id(record.id)
            } else {
                page
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: account + refresh.uuidString) { await load() }
        .onChange(of: account) { _, _ in
            interviews = []; applications = []; loadedAccount = nil; creating = nil; overflow = nil; detail = nil; record = nil
        }
        .onChange(of: creating == nil) { _, closed in if closed { draft = nil } }
        .overlay(alignment: .top) { NoticeToast(item: $notice).padding(.top, 20) }
        .centeredSheet(item: $creating) { value in
            let options = applications.map(\.raw).filter(SchedulePage.canAddStage)
            if let first = options.first {
                // 时间带入与投递看板同一个弹窗，先选投递
                CareerAdvanceSheet(application: first, api: session.api, applicationOptions: options, initialStart: value.start, initialEnd: value.end,
                                   close: { creating = nil },
                                   completed: { message in creating = nil; refresh = UUID(); if let message { notice = .partial(message) } })
            } else {
                ScheduleEmptyDialog(kind: SchedulePage.empty(applications.map(\.raw)) ?? .noJobs, close: { creating = nil },
                                    go: { section in creating = nil; router?.jump(.section(section)) })
            }
        }
        .centeredSheet(item: $detail) { item in detailSheet(item) }
        .centeredSheet(item: $recordAction) { item in
            // 详情页的动作与投递看板走同一套弹窗：记录投递、推进流程，其余仍是 CareerForm
            if let app = item.application, item.kind == "apply" {
                CareerRecordAppliedSheet(application: app.raw, api: session.api, initialStage: item.stage, initialLabel: item.label,
                                         close: { recordAction = nil },
                                         completed: { message in recordAction = nil; refresh = UUID(); if let message { notice = .partial(message) } })
            } else if let app = item.application, ["advance", "advance-offer"].contains(item.kind) {
                CareerAdvanceSheet(application: app.raw, api: session.api, initialKind: item.kind == "advance-offer" ? .offer : nil,
                                   close: { recordAction = nil },
                                   completed: { message in recordAction = nil; refresh = UUID(); if let message { notice = .partial(message) } })
            } else if let app = item.application, item.kind == "offer" {
                CareerOfferSheet(application: app.raw, api: session.api, close: { recordAction = nil }, done: { recordAction = nil; refresh = UUID() })
            } else if let app = item.application, item.kind == "delete" {
                CareerDeleteSheet(application: app, api: session.api, close: { recordAction = nil }, done: { recordAction = nil; record = nil; refresh = UUID() })
            } else {
                CareerForm(action: item, api: session.api, completed: { recordAction = nil; refresh = UUID() }, close: { recordAction = nil })
                    .modalFrame(width: 840, height: 780)
            }
        }
    }

    /// 还没结束的准点场次打开就能改；作答窗口、已结束和已取消的是只读详情。
    @ViewBuilder private func detailSheet(_ item: ScheduledInterview) -> some View {
        let model = ScheduleDetail(item: item, canReschedule: item.editable)
        let openRecord = { detail = nil; record = applications.first { $0.id == item.applicationID } }
        let practice = { detail = nil; router?.jump(.mockFor(application: item.applicationID)) }
        if model.editsInPlace {
            CareerScheduleSheet(target: .edit(item.raw), application: applications.first { $0.id == item.applicationID }?.raw,
                                detail: .init(askInterviewer: !model.isExam && !model.isTest && !model.isAI, enterLabel: model.enterLabel,
                                              openRecord: openRecord, practice: model.canPractice ? practice : nil),
                                api: session.api, close: { detail = nil },
                                saved: { message in detail = nil; refresh = UUID(); if let message { notice = .partial(message) } })
        } else {
            ScheduleDetailDialog(interview: item, canReschedule: item.editable, api: session.api, close: { detail = nil },
                                 changed: { message in detail = nil; refresh = UUID(); if let message { notice = .done(message) } },
                                 openRecord: openRecord, practice: practice)
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            if blank {
                V3PageHead(title: "面试日程") { EmptyView() }
                SceneEmpty(scene: "schedule", title: "还没有面试安排", detail: "约好面试时间后，新建的排期会显示在这里。") {
                    Button("新建排期") { creating = ScheduleCreate() }.buttonStyle(.scene(.dark))
                }
            } else if failure != nil, loadedAccount != account {
                V3PageHead(title: "面试日程") { EmptyView() }
                V3LoadFailed { refresh = UUID() }
            } else {
                head
                if let failure {
                    HStack(spacing: 10) {
                        Text(failure).font(V3.sans(13)).foregroundStyle(V3.red)
                        V3TextLink(title: "重试", chevron: false) { refresh = UUID() }
                    }.padding(.top, 10)
                }
                Group {
                    if firstLoad { V3SkeletonCalendar(label: "正在加载日程…", week: mode == "week") }
                    else if mode == "month" { monthView } else { weekView }
                }
                .frame(minHeight: 280, maxHeight: .infinity, alignment: .top).padding(.top, 16)
                .overlay(alignment: .topLeading) { if (loading || moving) && !firstLoad { ProgressView().controlSize(.small).padding(.top, 22) } }
            }
        }
        .padding(.top, V3PageMetrics.top)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, max(0, pageGutter))
        .onGeometryChange(for: CGFloat.self, of: { V3Page<EmptyView>.gutter(card: $0.size.width) }) { pageGutter = $0 }
        .background { Button("") { if creating == nil && detail == nil { creating = ScheduleCreate() } }.keyboardShortcut("n", modifiers: .command).opacity(0).accessibilityHidden(true) }
    }

    // MARK: 页头

    private var head: some View {
        V3PageHead(title: "面试日程") {
            HStack(spacing: 16) {
                V3Segmented(options: [("month", "月"), ("week", "周")], selection: $mode, segmentWidth: 56, height: 32)
                    .accessibilityElement(children: .contain).accessibilityLabel("日程视图")
                HStack(spacing: 2) {
                    navButton(systemImage: "chevron.left", label: mode == "month" ? "上个月" : "上一周") { shift(-1) }
                    Button { datePicker.toggle() } label: {
                        HStack(spacing: 6) {
                            Text(heading).font(V3.sans(14, weight: .medium)).monospacedDigit().foregroundStyle(V3.txt).lineLimit(1).fixedSize()
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.fnt)
                        }
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(datePicker ? Color(hex: 0xF0F0EC) : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("选择其他日期").accessibilityLabel("\(heading)，选择其他日期")
                    .popover(isPresented: $datePicker, arrowEdge: .bottom) {
                        if mode == "month" {
                            AccountMonthGrid(selected: (calendar.component(.year, from: month), calendar.component(.month, from: month))) { year, picked in
                                anchor = calendar.date(from: DateComponents(year: year, month: picked, day: 1)) ?? anchor; overflow = nil; datePicker = false
                            }
                        } else {
                            ScheduleWeekGrid(selected: week) { day in anchor = day; overflow = nil; datePicker = false }
                        }
                    }
                    navButton(systemImage: "chevron.right", label: mode == "month" ? "下个月" : "下一周") { shift(1) }
                }
                Button("新建排期") { creating = ScheduleCreate() }.buttonStyle(V3ButtonStyle(kind: .dark, height: 32))
            }.titleRowControl()
        }
    }
    private func navButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: systemImage).font(.system(size: 12, weight: .medium)).foregroundStyle(V3.txt).frame(width: 28, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func shift(_ amount: Int) {
        anchor = calendar.date(byAdding: mode == "month" ? .month : .day, value: mode == "month" ? amount : 7 * amount, to: anchor)!
        overflow = nil
    }
    private func create(start: Date, end: Date) {
        draft = (start, end)
        creating = ScheduleCreate(start: start, end: end)
    }
    private func open(_ item: ScheduledInterview) { detail = interviews.first { $0.id == item.id } ?? item }

    // MARK: 拖动改期

    /// 先按已加载的安排判断，撞上了直接提示、不动卡片；最终仍以服务端校验为准（Web `findOccupiedSlot`）。
    private func move(_ item: ScheduledInterview, start: Date, end: Date) {
        let original = interviews.first { $0.id == item.id } ?? item
        guard original.editable, !moving, end > start else { return }
        if original.openWindow, let problem = ScheduleDetail.planProblem(start: start, minutes: Int((end.timeIntervalSince(start) / 60).rounded()), window: original) {
            notice = .attention(problem); return
        }
        if let occupied = ScheduleOverlap.find(interviews, moving: original.id, start: start, end: end) {
            notice = .attention(ScheduleOverlap.describe(occupied)); return
        }
        moving = true
        Task { await save(original, start: start, end: end) }
    }
    private func save(_ item: ScheduledInterview, start: Date, end: Date) async {
        let f = ISO8601DateFormatter(), owner = account
        let keys = item.openWindow ? ("answer_plan_start_at", "answer_plan_end_at") : ("start_at", "end_at")
        let times: [String: JSONValue] = [keys.0: .string(f.string(from: start)), keys.1: .string(f.string(from: end))]
        var body = times
        body["base_lock_version"] = item.raw["lock_version"] ?? .number(1)
        if !item.openWindow { body["timezone"] = .string(Beijing.identifier) }
        // 卡片先落到新位置，没存上时重新读一遍回到原处
        if case .object(let fields) = item.raw, let index = interviews.firstIndex(where: { $0.id == item.id }) {
            interviews[index] = ScheduledInterview(.object(fields.merging(times) { $1 }))
        }
        do {
            _ = try await session.api.careerRequest(path: "/api/interview-sessions/\(item.id)/" + (item.openWindow ? "answer-plan" : "reschedule"),
                                                    method: item.openWindow ? "PUT" : "POST", query: [:], body: .object(body))
            guard owner == account else { return }
            notice = .done("\(item.openWindow ? "已更新作答计划" : "已自动更新")：\(item.company) · \(format(start, "EEE HH:mm"))–\(format(end, "HH:mm"))")
        } catch {
            guard owner == account else { return }
            notice = ScheduleOverlap.message(error).map { .attention($0) } ?? .failed("没有改成功", CareerErrors.message(error))
        }
        moving = false
        refresh = UUID()
    }

    // MARK: 色块

    /// 灰色和没设颜色的按场次分到五种颜色里（Web `monthFallbackColors`），月、周两种视图一致。
    private static func color(_ item: ScheduledInterview) -> ScheduleTint {
        ScheduleTint(rawValue: item.raw.text("calendar_color")) ?? {
            let key = item.applicationID.isEmpty ? item.id : item.applicationID
            return ScheduleTint.allCases[key.unicodeScalars.reduce(0) { $0 + Int($1.value) } % ScheduleTint.allCases.count]
        }()
    }

    // MARK: 月视图

    private static let barTop: CGFloat = 32, barHeight: CGFloat = 24, barStep: CGFloat = 27

    private var monthView: some View {
        let days = ScheduleCalendar.monthDays(anchor)
        let rows = max(1, days.count / 7)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["周一", "周二", "周三", "周四", "周五", "周六", "周日"], id: \.self) { name in
                    Text(name).font(V3.sans(12)).foregroundStyle(ScheduleInk.faint).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.frame(height: 32).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            GeometryReader { viewport in
                let height = max(Self.barTop + Self.barStep * 2 + 4, viewport.size.height / CGFloat(rows))
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { row in monthRow(Array(days[(row * 7)..<(row * 7 + 7)]), width: viewport.size.width / 7, height: height) }
                    }
                }.scrollDisabled(height * CGFloat(rows) <= viewport.size.height + 1).scrollIndicators(.never)
            }
        }
    }
    private func monthRow(_ days: [Date], width: CGFloat, height: CGFloat) -> some View {
        let bars = ScheduleCalendar.monthBars(interviews, weekStart: days[0])
        let capacity = max(1, Int((height - Self.barTop - 2) / Self.barStep))
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                    monthCell(days[column], column: column, bars: bars.filter { ($0.first...$0.last).contains(column) }, capacity: capacity)
                }
            }
            ForEach(bars.filter { $0.lane < capacity }) { bar in
                let title = bar.item.company + " · " + bar.item.label + (bar.window ? "开放" : "")
                ScheduleBlock(tint: Self.color(bar.item), past: bar.item.past(Date()), cancelled: bar.item.cancelled, open: detail?.id == bar.item.id, radius: 5,
                              label: title + "，" + format(bar.item.start, "M月d日 HH:mm"), action: { open(bar.item) }) { ink, faint in
                    HStack(spacing: 6) {
                        Text(title).font(V3.sans(12, weight: .medium)).foregroundStyle(ink).strikethrough(bar.item.cancelled).lineLimit(1)
                        Spacer(minLength: 0)
                        if !bar.window || bar.closes {
                            Text(bar.window ? format(bar.item.end, "d日 HH:mm") + " 截止" : format(bar.item.start, "HH:mm")).font(V3.sans(12)).monospacedDigit().foregroundStyle(faint).lineLimit(1).fixedSize()
                        }
                    }.padding(.horizontal, 8).frame(maxHeight: .infinity)
                }
                .frame(width: max(12, CGFloat(bar.last - bar.first + 1) * width - 7), height: Self.barHeight)
                .modifier(ScheduleDrag(id: bar.window || !bar.item.editable ? nil : bar.item.id))
                .offset(x: CGFloat(bar.first) * width + 4, y: Self.barTop + CGFloat(bar.lane) * Self.barStep)
            }
        }
        .frame(height: height, alignment: .topLeading)
        .overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
    }
    private func monthCell(_ day: Date, column: Int, bars: [ScheduleMonthBar], capacity: Int) -> some View {
        let today = calendar.isDateInToday(day)
        let inside = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let hidden = bars.filter { $0.lane >= capacity }.count
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { anchor = day; mode = "week" } label: {
                    Text("\(calendar.component(.day, from: day))").font(V3.number(13, weight: .medium))
                        .foregroundStyle(today ? .white : inside ? V3.txt : V3.fnt2)
                        .frame(minWidth: 24, minHeight: 24).background(today ? V3.blue : .clear, in: Circle()).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(format(day, "M月d日") + "，查看这一周")
                Spacer(minLength: 0)
                if hidden > 0 {
                    Button("另有 \(hidden) 项") { overflow = day }
                        .buttonStyle(.plain).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 24)
                        .popover(isPresented: Binding(get: { overflow == day }, set: { if !$0 { overflow = nil } })) { overflowList(day, bars) }
                }
            }.padding(.horizontal, 5).padding(.top, 5)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .leading) { if column > 0 { Rectangle().fill(V3.line).frame(width: 1) } }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { let from = at(day, minute: 9 * 60); create(start: from, end: from.addingTimeInterval(3600)) }
        .dropDestination(for: String.self) { ids, _ in
            guard let item = interviews.first(where: { $0.id == ids.first })?.timed, item.editable else { return false }
            let from = at(day, minute: calendar.component(.hour, from: item.start) * 60 + calendar.component(.minute, from: item.start))
            guard from != item.start else { return false }
            move(item, start: from, end: from.addingTimeInterval(item.end.timeIntervalSince(item.start))); return true
        }
    }
    private func overflowList(_ day: Date, _ bars: [ScheduleMonthBar]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(format(day, "M月d日 EEE")).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).padding(.bottom, 4)
            ForEach(bars) { bar in
                let title = bar.item.company + " · " + bar.item.label + (bar.window ? "开放" : "")
                ScheduleBlock(tint: Self.color(bar.item), past: bar.item.past(Date()), cancelled: bar.item.cancelled, open: false, radius: 6, label: title,
                              action: { overflow = nil; open(bar.item) }) { ink, faint in
                    HStack(spacing: 8) {
                        Text(title).font(V3.sans(13, weight: .medium)).foregroundStyle(ink).strikethrough(bar.item.cancelled).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(bar.window ? format(bar.item.end, calendar.isDate(bar.item.end, inSameDayAs: day) ? "HH:mm" : "M月d日 HH:mm") + " 截止"
                             : format(bar.item.start, "HH:mm") + "–" + format(bar.item.end, "HH:mm")).font(V3.sans(12)).monospacedDigit().foregroundStyle(faint).fixedSize()
                    }.padding(.horizontal, 10).frame(maxHeight: .infinity)
                }.frame(height: 32)
            }
        }.padding(16).frame(width: 298)
    }

    // MARK: 周视图

    private var weekView: some View {
        let windows = interviews.filter { $0.openWindow && $0.overlaps(week, plus(week, 7)) }.sorted { $0.end < $1.end }
        let shownWindows = showAllWindows ? windows : Array(windows.prefix(3))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter, height: 1)
                ForEach(0..<7, id: \.self) { index in
                    let day = plus(week, index)
                    let today = calendar.isDateInToday(day)
                    VStack(spacing: 2) {
                        Text(format(day, "EEE")).font(V3.sans(12, weight: today ? .medium : .regular)).foregroundStyle(today ? V3.txt : ScheduleInk.faint).frame(height: 18)
                        Text("\(calendar.component(.day, from: day))").font(V3.number(14, weight: .medium))
                            .foregroundStyle(today ? .white : V3.txt).frame(width: 30, height: 30).background(today ? V3.blue : .clear, in: Circle())
                    }.frame(maxWidth: .infinity)
                }
            }.frame(height: 62, alignment: .top).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            if !windows.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    Text("全天").font(V3.sans(12)).foregroundStyle(ScheduleInk.faint).frame(width: Self.gutter, height: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(shownWindows) { item in windowBar(item) }
                        if windows.count > 3 {
                            Button(showAllWindows ? "收起更多项目" : "还有 \(windows.count - 3) 项待完成 · 展开查看") { showAllWindows.toggle() }
                                .buttonStyle(.plain).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(maxWidth: .infinity).frame(height: 22)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.vertical, 4).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            }
            timeGrid.frame(maxHeight: .infinity)
        }
    }
    private func windowBar(_ item: ScheduledInterview) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width / 7
            let first = max(0, calendar.dateComponents([.day], from: week, to: calendar.startOfDay(for: item.start)).day ?? 0)
            let last = max(first, min(6, calendar.dateComponents([.day], from: week, to: calendar.startOfDay(for: item.end.addingTimeInterval(-1))).day ?? 6))
            ScheduleBlock(tint: Self.color(item), past: item.past(Date()), cancelled: item.cancelled, open: detail?.id == item.id, radius: 5,
                          label: item.caption + "开放，" + SchedulePage.windowRange(item), action: { open(item) }) { ink, faint in
                HStack(spacing: 8) {
                    Text(item.caption + "开放").font(V3.sans(13, weight: .medium)).foregroundStyle(ink).strikethrough(item.cancelled).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 0)
                    if last - first >= 2 { Text(SchedulePage.windowRange(item)).font(V3.sans(12)).monospacedDigit().foregroundStyle(faint).lineLimit(1) }
                }.padding(.horizontal, 8).frame(maxHeight: .infinity)
            }
            .frame(width: CGFloat(last - first + 1) * width - 6, height: 24).offset(x: CGFloat(first) * width + 3)
        }.frame(height: 24)
    }
    private var timeGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                GeometryReader { viewport in
                    let width = (viewport.size.width - Self.gutter) / 7
                    ZStack(alignment: .topLeading) {
                        // 整点线只画在日期列里
                        ForEach(0..<24, id: \.self) { hour in
                            Rectangle().fill(V3.line).frame(width: viewport.size.width - Self.gutter, height: 1).offset(x: Self.gutter, y: Self.gridInset + CGFloat(hour) * Self.hourHeight)
                        }
                        // 滚动定位锚点（offset 不改布局位置，锚点单独按行排）；比整点线高 10，滚到顶时刻度不被日期行挡住半截
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                Color.clear.frame(width: 1, height: hour == 0 ? Self.gridInset + Self.hourHeight - 10 : Self.hourHeight).id("hour\(hour)")
                            }
                        }
                        HStack(spacing: 0) {
                            Color.clear.frame(width: Self.gutter)
                            ForEach(0..<7, id: \.self) { index in dayColumn(plus(week, index), width: width) }
                        }
                        ForEach(0..<7, id: \.self) { index in dayEvents(plus(week, index), index: index, width: width) }
                        if let draft, let index = (0..<7).first(where: { calendar.isDate(plus(week, $0), inSameDayAs: draft.start) }) { draftBlock(draft, index: index, width: width) }
                        TimelineView(.everyMinute) { context in clock(context.date, width: width) }.allowsHitTesting(false)
                    }
                }.frame(height: Self.hourHeight * 24 + Self.gridInset * 2)
            }
            .scrollIndicators(.never)
            .task(id: week) {
                // 与 Web 一致默认从 08:00 开始看；本周有更早的安排时滚到那一小时。等一帧布局完成再滚，否则停在 00:00。
                let earliest = interviews.filter { !$0.openWindow && $0.start >= week && $0.start < plus(week, 7) }.map { calendar.component(.hour, from: $0.start) }.min() ?? 8
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo("hour\(min(8, earliest))", anchor: .top)
            }
        }
    }
    /// 左侧时刻和当前时间线：看的是本周时，现在的时刻写成蓝字，离得近的整点让开。
    private func clock(_ now: Date, width: CGFloat) -> some View {
        let today = (0..<7).first { calendar.isDate(plus(week, $0), inSameDayAs: now) }
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let y = { (minutes: Int) in Self.gridInset + CGFloat(minutes) / 60 * Self.hourHeight }
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0..<24, id: \.self) { hour in
                if today == nil || abs(hour * 60 - minute) > 20 {
                    Text(String(format: "%02d:00", hour)).font(V3.number(12, weight: .regular)).foregroundStyle(ScheduleInk.faint).frame(height: 16).offset(y: y(hour * 60) - 8)
                }
            }
            if let today {
                Text(format(now, "HH:mm")).font(V3.number(12, weight: .medium)).foregroundStyle(V3.blue).frame(height: 16).offset(y: y(minute) - 8)
                Rectangle().fill(V3.blue).frame(width: width, height: 2).offset(x: Self.gutter + CGFloat(today) * width, y: y(minute) - 1)
                Circle().fill(V3.blue).frame(width: 8, height: 8).offset(x: Self.gutter + CGFloat(today) * width - 4, y: y(minute) - 4)
            }
        }
    }
    private func dayColumn(_ day: Date, width: CGFloat) -> some View {
        Rectangle().fill(Color.clear).frame(width: width, height: Self.hourHeight * 24 + Self.gridInset * 2)
            .overlay(alignment: .leading) { Rectangle().fill(V3.line).frame(width: 1) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8)
                .onChanged { selection in draft = range(day, selection) }
                .onEnded { selection in
                    if let picked = range(day, selection) { create(start: picked.start, end: picked.end) } else { draft = nil }
                })
            .onTapGesture(count: 2) { point in let from = at(day, minute: snap(point.y, upper: 1425)); create(start: from, end: from.addingTimeInterval(3600)) }
            .dropDestination(for: String.self) { ids, point in
                guard let item = interviews.first(where: { $0.id == ids.first })?.timed, item.editable else { return false }
                let from = at(day, minute: snap(point.y, upper: 1425))
                move(item, start: from, end: from.addingTimeInterval(item.end.timeIntervalSince(item.start))); return true
            }
    }
    private func range(_ day: Date, _ selection: DragGesture.Value) -> (start: Date, end: Date)? {
        let from = at(day, minute: snap(min(selection.startLocation.y, selection.location.y), upper: 1425))
        let until = at(day, minute: snap(max(selection.startLocation.y, selection.location.y), upper: 1439))
        return until > from ? (from, until) : nil
    }
    private func snap(_ y: CGFloat, upper: Int) -> Int { min(upper, max(0, Int(((y - Self.gridInset) / Self.hourHeight * 60 / 15).rounded()) * 15)) }
    private func top(_ date: Date) -> CGFloat {
        Self.gridInset + CGFloat(calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)) / 60 * Self.hourHeight
    }

    private func draftBlock(_ draft: (start: Date, end: Date), index: Int, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text("新面试").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1)
            Spacer(minLength: 0)
            Text(format(draft.start, "HH:mm")).font(V3.sans(12)).monospacedDigit().foregroundStyle(V3.fnt)
        }
        .padding(.horizontal, 8).frame(height: 28)
        .frame(width: max(12, width - 6), height: max(22, draft.end.timeIntervalSince(draft.start) / 3600 * Self.hourHeight - 4), alignment: .top)
        .background(Color(hex: 0xF0F0EC), in: RoundedRectangle(cornerRadius: 6)).clipped()
        .offset(x: Self.gutter + CGFloat(index) * width + 3, y: top(draft.start) + 2).allowsHitTesting(false)
    }
    /// 时间越短写得越少：半小时一行，一小时加时间段，一个半小时以上再加形式；撞在一起时只写公司和开始时间。
    private func dayEvents(_ day: Date, index: Int, width: CGFloat) -> some View {
        let events = interviews.compactMap(\.timed).filter { $0.overlaps(day, plus(day, 1)) }
        let lanes = ScheduleCalendar.lanes(events)
        return ForEach(events) { item in
            let lane = lanes[item.id] ?? (0, 1)
            let start = max(day, item.start), end = min(plus(day, 1), item.end)
            let height = max(22, end.timeIntervalSince(start) / 3600 * Self.hourHeight - 4)
            let crowded = lane.count > 1
            let title = crowded ? item.company : item.caption
            let span = format(item.start, "HH:mm") + "–" + format(item.end, "HH:mm")
            let way = item.openWindow ? "作答计划" : item.meetingLabel
            ScheduleBlock(tint: Self.color(item), past: item.past(Date()), cancelled: item.cancelled, open: detail?.id == item.id, radius: 6,
                          label: [item.caption, span, way].joined(separator: "，"), action: { open(item) }) { ink, faint in
                Group {
                    if height < 40 {
                        HStack(spacing: 6) {
                            Text(title).font(V3.sans(13, weight: .medium)).foregroundStyle(ink).strikethrough(item.cancelled).lineLimit(1)
                            Spacer(minLength: 0)
                            if !crowded { Text(format(item.start, "HH:mm")).font(V3.sans(12)).monospacedDigit().foregroundStyle(faint).fixedSize() }
                        }.frame(height: min(28, height))
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title).font(V3.sans(13, weight: .medium)).foregroundStyle(ink).strikethrough(item.cancelled).lineLimit(1).frame(height: 20)
                            Text(crowded ? format(item.start, "HH:mm") : span).font(V3.sans(12)).monospacedDigit().foregroundStyle(faint).lineLimit(1).frame(height: 18)
                            if height >= 76 { Text(way).font(V3.sans(12)).foregroundStyle(faint).lineLimit(1).frame(height: 18) }
                        }.padding(.top, 7)
                    }
                }.padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(width: max(12, (width - 3) / CGFloat(lane.count) - 3), height: height)
            .overlay(alignment: .top) { if item.editable { resizeHandle(item, top: true) } }
            .overlay(alignment: .bottom) { if item.editable { resizeHandle(item, top: false) } }
            .modifier(ScheduleDrag(id: item.editable ? item.id : nil))
            .help([item.caption, span, way].joined(separator: " · "))
            .offset(x: Self.gutter + CGFloat(index) * width + CGFloat(lane.index) / CGFloat(lane.count) * (width - 3) + 3, y: top(start) + 2)
        }
    }
    private func resizeHandle(_ item: ScheduledInterview, top: Bool) -> some View {
        Color.clear.frame(maxWidth: .infinity).frame(height: 5).contentShape(Rectangle())
            .gesture(DragGesture().onEnded { drag in
                let minutes = Int((drag.translation.height / Self.hourHeight * 60 / 15).rounded()) * 15
                let from = top ? item.start.addingTimeInterval(Double(minutes) * 60) : item.start
                let until = top ? item.end : item.end.addingTimeInterval(Double(minutes) * 60)
                if minutes != 0, until.timeIntervalSince(from) >= 900 { move(item, start: from, end: until) }
            })
            .help(top ? "拖动调整开始时间" : "拖动调整结束时间")
    }

    private func load() async {
        guard !account.isEmpty else { loading = false; failure = nil; return }
        loading = true; failure = nil
        let api = session.api
        do {
            // Web `loadData`（schedule 视图）：排期与求职进程两张分页表一起读（`Promise.all`），每张表内部按 cursor 一页接一页
            async let listedSessions = ConcurrentLoad.pages(base: ["limit": "500"]) {
                try await api.careerRequest(path: "/api/interview-sessions", method: "GET", query: $0, body: nil)
            }
            async let listedJobs = ConcurrentLoad.pages(base: ["limit": "200"]) {
                try await api.careerRequest(path: "/api/job-applications", method: "GET", query: $0, body: nil)
            }
            let items = try await listedSessions
            let jobs = try await listedJobs.map { CareerApplication($0) }
            try Task.checkCancellation()
            loadedAccount = account
            interviews = items.map(ScheduledInterview.init); applications = jobs
        } catch { if !Task.isCancelled { failure = "排期加载失败，请检查连接或重新登录后重试。" } }
        if !Task.isCancelled { loading = false }
    }
}

// MARK: - 色块

/// 日程的五种浅底色；悬停、点开着时加深，已结束和已取消的变浅。
enum ScheduleTint: String, CaseIterable {
    case red, orange, green, blue, purple
    var base: Color { Color(hex: [.red: 0xF9E4E3, .orange: 0xFAEEDE, .green: 0xE5EEE8, .blue: 0xE4EBFB, .purple: 0xEEE8F6][self]!) }
    var strong: Color { Color(hex: [.red: 0xD64545, .orange: 0xD9822B, .green: 0x3D8B67, .blue: 0x3F6FD8, .purple: 0x8B6BC8][self]!) }
}

/// 一块日程：浅色底、无色条。单击或键盘回车打开；键盘走到时描一圈黑边。
private struct ScheduleBlock<Content: View>: View {
    let tint: ScheduleTint
    let past: Bool
    let cancelled: Bool
    let open: Bool
    let radius: CGFloat
    let label: String
    let action: () -> Void
    @ViewBuilder let content: (_ ink: Color, _ faint: Color) -> Content
    @FocusState private var focused: Bool

    var body: some View {
        let faded = past || cancelled
        HoverRegion { hovering in
            content(faded ? V3.quiet : V3.txt, faded ? V3.quiet.opacity(0.8) : V3.fnt)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(open ? tint.base.mix(with: tint.strong, by: 0.22) : hovering ? tint.base.mix(with: tint.strong, by: 0.1)
                            : faded ? tint.base.mix(with: .white, by: 0.55) : tint.base, in: RoundedRectangle(cornerRadius: radius))
                .clipShape(RoundedRectangle(cornerRadius: radius))
        }
        .overlay { if focused { RoundedRectangle(cornerRadius: radius).strokeBorder(V3.txt, lineWidth: 2) } }
        .contentShape(Rectangle()).onTapGesture(perform: action).pointingHandCursor()
        .focusable(true, interactions: .activate).focused($focused).focusEffectDisabled()
        .onKeyPress(keys: [.return, .space]) { _ in action(); return .handled }
        .accessibilityElement(children: .ignore).accessibilityLabel(label + (cancelled ? "，已取消" : past ? "，已结束" : ""))
        .accessibilityAddTraits(.isButton).accessibilityAction(.default, action)
    }
}

/// 能改期的才可以拖。
private struct ScheduleDrag: ViewModifier {
    let id: String?
    func body(content: Content) -> some View { if let id { content.draggable(id) } else { content } }
}
