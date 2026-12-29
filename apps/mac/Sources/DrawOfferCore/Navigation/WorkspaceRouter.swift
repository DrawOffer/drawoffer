import Foundation
import Observation

/// 工作区的导航状态与规则：当前在哪一栏、整窗页面和弹窗是否打开、带去目标页的一次性意图。
/// 视图只读它、调它的方法，不自己拼「先设 id 再切栏目」；规则（未登录哪也去不了、换账号清空）都在这里，可单测。
///
/// 一次性意图（`openApplication`、`mockFocus` 等）由目标页读取后清空；目标页拿到的是它们的 Binding。
@MainActor @Observable
public final class WorkspaceRouter {
    /// `materials`：投递详情里的资料页，`session` 为 nil 时是全部场次（Web `careerMaterialsPath`）；
    /// `draft`：只把文字放进对话输入框，由用户确认后再发送，不替用户自动发起对话；
    /// `mock`：进模拟面试，带着练习重点（nil 为普通新建）；`mockSession`：直接打开某一场；`dataset`：打开资料预览页；
    /// `talk`：点首页的小绘进新对话，带着她先说的那句话（没话时为 nil）；`importJob`：到投递看板并打开导入岗位；
    /// `careerProfile`：账号下的求职画像页；`feedback`：整窗反馈页；`plans` / `packs` / `credits` / `invite`：会员中心的四个标签。
    public enum Jump: Equatable, Sendable {
        case section(WorkspaceSection), chat(String?), draft(String), talk(HomeNudge?), editResume(String), newResume, plans, packs, credits, invite, feedback, careerProfile
        case importJob, application(String), materials(application: String, session: String?), job(JobTarget), dataset(String)
        case mock(PracticeFocus?), mockSession(String), mockPractice(MockPracticePlan), mockFor(application: String)
        /// `note`：打开一份面经（nil 为题库首页）；`mockNote`：照这份面经练一场；`mockRecords`：全部面试记录；
        /// `askNote`：新建对话，带上这份面经的第几题直接问；`poolJob`：岗位广场里的一个岗位
        case note(String?), notes(direction: String?), graph, mockNote(MockNoteTarget), mockRecords, askNote(NoteQuestionTarget), poolJob(String)
    }

    /// 按 id 打开一个岗位详情（Web `jobDetailPath(id, applicationId?)`）；带投递 id 时详情里显示该投递的阶段与简历。
    public struct JobTarget: Equatable, Sendable {
        public let id: String
        public var applicationID: String?
        public init(id: String, applicationID: String? = nil) { self.id = id; self.applicationID = applicationID }
    }

    /// 照面经练一场：`count` 是会问的题数（不含反问）。
    public struct MockNoteTarget: Equatable, Sendable {
        public let id: String, label: String, count: Int
        public init(id: String, label: String, count: Int) { self.id = id; self.label = label; self.count = count }
    }

    /// 面经里的一道题；`number` 从 1 起。
    public struct NoteQuestionTarget: Equatable, Sendable {
        public let id: String, label: String, number: Int
        public init(id: String, label: String, number: Int) { self.id = id; self.label = label; self.number = number }
    }

    /// 打开的一条对话；`token` 每次打开都换，同一条对话再点一次也重新载入。
    public struct ChatTarget: Equatable, Sendable {
        public let token = UUID()
        public let sessionID: String?
        public let draft: String?
        /// 小绘在首页说的那句话：画在对话最前面，用户的第一条消息带上它的 id。
        public var nudge: HomeNudge?
        /// 带着面经里的这道题，进来就问。
        public var note: NoteQuestionTarget?
    }

    // MARK: 状态

    /// 只经 `select` / `jump` 改：未登录时停在首页（整窗是登录页）。
    public private(set) var section: WorkspaceSection = .home
    public private(set) var chat: ChatTarget?

    /// 整窗反馈页。
    public var feedbackShown = false
    /// 会员中心铺在内容区，盖住当前栏目，侧栏还在；切到别的栏目就关。
    public var plansPresented = false
    /// 打开时停在哪个标签：nil 会员方案，pack 积分充值，credits 积分明细，invite 邀请好友。
    public private(set) var plansTab: String?
    /// 每次打开都加一：会员中心已经开着时，靠它换到新要求的标签。
    public private(set) var plansOpened = 0

    /// 账号栏目里是否停在求职画像页；离开账号栏目就复位。
    public var careerProfile = false

    // 带去目标页的一次性意图
    public var focusResumeID: String?
    public var editResumeID: String?
    /// 打开「我的简历」并直接开始新建
    public var createResume = false
    public var openJob: JobTarget?
    public var openApplication: String?
    /// 和 `openApplication` 一起设：打开那条投递后直接进资料页（"" 为全部场次）。
    public var openMaterials: String?
    public var openDataset: String?
    /// 到投递看板后直接打开导入岗位。
    public var openImport = false
    public var mockFocus: PracticeFocus?
    public var mockSession: String?
    public var mockPlan: MockPracticePlan?
    public var mockApplication: String?
    public var mockNote: MockNoteTarget?
    /// 到模拟面试后直接看全部面试记录。
    public var openMockRecords = false
    /// 到面经题库后打开的面经；"" 为题库首页。
    public var openNote: String?
    /// 打开题库首页时先选好的方向。
    public var openNotesDirection: String?
    /// 到首页后直接打开知识图谱。
    public var openGraph = false
    public var openPoolJob: String?

    @ObservationIgnored private var account: String?
    /// 上一个登录过的账号；登录失效后用它判断重新登录的是不是同一个人。
    @ObservationIgnored private var lastAccount: String?

