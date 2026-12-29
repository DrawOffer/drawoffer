import AppKit
import DrawOfferCore
import UniformTypeIdentifiers
import SwiftUI

struct CareerIcon: View {
    let name: String
    var size: CGFloat = 20
    var template = false
    var body: some View {
        if let image = BundledImage.named(name, in: "Career") {
            Image(nsImage: image).renderingMode(template ? .template : .original).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

/// 投递详情（Figma 07 页、Web `progress/ProgressDeckPage.tsx`）：页头左边写现在的状态和该做的事，右边一座山是一个阶段；
/// 下面一张纸面按状态放三到四栏内容。点山下的阶段名回看那一轮，Esc 或「返回…」回到现在。
/// 状态和文案在 Core `CareerScene`，纸面在 `CareerSheetPaper`，这里只管取数、弹窗和跳转。
struct CareerApplicationDetailView: View {
    let application: CareerApplication
    let api: any APIClient
    /// 其他还在进行的投递，列在口头 Offer、待答复和已接受的纸面上。
    var others: [CareerApplication] = []
    /// 外面的弹窗改完数据后换一个值，这里跟着重读。
    var reload: UUID? = nil
    let back: () -> Void
    let perform: (String, CareerApplication) -> Void
    /// 从资料库「求职进程」进来时直接停在资料页，返回回到资料库。
    var libraryMaterials = false
    /// 资料库里的求职进程页：点开资料进资料预览页。
    var openDataset: ((String) -> Void)? = nil
    /// 一进来就打开资料页（铃铛里录音传完点「查看」，Web `careerMaterialsPath`）：场次 id，"" 为全部场次。
    var initialMaterials: String? = nil

    private enum Route: Equatable {
        case report(String), job(String), materials(String?), record(String)
        case writtenReview(String), bank(String?), guide
        /// `review`：从笔试复盘去录题，返回时回到复盘
        case writtenEntry(String, focus: String?, review: Bool)
    }
    @State private var route: Route?
    @State private var landed = false
    /// 从投递详情拖进来的文件：带进资料页，直接进底部浮层（07.02）。
    @State private var materialFiles: [URL] = []
    @State private var current: JSONValue?
    @State private var sessions: [JSONValue] = []
    @State private var details: [String: JSONValue] = [:]
    @State private var error: String?
    @State private var notice: String?
    @State private var busy = false
    @State private var refreshed = UUID()
    @State private var now = Date()
    @State private var viewKey: String?
    @State private var menuOpen = false
    /// 正往页面上拖文件：整页描一圈虚线。
    @State private var dragOver = false
    /// 首次进入：标题、按钮和题单要用的数据都读到才显示整页；之后翻看其他轮次、刷新数据都不再盖住整页。
    @State private var entered = false
    @State private var detailsReady = false
    /// 判题价格，读不到是 nil；笔试考完后的按钮要等它读完。
    @State private var judgePrice: WrittenJudgePrice?
    @State private var judgePriceRead = false
    @State private var reviewCost: String?
    @State private var sheetData: (key: String, data: CareerSheetData)?
    @State private var disclosed: Set<String> = []

    @State private var showJob = false
    @State private var rescheduling: JSONValue?
    @State private var arranging = false
    @State private var adding: JSONValue?
    @State private var delivering = false
    @State private var importingResume = false
    @State private var viewingOffer = false
    @State private var confirmDelete = false
    @State private var deciding: CareerOfferDecisionSheet.Decision?
    @State private var importFor: SessionID?
    @State private var judgeFor: SessionID?
    @State private var judging: Set<String> = []
    @State private var reviewFor: SessionID?
    /// 这次「生成复盘」的请求号：结果不明时重试沿用，免得扣两次积分。
    @State private var reviewRequest = UUID().uuidString.lowercased()

    @Environment(\.titleRowTaken) private var taken
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @Environment(BackgroundUploads.self) private var uploads: BackgroundUploads?
    @Environment(RecordImports.self) private var imports: RecordImports?

    private struct SessionID: Identifiable { let id: String }
    private var raw: JSONValue { current ?? application.raw }
    private var item: CareerApplication { CareerApplication(raw).includingSessions(sessions) }
    private var jobLabel: String { item.company + " · " + item.title }
    private var deck: CareerDeck { CareerDeck(application: raw, sessions: sessions, now: now) }

    var body: some View {
        // 包一层：换下级页时下面这些读取和监听不跟着重来
        ZStack { page }
            .overlay(alignment: .top) { TextNoticeToast(text: $notice, kind: { $0.contains("，但") ? .partial : $0.hasPrefix("已") || $0.hasPrefix("投稿") ? .done : $0.contains("还在") ? .info : .failed }) }
            .task(id: refreshed) { await load() }
            .task { await loadPrices() }
            .task {
                while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled { now = Date() } }
            }
            .task(id: waiting) {
                // 复盘、判题或转写在后台跑：5 秒起逐步放慢到 30 秒查一次，只查在跑的那几场；有一场落定才整页刷新。App 不在前台时暂停
                var attempt = 0
                while waiting && !Task.isCancelled {
                    guard await Polling.wait(attempt, first: 5, cap: 30, topic: "interview_session") else { return }
                    attempt += 1
                    if waiting { await checkWaiting() }
                }
            }
            .onChange(of: reload) { refreshed = UUID() }
            // 导入弹窗关掉以后，上传和拆题在后台走；每走完一步读一次最新的记录
            .onChange(of: importSteps) { refreshed = UUID() }
            .onChange(of: imports?.changed) { refreshed = UUID() }
            .onChange(of: judgingNow) { before, _ in
                // 看着的这次判题没有判完：直接说明没有扣积分，可以重新判题
                if let failed = before.first(where: { liveSession($0)?["written_judge"]?.text("status") == "failed" }), judgePrice != nil, judgeHere { judgeFor = SessionID(id: failed) }
            }
            .onAppear { if !landed, let initialMaterials { landed = true; route = .materials(initialMaterials.isEmpty ? nil : initialMaterials) } }
            .modifier(dialogs)
    }

    // MARK: 下级页

    @ViewBuilder private var page: some View {
        switch route ?? (libraryMaterials ? .materials(nil) : nil) {
        case .report(let id):
            CareerReviewReportView(sessionID: id, api: api, back: { route = nil; refreshed = UUID() },
                                   openRecord: { openReviewRecord(id) }, pickResume: { route = nil; refreshed = UUID(); delivering = true }, notice: { notice = $0 })
        case .job(let id):
            JobDetailView(jobID: id, application: raw, back: { route = nil; refreshed = UUID() }, deleted: back)
        case .materials(let id):
            CareerMaterialsPage(application: raw, deck: deck, details: details, initialSessionID: id, api: api,
                                back: { materialFiles = []; if libraryMaterials { back() } else { route = nil } },
                                addFromLibrary: { adding = $0 },
                                openResume: { if !raw.text("resume_id").isEmpty { router?.jump(.editResume(raw.text("resume_id"))) } }, openJob: openJob,
                                changed: { refreshed = UUID() },
                                fromLibrary: libraryMaterials, openProgress: libraryMaterials ? { router?.jump(.application(application.id)) } : nil,
                                intentFiles: materialFiles, openAsset: libraryMaterials ? openDataset : nil,
                                processed: materialFiles.isEmpty || libraryMaterials ? nil : { message in materialFiles = []; route = nil; if let message { notice = message } })
        case .record(let id):
            if let station = station(id), let session = liveSession(id) {
                CareerRecordPage(station: station, session: session, backLabel: jobLabel, reviewLabel: reviewCost.map { "生成复盘 · \($0)" } ?? "生成复盘",
                                 back: { route = nil }, generateReview: { route = nil; askReview(id) })
            } else { overview }
        case .writtenEntry(let id, let focus, let review):
            if let detail = details[id] {
                WrittenEntryPage(application: raw, detail: detail, stageName: stageName(id), focus: focus, backLabel: review ? "笔试复盘" : "投递详情", api: api,
                                 back: { route = review ? .writtenReview(id) : nil }, changed: { await reread(id) }, notice: { notice = $0 })
            } else { overview }
        case .writtenReview(let id):
            if let detail = details[id] {
                WrittenReviewPage(application: raw, detail: detail, stageName: stageName(id), judgeable: judgePrice?.open == true, api: api,
                                  back: { route = nil }, edit: { route = .writtenEntry(id, focus: $0, review: true) }, judge: { askJudge(id) },
                                  practice: { names in practice(names.map { .topic($0, "retest") }) }, changed: { refreshed = UUID() }, notice: { notice = $0 })
            } else { overview }
        case .bank(let company):
            WrittenBankPage(applicationID: application.id, company: company, api: api, back: { route = nil })
        case .guide: guide
        case nil: overview
        }
    }

    private func station(_ session: String) -> CareerStation? { deck.stations.first { $0.session?.text("id") == session } }
    private func stageName(_ session: String) -> String { station(session).map(CareerScene.name) ?? "笔试" }
    /// 一场的最新内容：详情比列表新、字段也更全。
    private func liveSession(_ id: String) -> JSONValue? { details[id]?["session"] ?? sessions.first { $0.text("id") == id } }

    /// 测评经验页：页头带这场测评的截止时间，能进测评时带「进入」。
    @ViewBuilder private var guide: some View {
        let state = state
        let enter = state.scene.buttons.first { $0.action == .enter }
        let end = state.session.flatMap { $0.text("schedule_kind") == "open_window" ? CareerApplication.date($0.text("end_at")) : nil }
        let time = end.map { "\(SpokenTime.dateText($0)) \(CareerDeckFormat.clock($0)) 截止" } ?? state.scene.meta.first
        AssessGuidePage(meta: [item.company, time].compactMap { $0?.nonEmptyValue }.joined(separator: " · "),
                        action: enter.map { button in (label: button.label, run: { act(.enter, state) }) }, back: { route = nil })
    }

    // MARK: 投递详情

    private struct PageState {
        let deck: CareerDeck
        let shown: CareerStation
        let viewing: Bool
        let session: JSONValue?
        let detail: JSONValue?
        let scene: CareerScene
        let needs: CareerSheetNeeds
    }

    private var state: PageState {
        let deck = deck, home = deck.now
        let shown = viewKey.flatMap { key in deck.stations.first { $0.id == key } } ?? home
        let session = CareerRound.live(shown.session), detail = session.flatMap { details[$0.text("id")] }
        let scene = CareerScene.build(application: raw, deck: deck, station: shown, viewing: shown.id != home.id, now: now, detail: detail,
                                      importing: session.flatMap { importSteps[$0.text("id")] }, judgeOpen: judgePrice?.open == true)
        return PageState(deck: deck, shown: shown, viewing: shown.id != home.id, session: session, detail: detail, scene: scene,
                         needs: CareerSheetNeeds(scene, round: scene.studyRound(deck)))
    }

    /// 题单数据按「要读哪几份 + 投的哪份简历」取；同一份在翻看别的轮次时不重复读。
    private func dataKey(_ state: PageState) -> String {
        let needs = state.needs
        return [needs.round?.rawValue ?? "", String(needs.weak), String(needs.written), String(needs.similar), needs.resumes.map { "\($0)" } ?? "",
                raw.display("resume_id"), raw.display("job_description_id")].joined(separator: "|")
    }

    private var overview: some View {
        let state = state, scene = state.scene, key = dataKey(state)
        let data = sheetData?.key == key ? sheetData?.data : nil
        // 面试结束后的标题和按钮要看这一场的记录，详情读回来之前先留白，不先写一个再换掉；笔试前的主按钮要看有没有这家公司的题
        let writtenOver = scene.kind == .writtenDone || scene.kind == .pastRound && state.shown.kind == .written
        let settled = current != nil && (scene.kind == .written ? data != nil : state.session == nil || (writtenOver ? detailsReady && judgePriceRead : detailsReady || scene.phase == nil))
        let ready = settled && data != nil
        return Group {
            if entered || ready { content(state, data: ready ? data : nil, settled: settled) }
            else if let error { V3LoadFailed(message: error, retry: { refreshed = UUID() }).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { V3Loading("正在加载求职记录…", retry: { refreshed = UUID() }).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .foregroundStyle(V3.txt).background(.white)
        .onChange(of: ready, initial: true) { if ready { entered = true } }
        .task(id: current == nil ? "" : key + refreshed.uuidString) {
            guard current != nil else { return }
            let loaded = await CareerSheetData.load(state.needs, application: raw, api: api)
            if !Task.isCancelled { sheetData = (key, loaded) }
        }
    }

    private func content(_ state: PageState, data: CareerSheetData?, settled: Bool) -> some View {
        let context = data.map { CareerSheetContext(application: raw, deck: state.deck, station: state.shown, scene: state.scene, details: details, data: $0, others: otherApplications, now: now) }
        let columns = context.map { state.scene.columns($0.available) } ?? []
        let weak = columns.contains(.weak) ? (data?.weak ?? []).prefix(3).map(\.topic) : []
        let top = TitleRow.top(40, taken: taken)
        return GeometryReader { geometry in
            let card = geometry.size.width, gutter = V3Page<EmptyView>.gutter(card: card), width = max(0, card - gutter * 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topBar(state)
                    CareerSceneHeader(company: item.company, job: jobLabel, logo: raw.text("company_logo_url"), api: api, scene: state.scene, buttons: state.scene.buttons(bank: data?.written?.company?.name),
                                      stops: CareerScene.stops(state.deck), picked: state.viewing ? state.shown.id : nil, settled: settled, disabled: busy, card: card, gutter: gutter,
                                      act: { act($0, state) }, pick: { id in withAnimation(.easeOut(duration: 0.2)) { viewKey = id == state.deck.now.id ? nil : id } })
                    if let context {
                        CareerSheetPaper(keys: columns, context: context, width: width) { open($0, state, data: context.data) }
                    } else {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFAF9F5)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(V3.line)).frame(height: CareerSheetPaper.height)
                    }
                }
                .frame(width: width, alignment: .leading)
                .padding(.horizontal, gutter).padding(.top, top).padding(.bottom, 39)
            }
            .overlay(alignment: .topTrailing) {
                // ⋯ 菜单：点外面或 Esc 收起
                if menuOpen {
                    ZStack(alignment: .topTrailing) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { menuOpen = false }
                        CareerDetailMenu(items: menuItems(state), color: raw.text("calendar_color"),
                                         pickColor: { color in menuOpen = false; Task { await setColor(color) } }, close: { menuOpen = false })
                            .padding(.top, top + 32).padding(.trailing, gutter)
                    }
                }
            }
        }
        .overlay {
            if dragOver {
                RoundedRectangle(cornerRadius: 18).fill(PD.blue.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PD.blue, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    .padding(12).allowsHitTesting(false)
            }
        }
        // 拖进来的资料放进正在看的那一轮，没有就放当前这一轮；一轮都没有时不接
        .onDrop(of: [.fileURL], delegate: CareerDetailDrop(enabled: dropTarget(state) != nil, over: $dragOver) { providers in
            let target = dropTarget(state)
            CareerDrop.batch(providers) { urls in
                guard !urls.isEmpty else { return }
                materialFiles = urls
                route = .materials(target)
            }
        })
        .onExitCommand { if menuOpen { menuOpen = false } else if viewKey != nil { withAnimation(.easeOut(duration: 0.2)) { viewKey = nil } } }
        // 薄弱考点真正列在纸上时，登记为已告知
        .task(id: weak.map(\.ref)) {
            let issues = MemorySummary.disclosed(weak).filter { !disclosed.contains($0) }
            guard !issues.isEmpty else { return }
            disclosed.formUnion(issues)
            try? await api.send(StudySheetAPI.disclose(issues))
        }
    }

    private func dropTarget(_ state: PageState) -> String? { (state.session ?? CareerRound.live(state.deck.current?.session))?.text("id") }

    private var otherApplications: [JSONValue] {
        others.filter { $0.id != application.id && $0.raw.text("status") == "active" && $0.raw.text("lifecycle_status") != "terminated" }.map(\.raw)
    }

    /// 顶行：左上统一返回，右上「更新进度」（结束后是「恢复投递」）+ ⋯ 菜单。
    private func topBar(_ state: PageState) -> some View {
        HStack(spacing: 8) {
            MockBackCrumb(label: "投递看板", action: back)
            Spacer(minLength: 0)
            Group {
                if state.deck.ended != nil { Button("恢复投递") { Task { await reopen() } } }
                else { Button("更新进度") { perform(state.deck.pending ? "apply" : "advance", item) } }
            }
            .buttonStyle(V3ButtonStyle(kind: .ghost)).disabled(busy).titleRowControl()
            Button { menuOpen.toggle() } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)) }
                .buttonStyle(V3ButtonStyle(kind: .ghost, width: 32)).accessibilityLabel("这条投递的操作").titleRowControl()
        }
        .frame(height: 20)
    }

    /// ⋯ 菜单：看的是某一轮时改这一轮的时间、方式和链接，投递、筛选这类没有场次的阶段才改投递信息；删除在结束后才能点。
    private func menuItems(_ state: PageState) -> [CareerDetailMenu.Item] {
        let ended = state.deck.ended != nil, kind = state.deck.current?.kind
        var items: [CareerDetailMenu.Item] = []
        if let session = state.session {
            let name = session.text("stage_label").trimmingCharacters(in: .whitespaces).nonEmptyOr(state.shown.title)
            items.append(.init(title: "编辑\(name)信息") { rescheduling = session })
        } else { items.append(.init(title: "编辑投递信息") { delivering = true }) }
        // 口头 Offer 的修改接口没有对桌面端开放，和结束后的 Offer 一样只能看
        if kind == .offer, !ended { items.append(.init(title: "编辑 Offer 信息") { perform("offer", item) }) }
        else if kind == .oc && !ended || ["accepted", "declined"].contains(raw.text("offer_status")) { items.append(.init(title: "查看 Offer 内容") { viewingOffer = true }) }
        if !raw.display("job_description_id").isEmpty { items.append(.init(title: "岗位详情") { openJob() }) }
        let files = state.session == nil ? fileCount : state.detail?["assets"]?.items.count ?? 0
        items.append(.init(title: "资料", trailing: files > 0 ? String(files) : nil) { route = .materials(state.session?.text("id")) })
        items.append(.init(title: "日历颜色", colors: true) {})
        items.append(.init(title: "删除这条投递", danger: true, enabled: ended) { confirmDelete = true })
        return items
    }

    private var fileCount: Int { details.values.reduce(0) { $0 + ($1["assets"]?.items.count ?? 0) } }

    // MARK: 按钮和纸面里点开的东西

    private func act(_ action: CareerScene.Action, _ state: PageState) {
        let session = state.session, id = session?.text("id")
        switch action {
        case .recordApplied: perform("apply", item)
        case .schedule: arranging = true
        case .editOffer: perform("offer", item)
        case .acceptOffer: deciding = .accepted
        case .declineOffer: deciding = .declined
        case .openSource: if let url = CareerRound.sourceURL(raw) { NSWorkspace.shared.open(url) }
        case .enter, .openPlace: if let url = session.flatMap(CareerRound.placeOf)?.url { NSWorkspace.shared.open(url) }
        case .copyPlace:
            guard let place = session.flatMap(CareerRound.placeOf) else { return }
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(place.label, forType: .string); notice = "已复制"
        case .mock: router?.jump(.mockFor(application: application.id))
        case .complete: if let session { run { try await api.send(InterviewSessionAPI.complete(session)) } }
        case .importRecord: importFor = id.map(SessionID.init)
        case .retryTranscription:
            if let session, case .failed(_, let dataset) = CareerRound.recordState(session, state.detail) { run { try await api.send(InterviewSessionAPI.retryTranscription(session, dataset: dataset)) } }
        case .generateReview: if let id { askReview(id) }
        case .openReview: if let id { route = .report(id) }
        case .openRecord, .editRecord: if let id { openRecord(id) }
        case .addWritten, .openWritten: if let id { openEntry(id) }
        case .judgeWritten: if let id { askJudge(id) }
        case .openWrittenReview: if let id { route = .writtenReview(id) }
        case .openBank: route = .bank(nil)
        case .backToNow: withAnimation(.easeOut(duration: 0.2)) { viewKey = nil }
        }
    }

    private func open(_ target: CareerSheetOpen, _ state: PageState, data: CareerSheetData) {
        switch target {
        case .practice(let items): practice(items)
        case .practiceQuestions(let session, let questions): practice(questions.map { CareerPractice.item($0, session: session.text("id")) })
        case .review(let session): route = .report(session.text("id"))
        case .record(let session): openRecord(session.text("id"))
        case .written(let session): openEntry(session.text("id"))
        case .writtenReview(let session): route = .writtenReview(session.text("id"))
        case .files(let session): route = .materials(session.text("id"))
        case .session(let session): rescheduling = session
        case .bank(let company): route = .bank(company)
        case .guide: route = .guide
        case .note(let id): router?.jump(.note(id))
        case .notes: router?.jump(.notes(direction: data.study?.notes.direction))
        case .graph: router?.jump(.graph)
        case .poolJob(let id): router?.jump(.poolJob(id))
        case .pool: router?.jump(.section(.opportunities))
        case .job: openJob()
        case .resume(let id): router?.jump(.editResume(id))
        case .importResume: importingResume = true
        case .createResume: router?.jump(.newResume)
        case .delivery: delivering = true
        case .offer:
            if state.deck.ended != nil || state.deck.current?.kind != .offer { viewingOffer = true } else { perform("offer", item) }
        case .application(let id): router?.jump(.application(id))
        case .board: back()
        }
    }

    private func practice(_ items: [MockPracticeItem]) {
        guard !items.isEmpty else { return }
        router?.jump(.mockPractice(MockPracticePlan(back: jobLabel, items: Array(items.prefix(CareerPractice.most)), applicationID: application.id)))
    }

    private func openRecord(_ id: String) { if details[id] != nil { route = .record(id) } else { notice = "面试记录还在加载，请稍后再试。" } }
    /// 复盘页上的「去补充回答」「添加面试记录」：回到这一轮，有记录就打开，没有就去导入。
    private func openReviewRecord(_ id: String) {
        viewKey = station(id)?.id
        refreshed = UUID()
        if details[id] != nil, let session = liveSession(id), !CareerRound.markdown(session, details[id]).isEmpty { route = .record(id) } else { route = nil; importFor = SessionID(id: id) }
    }
    private func openEntry(_ id: String) { if details[id] != nil { route = .writtenEntry(id, focus: liveSession(id)?["written_questions"]?.items.first?.display("id"), review: false) } else { notice = "笔试题还在加载，请稍后再试。" } }
    private func askJudge(_ id: String) { if details[id] != nil && judgePrice != nil { judgeFor = SessionID(id: id) } else { notice = "笔试题还在加载，请稍后再试。" } }
    /// 判题没判完的提示只在投递详情和笔试复盘上出，不打断录题、看资料。
    private var judgeHere: Bool { if case .writtenReview = route { true } else { route == nil && !libraryMaterials } }
    private func askReview(_ id: String) { reviewRequest = UUID().uuidString.lowercased(); reviewFor = SessionID(id: id) }

    /// 有岗位记录时进入完整岗位详情（10.01）；原岗位已删除时退回只读描述。
    private func openJob() {
        let id = raw.display("job_description_id")
        if id.isEmpty { showJob = true } else { route = .job(id) }
    }

    // MARK: 弹窗

    private var dialogs: some ViewModifier { CareerDetailDialogs(content: { AnyView(sheets($0)) }) }

    private func sheets(_ content: AnyView) -> some View {
        content
            .centeredSheet(isPresented: $showJob) {
                CareerSheet(title: "岗位详情", subtitle: jobLabel, width: 720) {
                    Text(raw["job_snapshot"]?.text("description").nonEmptyValue ?? "原岗位资料已不可用。").font(LibraryTypography.sans(13)).foregroundStyle(CareerPalette.sub).textSelection(.enabled)
                } footer: { Button("关闭") { showJob = false }.buttonStyle(CareerActionStyle(kind: .primary, large: true)) }
                .frame(height: 600)
            }
            .centeredSheet(item: Binding(get: { rescheduling.map(CareerSessionRef.init) }, set: { if $0 == nil { rescheduling = nil } })) { entry in
                CareerScheduleSheet(target: .edit(entry.value), application: raw, api: api, close: { rescheduling = nil },
                                    saved: { message in rescheduling = nil; refreshed = UUID(); if let message { notice = message } })
            }
            .centeredSheet(isPresented: $arranging) {
                CareerScheduleSheet(target: .arrange(raw), api: api, close: { arranging = false },
                                    saved: { message in arranging = false; refreshed = UUID(); if let message { notice = message } })
            }
            .centeredSheet(item: Binding(get: { adding.map(CareerSessionRef.init) }, set: { if $0 == nil { adding = nil } })) { entry in
                CareerAddContentSheet(session: entry.value, recordKind: ["written_test", "assessment"].contains(entry.value.text("stage_type")) ? "笔试" : "面试",
                                      initialMode: .library, api: api, close: { adding = nil }, saved: { adding = nil; refreshed = UUID() })
            }
            .centeredSheet(item: $deciding) { decision in
                CareerOfferDecisionSheet(decision: decision, application: raw, api: api, close: { deciding = nil }, done: { deciding = nil; refreshed = UUID() })
            }
            .centeredSheet(isPresented: $viewingOffer) { CareerOfferFactsSheet(application: raw, api: api, close: { viewingOffer = false }) }
            .centeredSheet(isPresented: $delivering) {
                CareerDeliverySheet(application: raw, stageLabel: CareerScene.name(deck.now), api: api, close: { delivering = false },
                                    saved: { delivering = false; refreshed = UUID(); notice = "已保存投递信息。" })
            }
            .centeredSheet(isPresented: $importingResume) {
                ResumeImportSheet(close: { importingResume = false }, accepted: { title in importingResume = false; notice = "已开始导入「\(title)」" })
            }
            .centeredPanel(item: $importFor) { target in
                MockImportDialog(sessionID: target.id, close: { importFor = nil }, done: { importFor = nil; refreshed = UUID() })
            }
            .centeredSheet(item: Binding(get: { judgePrice == nil ? nil : judgeFor.flatMap { details[$0.id] == nil ? nil : $0 } }, set: { judgeFor = $0 })) { target in
                if let detail = details[target.id], let judgePrice {
                    WrittenJudgeSheet(application: raw, detail: detail, price: judgePrice, api: api, close: { judgeFor = nil },
                                      started: { judgeFor = nil; if case .writtenReview = route { route = nil }; refreshed = UUID() })
                }
            }
            .centeredSheet(item: $reviewFor) { target in
                if let session = liveSession(target.id) {
                    GenerateReviewSheet(application: raw, session: session, markdown: CareerRound.markdown(session, details[target.id]), stageTitle: station(target.id)?.title ?? session.text("stage_label"),
                                        pastReviews: sessions.filter { CareerDeck.hasReview($0) && $0.text("id") != target.id }.count, busy: busy,
                                        pickResume: { reviewFor = nil; delivering = true }, close: { reviewFor = nil }, confirm: { Task { await generateReview(session) } })
                }
            }
            .centeredConfirmation("删除这条投递？", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) { perform("delete", item) }
                Button("取消", role: .cancel) {}
            } message: { Text(deleteImpact) }
    }

    /// 删除确认（Web `ImpactConfirmDialog`）：写清会删除什么、会保留什么。
    private var deleteImpact: String {
        let reviews = sessions.filter { CareerDeck.hasReview($0) }.count
        let removed = ["\(deck.stations.count) 站记录", "面试记录", "笔试题", reviews > 0 ? "\(reviews) 篇复盘" : nil].compactMap { $0 }.joined(separator: "、")
        let kept = fileCount > 0 ? "资料库里的 \(fileCount) 份文件（只是不再关联这条投递）" : "资料库里的文件"
        return "删除后无法恢复。岗位也会从投递看板上移除。\n会删除：\(removed)\n会保留：\(kept)"
    }

    // MARK: 后台在跑的事

    /// 刚导入的记录在这台电脑上走到哪一步；转写和复盘在服务端，状态以服务端为准。
    private var importSteps: [String: CareerScene.ImportStep] {
        let ids = Set(sessions.map { $0.text("id") })
        var steps: [String: CareerScene.ImportStep] = [:]
        for item in uploads?.items ?? [] where item.review != nil && item.running && ids.contains(item.sessionID) { steps[item.sessionID] = .uploading }
        for item in imports?.items ?? [] where item.working && ids.contains(item.sessionID) && item.step != .transcribing && item.step != .reviewing {
            steps[item.sessionID] = item.step == .uploading ? .uploading : .structuring
        }
        return steps
    }

    private var judgingNow: Set<String> { Set(sessions.map { $0.text("id") }.filter { liveSession($0)?["written_judge"]?.text("status") == "judging" }) }
    private var running: Set<String> { judgingNow.union(sessions.filter { $0.text("review_status") == "generating" }.map { $0.text("id") }).union(details.filter { Self.transcribing($0.value) }.map(\.key)) }
    private var waiting: Bool { !running.isEmpty }

    private static func transcribing(_ detail: JSONValue) -> Bool {
        (detail["session"]?["transcriptions"]?.items ?? []).contains { ["queued", "running"].contains($0.text("status")) }
    }

    /// 只读在跑的场次详情；有一场落定时作废读缓存并整页刷新，否则原地更新这几场。
    private func checkWaiting() async {
        for id in running.sorted() {
            guard let fresh = try? await api.careerRequest(path: "/api/interview-sessions/\(id)", method: "GET", query: [:], body: nil), !Task.isCancelled else { continue }
            if fresh["session"]?.text("review_status") != "generating" && fresh["session"]?["written_judge"]?.text("status") != "judging" && !Self.transcribing(fresh) {
                await api.purgeCache(); refreshed = UUID(); return
            }
            details[id] = fresh
        }
    }

    // MARK: 读写

    /// 改完一场马上重读它，其余的随后整页刷新。
    private func reread(_ id: String) async {
        if let fresh = try? await api.careerRequest(path: "/api/interview-sessions/\(id)", method: "GET", query: [:], body: nil) { details[id] = fresh }
        refreshed = UUID()
    }

    private func loadPrices() async {
        async let judge = WrittenJudgePrice.load(api)
        if let result = try? await api.careerRequest(path: "/api/billing/feature-prices", method: "GET", query: [:], body: nil),
           let price = result["items"]?.items.first(where: { $0.text("featureCode") == "interview_review" }), price.text("priceMode") == "fixed",
           let points = price["unitPoints"]?.stringValue.flatMap(Double.init) ?? price["unitPoints"]?.numberValue {
            reviewCost = "\(points == points.rounded() ? String(Int(points)) : String(points)) 积分"
        }
        judgePrice = await judge; judgePriceRead = true
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            do { try await operation(); refreshed = UUID() } catch { notice = CareerErrors.message(error) }
            busy = false
        }
    }

    private func generateReview(_ session: JSONValue) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            try await api.send(InterviewSessionAPI.generateReview(session, requestID: reviewRequest))
            reviewFor = nil; refreshed = UUID()
        } catch {
            // 被明确拒绝的换一个请求号；结果不明的沿用，重试不会再扣一次
            if case APIError.server(let status, _) = error, [400, 402, 404, 409].contains(status) { reviewRequest = UUID().uuidString.lowercased() }
            notice = CareerErrors.message(error)
        }
    }

    private var version: JSONValue { .number(Double(raw["lock_version"]?.integer ?? 0)) }

    private func setColor(_ color: String) async {
        busy = true; defer { busy = false }
        do {
            let result = try await api.careerRequest(path: "/api/job-applications/\(application.id)", method: "PUT", query: [:], body: .object(["calendar_color": .string(color), "base_lock_version": version]))
            if let updated = result["application"] { current = updated }
        } catch { notice = CareerErrors.message(error) }
    }

    private func reopen() async {
        busy = true; defer { busy = false }
        do {
            _ = try await api.careerRequest(path: "/api/job-applications/\(application.id)/reopen", method: "POST", query: [:], body: .object(["base_lock_version": version]))
            refreshed = UUID()
        } catch { notice = CareerErrors.message(error) }
    }

    private func load() async {
        error = nil; now = Date()
        let api = self.api, id = application.id
        do {
            // Web `loadData`（投递详情）：单条进程与它的排期一起读（`Promise.all`），排期内部按 cursor 一页接一页
            async let record = api.careerRequest(path: "/api/job-applications/\(id)", method: "GET", query: [:], body: nil)
            async let listed = ConcurrentLoad.pages(base: ["application_id": id, "limit": "500"]) {
                try await api.careerRequest(path: "/api/interview-sessions", method: "GET", query: $0, body: nil)
            }
            let detail = try await record
            let all = try await listed
            try Task.checkCancellation()
            current = detail["application"] ?? .null; sessions = all
            let loaded = await ConcurrentLoad.each(all.filter { $0.text("status") != "cancelled" }.map { $0.text("id") }) {
                try await api.careerRequest(path: "/api/interview-sessions/\($0)", method: "GET", query: [:], body: nil)
            }
            try Task.checkCancellation()
            // 这次没读到的沿用上一次的：正在录题或看复盘时，一次网络失败不能把页面关掉
            let ids = Set(all.map { $0.text("id") })
            details = details.filter { ids.contains($0.key) }.merging(loaded) { $1 }
            detailsReady = true
        } catch is CancellationError { return }
        catch APIError.unauthorized { failed("登录已失效，请重新登录。") }
        catch { failed("求职记录读取失败，请重试。") }
    }

    private func failed(_ text: String) { error = text; if entered { notice = text } }
}

