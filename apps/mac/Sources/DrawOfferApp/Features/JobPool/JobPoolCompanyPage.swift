import SwiftUI
import DrawOfferCore

/// 岗位广场 B · 公司页（Web `CompanyView`；macOS 稿 01.11、01.12）：返回条 → 公司头（Logo、行业、官网、在招总数）
/// → 与广场同一条工具栏和筛选弹层 → 同一种岗位行（不重复写公司）。
struct JobPoolCompany: View {
    @Environment(SessionStore.self) private var session
    let companyID: String
    let feed: PoolFeed
    let shelf: PoolShelf
    let root: () -> Void
    let browseCompanies: () -> Void
    let openJob: (String) -> Void
    let openApplication: (String) -> Void
    let openCareerProfile: () -> Void

    @State private var company: JSONValue?
    @State private var state = "loading"
    @State private var revision = 0

    private var name: String { company?.text("name") ?? "" }
    /// 这家公司一个在招岗位都没有：不放统计和工具栏，只留公司信息和空状态
    private var noOpenings: Bool { !feed.plaza.filtered && feed.data?.items.isEmpty == true }

    var body: some View {
        Group {
            switch state {
            case "missing":
                V3Page(top: 38) {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolCrumbs(back: root, current: "公司不存在")
                        PoolState(title: "没有找到这家公司", message: "公司可能已不再收录，或链接不完整。", width: 314, stage: 96,
                                  art: { PoolUnavailableArt(tag: "链接已失效") }) {
                            Button("返回岗位广场", action: root).buttonStyle(PoolGhostStyle())
                        }
                    }
                }
            case "loading":
                V3Loading("正在加载公司…", retry: { revision += 1 }).frame(maxWidth: .infinity, maxHeight: .infinity)
            default: page
            }
        }
        .task(id: revision) { await load() }
        .poolFeed(feed)
    }

    private var page: some View {
        PoolPage(top: 38) {
            VStack(alignment: .leading, spacing: 0) {
                PoolCrumbs(back: root, current: name.isEmpty ? "公司" : name)
                head.padding(.top, 20)
                if !noOpenings {
                    PoolToolbar(feed: feed, shelf: shelf, company: company, searchWidth: 210,
                                placeholder: name.isEmpty ? "搜索本公司岗位" : "搜索\(name)的岗位", openCareerProfile: openCareerProfile).padding(.top, 20)
                }
                PoolJobList(feed: feed, shelf: shelf, hideCompany: true, openJob: openJob, openApplication: openApplication) {
                    if feed.plaza.filtered { PoolNoMatch(feed: feed) } else {
                        PoolState(title: "这家公司暂无在招岗位", message: "官网发布新岗位后会同步到这里。", art: { PoolEmptyArt(summary: name) }) {
                            Button("浏览其他公司", action: browseCompanies).buttonStyle(V3ButtonStyle(kind: .dark, height: 36))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var head: some View {
        if let company {
            HStack(spacing: 24) {
                HStack(spacing: 14) {
                    PoolLogo(name: name, url: company.text("logo_url"), size: 48)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(V3.serif(28)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 36).accessibilityAddTraits(.isHeader)
                        HStack(spacing: 10) {
                            if let industry = company.text("industry").nonEmptyValue { V3Chip(label: industry, height: 20, size: 12) }
                            if let careers = company.text("careers_url").nonEmptyValue, let url = URL(string: careers) {
                                Link(destination: url) {
                                    HStack(spacing: 3) { Text(JobPool.host(careers)); Image(systemName: "arrow.up.right.square").font(.system(size: 10)) }
                                }.font(V3.sans(13)).foregroundStyle(V3.sub).buttonStyle(.plain).pointingHandCursor()
                            }
                        }.frame(height: 20)
                    }
                }
                Spacer(minLength: 0)
                if !noOpenings { PoolStats(count: company["open_count"]?.integer ?? 0, today: company["today_new"]?.integer ?? 0) }
            }
        } else {
            PoolNote(text: "公司信息暂时无法加载。") {
                Button("重试") { revision += 1 }.buttonStyle(.plain).font(V3.sans(12.5, weight: .medium)).foregroundStyle(V3.sub)
            }
        }
    }

    private func load() async {
        if company == nil, state != "error" { state = "loading" }
        do {
            company = try await session.api.careerRequest(path: "/api/job-pool/companies/\(companyID)", method: "GET", query: [:], body: nil)
            state = "ready"
        } catch is CancellationError {}
        catch APIError.server(_, let code) where code == "JOB_POOL_COMPANY_NOT_FOUND" { state = "missing" }
        catch { if !Task.isCancelled { state = "error" } }
    }
}

/// `.pool-figure`：在招总数，下面一行今日新增。
private struct PoolStats: View {
    let count: Int
    let today: Int
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(JobPool.grouped(count)).font(V3.number(28)).foregroundStyle(V3.txt)
                Text("个在招岗位").font(V3.sans(12.5)).foregroundStyle(V3.fnt)
            }.frame(height: 31)
            HStack(spacing: 5) {
                Circle().fill(today > 0 ? V3.blue : V3.fnt2).frame(width: 6, height: 6)
                Text("今日新增 \(JobPool.grouped(today))")
            }.font(V3.sans(12)).foregroundStyle(today > 0 ? V3.blue : V3.fnt).frame(height: 23)
        }.fixedSize()
    }
}
