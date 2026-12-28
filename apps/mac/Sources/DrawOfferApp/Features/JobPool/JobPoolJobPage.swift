import SwiftUI
import DrawOfferCore

/// 岗位广场 C · 岗位详情（Web `JobView`；macOS 稿 01.13–01.17、01.20、01.21）：
/// 左侧标题、标签与正文（正文区单独滚动），右侧简历匹配、公司、同方向岗位，底部固定「加入求职进程」「去官网投递」与投递截止。
struct JobPoolJob: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let jobID: String
    let shelf: PoolShelf
    /// 从哪家公司的页面点进来的
    let fromCompany: String?
    let root: () -> Void
    /// 第二个参数为 nil 时接着上次在那家公司选的条件
    let openCompany: (String, PoolPlaza?) -> Void
    let backToCompany: () -> Void
    let openJob: (String) -> Void
    /// 带着一个方向回到广场
    let openCategory: (String) -> Void
    let openApplication: (String) -> Void

    @State private var job: JSONValue?
    @State private var state = "loading"
    @State private var company: JSONValue?
    @State private var companyLoading = true
    @State private var related: [PoolJob] = []
    @State private var relatedLoading = true
    @State private var relatedTotal: Int?
    @State private var relatedTotalLoading = true
    @State private var revision = 0
    @State private var join = PoolJoin()
    @State private var match: PoolJobMatch?
    @State private var matchState = MatchState.loading

    private enum MatchState { case loading, ready, failed, hidden }

    var body: some View {
        Group {
            switch state {
            case "missing":
                V3Page(top: 38) {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolCrumbs(back: root, current: "岗位不存在")
                        PoolState(title: "没有找到这个岗位", message: "岗位可能已被移除，或链接不完整。", width: 314, stage: 96,
                                  art: { PoolUnavailableArt(tag: "链接已失效") }) {
                            Button("返回岗位广场", action: root).buttonStyle(PoolGhostStyle())
                        }
                    }
                }
            case "error":
                V3Page(top: 38) {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolCrumbs(back: root, current: "岗位详情")
                        PoolError(title: "岗位详情暂时无法加载", message: "网络不稳定或服务暂时不可用，稍后重试即可。") { revision += 1 }
                    }
                }
            default:
                if let job { detail(job) }
                else { V3Loading("正在加载岗位详情…", retry: { revision += 1 }).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
        }
        .task(id: revision) { await load() }
        .modifier(PoolJoinFeedback(join: join, open: openApplication, retry: { job in Task { await joinJob(job) } }))
    }

    private func detail(_ job: JSONValue) -> some View {
        let companyID = job["company"]?.text("id") ?? ""
        let companyName = job["company"]?.text("name") ?? ""
        return GeometryReader { proxy in
            let gutter = V3Page<EmptyView>.gutter(card: proxy.size.width), split = V3Page<EmptyView>.split(card: proxy.size.width)
            VStack(alignment: .leading, spacing: 0) {
                if fromCompany == companyID { PoolCrumbs(label: companyName, back: backToCompany, current: job.text("title")) }
                else { PoolCrumbs(back: root, trail: [(companyName, { openCompany(companyID, nil) })], current: job.text("title")) }
                HStack(alignment: .top, spacing: split.gap) {
                    main(job, companyName: companyName).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    side(job, companyID: companyID, companyName: companyName).frame(width: split.side).frame(maxHeight: .infinity)
                }
            }
            .padding(.horizontal, gutter).pageTop(38).padding(.bottom, 28)
        }
    }

    // MARK: 左栏

    private func main(_ job: JSONValue, companyName: String) -> some View {
        let closed = job.text("availability_status") == "closed"
        let sections = JobPool.body(job)
        return VStack(alignment: .leading, spacing: 0) {
            poolTitle(job).font(V3.sans(28, weight: .medium)).foregroundStyle(V3.txt).lineHeight(28, 40, .system)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 20)
            tags(job, closed: closed).padding(.top, 10)
            if !closed && job.text("availability_status") == "missing" {
                PoolNote(text: "本轮同步未发现该岗位，暂时保留；请到官网确认招聘状态。", icon: true).padding(.top, 16)
            }
            if sections.isEmpty {
                emptyBody(companyName: companyName, source: URL(string: job.text("source_url")))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { _, section in bodySection(section) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 12).padding(.bottom, 4)
                }
            }
            sourceNote(companyName)
        }
    }

    /// 来源说明固定在栏底，不随正文滚动。
    private func sourceNote(_ companyName: String) -> some View {
        Text("内容同步自\(companyName)招聘官网，投递要求与最新状态以官网为准。").font(V3.sans(12)).foregroundStyle(V3.fnt).padding(.top, 20)
    }

    /// 📍城市 | 招聘类型 | 方向 | 学历 | 今日新增（已下线时写「已从官网下线」）。
    private func tags(_ job: JSONValue, closed: Bool) -> some View {
        let education = job.text("education").nonEmptyValue ?? JobPool.attribute(job, "education_requirement")
        var parts: [AnyView] = [AnyView(HStack(spacing: 3) {
            SideIconView(icon: .pin, size: 12)
            Text(JobPool.cities(job).joined(separator: "、").nonEmptyValue ?? "地点未标明")
        }.foregroundStyle(V3.txt).fontWeight(.medium))]
        for tag in [JobPool.jobType(job), job.text("category"), education ?? ""] where !tag.isEmpty { parts.append(AnyView(Text(tag))) }
        if closed { parts.append(AnyView(Text("已从官网下线").foregroundStyle(V3.fnt))) }
        else if JobPool.isToday(job.text("new_at")) { parts.append(AnyView(Text("今日新增").foregroundStyle(V3.blue))) }
        return PoolMetaLine(parts: parts).font(V3.sans(14)).foregroundStyle(V3.sub).frame(height: 22)
    }

    private func bodySection(_ section: JobPool.Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(section.title).font(V3.sans(15, weight: .semibold)).foregroundStyle(V3.txt).frame(height: 22)
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { index, block in
                let underHead = index > 0 && section.blocks[index - 1].isHeading
                switch block {
                case .heading(let text):
                    Text(text).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, index == 0 ? 12 : 16)
                case .paragraph(let line):
                    paragraph(line).padding(.top, underHead ? 4 : 10)
                case .points(let points, let from):
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                            HStack(alignment: .top, spacing: 0) {
                                Text(String(format: "%02d", from + index)).font(V3.number(12, weight: .regular)).foregroundStyle(V3.fnt2)
                                    .frame(width: 26, alignment: .leading).padding(.top, 4)
                                paragraph(point)
                            }
                        }
                    }.padding(.top, underHead ? 8 : 12)
                case .pairs(let pairs):
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                            HStack(alignment: .firstTextBaseline, spacing: 20) {
                                Text(pair.label).font(V3.sans(13.5)).foregroundStyle(V3.fnt).frame(width: 84, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(pair.value).font(V3.sans(14)).foregroundStyle(V3.txt).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                            }.padding(.vertical, 2)
                        }
                    }.padding(.top, underHead ? 4 : 12)
                }
            }
        }
        .padding(.top, 28)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(V3.sans(14)).foregroundStyle(Color(hex: 0x3A3A36)).lineSpacing(7).textSelection(.enabled)
            .frame(minHeight: 24).fixedSize(horizontal: false, vertical: true)
    }

    /// 01.11：官网只填了占位符，正文区居中说明并指去官网。
    private func emptyBody(companyName: String, source: URL?) -> some View {
        VStack(spacing: 0) {
            Text("官网暂未提供岗位正文").font(V3.serif(22)).foregroundStyle(V3.txt).frame(height: 32)
            Text("该岗位在\(companyName)招聘官网仅填写了占位符，暂未公开具体职责与任职要求。部分企业会通过海报图片或附件说明详情，建议前往官网核对最新信息。")
                .font(V3.sans(15)).foregroundStyle(V3.fnt).lineSpacing(25 - 15 * 1.2).multilineTextAlignment(.center)
                .frame(maxWidth: 460).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            if let source {
                Link(destination: source) { Text("前往\(companyName)招聘官网查看 ↗") }.font(V3.sans(15, weight: .medium)).foregroundStyle(V3.blue).padding(.top, 18)
            }
        }
        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
    }

    // MARK: 右栏

    private func side(_ job: JSONValue, companyID: String, companyName: String) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if matchState != .hidden { matchBlock }
                    companyBlock(job, companyID: companyID, companyName: companyName)
                    relatedBlock(job)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            actions(job)
        }
        .padding(.top, 30)
    }

    /// 简历匹配：进详情就用默认简历（或求职画像）在后端现算一份，不扣积分。
    private var matchBlock: some View {
        let result = matchState == .ready ? match : nil
        let shown = result?.match?.ready == true ? result?.match : nil
        let note = matchState == .failed ? "匹配度读取失败，请刷新页面重试。" : result?.note
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("简历匹配").font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22).help(matchSource(result))
                Spacer(minLength: 8)
                if result?.needsResume == true { matchLink("去创建简历 ›") { router?.jump(.section(.resumes)) } }
                else if let id = result?.resumeID, result?.match != nil { matchLink("按 JD 优化简历 ›") { router?.jump(.editResume(id)) } }
            }
            PoolMatchRing(score: shown?.score, busy: matchState == .loading).padding(.top, 14).frame(maxWidth: .infinity)
            if let note {
                Text(note).font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 21).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.top, 12)
            }
            if let shown, !shown.hits.isEmpty || !shown.gaps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !shown.hits.isEmpty { matchRow("已覆盖", shown.hits) }
                    if !shown.gaps.isEmpty { matchRow("还缺", shown.gaps) }
                }.padding(.top, 16)
            }
        }
        .padding(.bottom, 20).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }.padding(.bottom, 24)
        .accessibilityElement(children: .contain).accessibilityLabel("简历匹配")
    }

    /// 悬停标题时说明分数按哪份算的。
    private func matchSource(_ result: PoolJobMatch?) -> String {
        guard let result else { return "" }
        if result.resumeID != nil { return "\(result.linked ? "投递简历" : "默认简历") · \(result.resumeTitle)" }
        return result.byProfile ? "求职画像" : ""
    }

    private func matchLink(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action).buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.blue).pointingHandCursor()
    }

    private func matchRow(_ label: String, _ words: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(V3.fnt).frame(width: 52, alignment: .leading)
            Text(PoolJobMatch.words(words)).foregroundStyle(V3.txt).lineSpacing(21 - 13 * 1.2).fixedSize(horizontal: false, vertical: true)
        }.font(V3.sans(13))
    }

    private func companyBlock(_ job: JSONValue, companyID: String, companyName: String) -> some View {
        let industry = company?.text("industry") ?? ""
        let hot = Array(((company?["city_counts"]?.items ?? []).map { $0.text("name") }.nonEmptyArray
                         ?? (company?["cities"]?.items ?? []).compactMap(\.stringValue)).prefix(5))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PoolLogo(name: companyName, url: company?.text("logo_url").nonEmptyValue ?? job["company"]?.text("logo_url") ?? "", size: 36, filled: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(companyName).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 21)
                    if companyLoading { V3Skeleton(width: 56, height: 10, radius: 3).frame(height: 19) }
                    else if !industry.isEmpty { Text(industry).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 19) }
                }
            }
            if companyLoading {
                HStack(spacing: 12) { Text("热招城市").foregroundStyle(V3.fnt); V3Skeleton(width: 132, height: 11, radius: 3) }.font(V3.sans(13)).frame(height: 21)
            } else if !hot.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("热招城市").foregroundStyle(V3.fnt)
                    Text(hot.joined(separator: "、")).foregroundStyle(V3.txt).fixedSize(horizontal: false, vertical: true)
                }.font(V3.sans(13))
            }
            Button { openCompany(companyID, PoolPlaza()) } label: { Text("查看\(companyName)全部岗位 ›") }
                .buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.blue).pointingHandCursor()
        }
        .padding(.bottom, 28).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
    }

    /// 同方向岗位：内容相近的三个别家岗位；「全部 N 个」带着这个方向回到广场（「其他」不算同方向，没有这个链接）。
    @ViewBuilder private func relatedBlock(_ job: JSONValue) -> some View {
        let category = job.text("category")
        if !category.isEmpty && (relatedLoading || !related.isEmpty) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("同方向岗位").font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                    Spacer(minLength: 8)
                    if relatedTotalLoading { V3Skeleton(width: 64, height: 11, radius: 3) }
                    else if category != JobPool.catchAllCategory {
                        Button { openCategory(category) } label: { Text("全部\(relatedTotal.map { $0 > 0 ? " \(JobPool.grouped($0)) 个" : "" } ?? "") ›") }
                            .buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.blue).pointingHandCursor()
                    }
                }.padding(.top, 24).padding(.bottom, 4)
                if relatedLoading {
                    ForEach([0.78, 0.70, 0.62], id: \.self) { ratio in
                        VStack(alignment: .leading, spacing: 4) {
                            V3Skeleton(width: 300 * ratio, height: 13, radius: 3).frame(height: 20)
                            V3Skeleton(width: 300 * (ratio - 0.2), height: 11, radius: 3).frame(height: 18)
                        }.padding(.vertical, 10)
                    }.accessibilityElement(children: .ignore).accessibilityLabel("正在加载同方向岗位…")
                } else {
                    ForEach(related) { item in
                        Button { openJob(item.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text([item.title, item.department ?? ""].filter { !$0.isEmpty }.joined(separator: " - "))
                                    .font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 20)
                                Text([item.company.name, item.locations.cities.first ?? "", item.recruitment,
                                      JobPool.relative(item.publishedAt ?? "")].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18)
                            }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.accessibilityElement(children: .contain).accessibilityLabel("同方向岗位")
        }
    }

    private func actions(_ job: JSONValue) -> some View {
        let closed = job.text("availability_status") == "closed"
        let joined = job.text("joined_application_id").nonEmptyValue
        let deadline = job.text("deadline").nonEmptyValue ?? JobPool.attribute(job, "deadline")
        return VStack(spacing: 10) {
            if let joined {
                Button { openApplication(joined) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                        Text("已加入求职进程 · 去投递看板")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(V3.sans(14, weight: .medium)).foregroundStyle(Color(hex: 0x2E8B4E))
                    .frame(maxWidth: .infinity).frame(height: 40).background(V3.greenSoft, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain)
            } else if closed {
                Text("岗位已从官网下线").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.fnt)
                    .frame(maxWidth: .infinity).frame(height: 40).background(V3.field, in: Capsule())
            } else {
                Button { Task { await joinJob(job) } } label: {
                    Text(join.joiningID == job.text("id") ? "正在加入…" : "加入求职进程").font(V3.sans(14, weight: .medium)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40).background(V3.txt, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).disabled(join.joiningID != nil).opacity(join.joiningID != nil ? 0.6 : 1)
            }
            if let url = URL(string: job.text("source_url")) {
                Link(destination: url) {
                    Text("去官网投递 ↗").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(maxWidth: .infinity).frame(height: 40)
                        .background(.white, in: Capsule()).overlay(Capsule().stroke(V3.cl)).contentShape(Capsule())
                }.buttonStyle(.plain)
            }
            if let deadline, !closed, let parsed = JobPool.deadline(deadline) { deadlineText(parsed) }
        }
    }

    /// 「11月30日截止，还剩 48 天」：剩余天数橙色；已过期整行灰色。
    private func deadlineText(_ deadline: JobPool.Deadline) -> some View {
        let line: Text
        switch deadline {
        case .past(let date): line = Text("已于 \(date)截止").foregroundColor(V3.fnt)
        case .today: line = Text("今天截止").foregroundColor(V3.orange).fontWeight(.medium)
        case .left(let date, let days): line = Text("\(date)截止，") + Text("还剩 \(days) 天").foregroundColor(V3.orange).fontWeight(.medium)
        }
        return line.font(V3.sans(13)).foregroundStyle(V3.sub).frame(height: 20)
    }

    // MARK: 请求

    private func load() async {
        if job == nil { state = "loading" }
        do {
            let value = try await session.api.careerRequest(path: "/api/job-pool/\(jobID)", method: "GET", query: [:], body: nil)
            job = value; state = "ready"
        } catch is CancellationError { return }
        catch APIError.server(_, let code) where code == "JOB_POOL_NOT_FOUND" { state = "missing"; return }
        catch { state = "error"; return }
        // 右栏是附加信息：各读各的，失败时直接不显示。
        async let companyDone: Void = loadCompany()
        async let relatedDone: Void = loadRelated()
        async let totalDone: Void = loadRelatedTotal()
        async let matchDone: Void = loadMatch()
        _ = await (companyDone, relatedDone, totalDone, matchDone)
    }

    private func loadCompany() async {
        if let id = job?["company"]?.text("id").nonEmptyValue {
            company = try? await session.api.careerRequest(path: "/api/job-pool/companies/\(id)", method: "GET", query: [:], body: nil)
        }
        companyLoading = false
    }

    private func loadRelated() async {
        if job?.text("category").isEmpty == false {
            let items = (try? await session.api.send(JobPoolAPI.similar(jobID, limit: 3)))?.items ?? []
            related = Array(items.filter { $0.id != jobID }.prefix(3))
        }
        relatedLoading = false
    }

    private func loadRelatedTotal() async {
        if let category = job?.text("category").nonEmptyValue, category != JobPool.catchAllCategory {
            relatedTotal = (try? await session.api.careerRequest(path: "/api/job-pool/count", method: "GET", query: ["job_category": category], body: nil))?["total"]?.integer
        }
        relatedTotalLoading = false
    }

    private func loadMatch() async {
        matchState = .loading
        do { match = try await session.api.send(JobPoolAPI.match(jobID)); matchState = .ready }
        catch APIError.unauthorized { matchState = .hidden }
        catch { if !Task.isCancelled { matchState = .failed } }
    }

    private func joinJob(_ value: JSONValue) async {
        await join.join(value, api: session.api, open: openApplication,
            joined: { id, application in
                job = job?.with("joined_application_id", .string(application))
                shelf.patch(id, "joined_application_id", application)
            },
            closed: { id in
                job = job?.with("availability_status", .string("closed"))
                shelf.patch(id, "availability_status", "closed")
            })
    }
}