/// 弹窗挂得多，单独抹掉类型，免得整条修饰链算不出来。
private struct CareerDetailDialogs: ViewModifier {
    let content: @MainActor (AnyView) -> AnyView
    func body(content view: Content) -> some View { content(AnyView(view)) }
}

struct CareerSessionRef: Identifiable { let value: JSONValue; var id: String { value.text("id") } }

extension String {
    func nonEmptyOr(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// 09.07 · 投递详情右上 ⋯ 菜单（Figma 07 页 84:1255）：白底圆角浮层，编辑类都收在这里；
/// 「日历颜色」后面带当前颜色的小圆点，点开在下面展开一排色块（Web `pd-menu-colors`）；删除在结束后才能点。
struct CareerDetailMenu: View {
    struct Item {
        let title: String
        var danger = false
        var enabled = true
        var colors = false
        /// 右边的灰字（资料份数）。
        var trailing: String? = nil
        let action: () -> Void
    }
    static let swatches: [(value: String, label: String, color: Color)] = [
        ("blue", "蓝", Color(hex: 0x3F6FD8)), ("purple", "紫", Color(hex: 0x7C5CD6)), ("green", "绿", Color(hex: 0x2F9E6E)),
        ("orange", "橙", Color(hex: 0xD9822B)), ("yellow", "黄", Color(hex: 0xD4A82A)), ("red", "红", Color(hex: 0xC2412D)), ("gray", "灰", Color(hex: 0x96968F)),
    ]
    let items: [Item]
    let color: String
    let pickColor: (String) -> Void
    let close: () -> Void
    @State private var colorsOpen = false

    var body: some View {
        let current = Self.swatches.first { $0.value == color } ?? Self.swatches[0]
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                if item.colors {
                    CareerDetailMenuRow(title: item.title, enabled: true, danger: false, trailing: {
                        HStack(spacing: 8) {
                            Circle().fill(current.color).frame(width: 8, height: 8)
                            Image(systemName: colorsOpen ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(PD.mute)
                        }
                    }) { colorsOpen.toggle() }
                    if colorsOpen {
                        HStack(spacing: 8) {
                            ForEach(Self.swatches, id: \.value) { swatch in
                                Button { pickColor(swatch.value) } label: {
                                    Circle().fill(swatch.color).frame(width: 16, height: 16)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                        .overlay(Circle().stroke(swatch.value == current.value ? PD.ink : V3.cl, lineWidth: swatch.value == current.value ? 2 : 1).padding(-2))
                                        .frame(width: 22, height: 22).contentShape(Circle())
                                }.buttonStyle(.plain).accessibilityLabel(swatch.label).accessibilityAddTraits(swatch.value == current.value ? .isSelected : [])
                            }
                        }.padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 8)
                    }
                } else {
                    if item.danger { Rectangle().fill(V3.line).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6) }
                    CareerDetailMenuRow(title: item.title, enabled: item.enabled, danger: item.danger, trailing: {
                        if let trailing = item.trailing { Text(trailing).font(V3.sans(12)).foregroundStyle(PD.mute) }
                    }) { close(); item.action() }
                }
            }
        }
        .padding(6).frame(width: 218)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.08)))
        .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
        .accessibilityElement(children: .contain).accessibilityLabel("这条投递的操作")
    }
}