    public init() {}

    // MARK: 动作

    /// 登录状态变了就调：退出或换了账号，回首页并清掉上一个账号留下的对话、简历和待打开的内容。
    /// 反馈页在登录失效时留着（里面可能有没写完的反馈），登录成另一个账号才关。
    public func update(account next: String?) {
        guard next != account else { return }
        let hadAccount = account != nil
        account = next
        if let next {
            if let lastAccount, lastAccount != next { feedbackShown = false }
            lastAccount = next
        }
        guard hadAccount else { return }
        reset()
    }

    /// 切到一栏。未登录时留在原处。返回是否切过去了。
    @discardableResult
    public func select(_ target: WorkspaceSection) -> Bool {
        guard account != nil || target == .home else { return false }
        section = target
        plansPresented = false
        if target != .account { careerProfile = false }
        return true
    }

    /// 打开一处内容。未登录时不留下意图，免得登录后在别的页面突然冒出来。
    public func jump(_ target: Jump) {
        switch target {
        case .plans: openPlans(nil)
        case .packs: openPlans("pack")
        case .credits: openPlans("credits")
        case .invite: openPlans("invite")
        case .feedback: feedbackShown = true
        case .section(let value): select(value)
        case .chat(let id): if select(.assistant) { chat = ChatTarget(sessionID: id, draft: nil) }
        case .draft(let text): if select(.assistant) { chat = ChatTarget(sessionID: nil, draft: String(text.prefix(4000))) }
        case .talk(let nudge): if select(.assistant) { chat = ChatTarget(sessionID: nil, draft: nil, nudge: nudge) }
        case .editResume(let id): if select(.resumes) { editResumeID = id }
        case .newResume: if select(.resumes) { editResumeID = nil; createResume = true }
        case .careerProfile: if select(.account) { careerProfile = true }
        case .importJob: if select(.jobs) { openImport = true }
        case .application(let id): if select(.jobs) { openApplication = id; openMaterials = nil }
        case .materials(let id, let session): if select(.jobs) { openApplication = id; openMaterials = session ?? "" }
        case .job(let value): if select(.jobs) { openJob = value }
        case .note(let id): if select(.notes) { openNote = id ?? "" }
        case .notes(let direction): if select(.notes) { openNotesDirection = direction; openNote = "" }
        case .graph: if select(.home) { openGraph = true }
        case .mockNote(let note): if select(.mock) { mockNote = note }
        case .mockRecords: if select(.mock) { openMockRecords = true }
        case .askNote(let question): if select(.assistant) { chat = ChatTarget(sessionID: nil, draft: nil, note: question) }
        case .poolJob(let id): if select(.opportunities) { openPoolJob = id }
        case .dataset(let id): if select(.datasets) { openDataset = id }
        case .mock(let focus): if select(.mock) { mockFocus = focus }
        case .mockSession(let id): if select(.mock) { mockSession = id }
        case .mockPractice(let plan): if select(.mock) { mockPlan = plan }
        case .mockFor(let id): if select(.mock) { mockApplication = id }
        }
    }

    private func openPlans(_ tab: String?) {
        plansTab = tab; plansOpened += 1; plansPresented = true
    }

    /// 对话被删掉：正开着的就是它时回首页（`id` 为 nil 表示当前这条）。
    public func chatDeleted(_ id: String? = nil) {
        guard chat != nil, id == nil || chat?.sessionID == id else { return }
        chat = nil
        section = .home
    }

    private func reset() {
        section = .home
        chat = nil
        plansPresented = false; plansTab = nil; careerProfile = false
        focusResumeID = nil; editResumeID = nil; createResume = false
        openJob = nil; openApplication = nil; openMaterials = nil; openDataset = nil; openImport = false
        mockFocus = nil; mockSession = nil; mockPlan = nil; mockApplication = nil; mockNote = nil; openMockRecords = false
        openNote = nil; openNotesDirection = nil; openGraph = false; openPoolJob = nil
    }
}

/// 复盘报告「练这几题 / 练这一处」带来的内容（Web `practicePlan.ts`）。
public struct MockPracticeItem: Equatable, Sendable {
    public var label: String
    public var question: String
    public var signals: [String]
    public var note: String?
    public var tag: String?
    /// 上次到哪
    public var last: String
    /// 这次要到
    public var goal: String
    /// 重练的是哪场的哪一题（mock|real:场次:题号），复盘按它比“上次”的分
    public var source: String?
    /// 为什么练这一题（`MockStart.Item.basis`）
    public var basis: String?

    public init(label: String, question: String, signals: [String], note: String? = nil, tag: String? = nil, last: String, goal: String, source: String? = nil, basis: String? = nil) {
        self.label = label; self.question = question; self.signals = signals; self.note = note; self.tag = tag
        self.last = last; self.goal = goal; self.source = source; self.basis = basis
    }
}

public struct MockPracticePlan: Equatable, Sendable {
    public var back: String
    public var items: [MockPracticeItem]
    public var applicationID: String?
    public var interviewType: String?
    public var difficulty: String?
    public var mode: String?
    public var resumeID: String?

    public init(back: String, items: [MockPracticeItem], applicationID: String? = nil, interviewType: String? = nil, difficulty: String? = nil,
                mode: String? = nil, resumeID: String? = nil) {
        self.back = back; self.items = items; self.applicationID = applicationID; self.interviewType = interviewType
        self.difficulty = difficulty; self.mode = mode; self.resumeID = resumeID
    }
}
