/// 导航标识保持兼容；客户端入口以 origin/dev 的 V3Shell 工作区侧栏为准。
public enum WorkspaceSection: String, CaseIterable, Identifiable, Sendable {
    case home, resumes, templates, jobs, schedule, mock, notes, opportunities, datasets, account, assistant

    public var id: String { rawValue }

    /// 侧栏主导航（账号页从底部账号入口进入，AI 对话从“新建对话”与最近对话进入）。
    public static let sidebar: [WorkspaceSection] = [.home, .resumes, .templates, .jobs, .schedule, .mock, .notes, .opportunities, .datasets]

    public var title: String {
        switch self {
        case .home: "首页"
        case .resumes: "我的简历"
        case .templates: "简历模板"
        case .jobs: "投递看板"
        case .schedule: "面试日程"
        case .mock: "模拟面试"
        case .notes: "面经题库"
        case .opportunities: "岗位广场"
        case .datasets: "资料库"
        case .account: "账号设置"
        case .assistant: "AI 对话"
        }
    }
}