private struct CareerDetailMenuRow<Trailing: View>: View {
    let title: String
    let enabled: Bool
    let danger: Bool
    @ViewBuilder let trailing: () -> Trailing
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(V3.sans(13)).foregroundStyle(!enabled ? Color(hex: 0xC4C4BE) : danger ? PD.red : PD.ink)
                Spacer(minLength: 0)
                trailing()
            }
            .padding(.horizontal, 12).frame(height: 34)
            // 菜单项的选中高亮（同系统菜单），不是列表悬停
            .background(RoundedRectangle(cornerRadius: 6).fill(hover && enabled ? Color(hex: 0xF2F2EF) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).onHover { hover = $0 }
    }
}

/// 投递详情的拖放：只认本地文件，没有能放的那一轮时不亮也不接。
private struct CareerDetailDrop: DropDelegate {
    let enabled: Bool
    @Binding var over: Bool
    let drop: ([NSItemProvider]) -> Void
    func validateDrop(info: DropInfo) -> Bool { enabled && info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { if validateDrop(info: info) { over = true } }
    func dropExited(info: DropInfo) { over = false }
    func performDrop(info: DropInfo) -> Bool {
        over = false
        guard validateDrop(info: info) else { return false }
        drop(info.itemProviders(for: [.fileURL]))
        return true
    }
}