/// 匹配分圆环（Web `MatchRing`）：下方开口约 260° 的圆弧，低于 60 红、60–79 黄、80 及以上蓝；没有分数时只有底轨。
private struct PoolMatchRing: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let score: Int?
    let busy: Bool

    private struct Arc: Shape {
        var part: Double
        var animatableData: Double { get { part } set { part = newValue } }
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.addArc(center: CGPoint(x: 80, y: 72), radius: 64, startAngle: .degrees(130), endAngle: .degrees(130 + 260 * part), clockwise: false)
            return path
        }
    }

    private var color: Color { (score ?? 0) >= 80 ? V3.blue : (score ?? 0) >= 60 ? Color(hex: 0xD9A23A) : V3.red }

    var body: some View {
        let style = StrokeStyle(lineWidth: 6, lineCap: .round)
        let track = Arc(part: 1).stroke(V3.line, style: style)
        ZStack(alignment: .top) {
            if busy && !still {
                track.phaseAnimator([1, 0.45]) { view, value in view.opacity(value) } animation: { _ in .easeInOut(duration: 0.7) }
            } else { track }
            if let score, score > 0 { Arc(part: Double(min(100, score)) / 100).stroke(color, style: style) }
            VStack(spacing: 2) {
                Text(score.map(String.init) ?? "—").font(V3.number(40, weight: .bold)).foregroundStyle(V3.txt).frame(height: 48)
                Text("匹配度").font(V3.sans(13)).foregroundStyle(V3.fnt).frame(height: 18)
            }.padding(.top, 46)
        }
        .frame(width: 160, height: 140, alignment: .top)
        .accessibilityElement(children: .ignore).accessibilityLabel(score.map { "匹配度 \($0) 分" } ?? "暂无匹配度")
    }
}

private extension Array {
    var nonEmptyArray: [Element]? { isEmpty ? nil : self }
}
