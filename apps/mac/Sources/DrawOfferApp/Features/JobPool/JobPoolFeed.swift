import DrawOfferCore
import SwiftUI

/// 一种看法已取到的列表：岗位按游标翻页，公司按页码翻页。
struct PoolList {
    let key: String
    var items: [JSONValue]
    var cursor: String?
    var page: Int?
    var hasMore: Bool { cursor != nil || page != nil }
}

/// 一页岗位列表的条件与数据：广场一份，进过的每家公司各一份（条件里带公司）。
/// 看详情时它还在，回来时条件、已翻到的页都不变。
@MainActor @Observable final class PoolFeed {
    var plaza: PoolPlaza
    /// 推荐流的种子：这一份列表里固定，看完详情回来顺序不变
    @ObservationIgnored private let seed = JobPool.newSeed()
    private var debounced: String
    /// tab 数字与智能推荐说明；新数字到之前保留旧的，tab 不闪空
    private(set) var counts: JSONValue?
    private(set) var countsLoading = true
    private var list: PoolList?
    private var failedKey: String?
    private var loadingKey: String?
    private var moreFailedKey: String?
    private var revision = 0

    init(_ plaza: PoolPlaza = PoolPlaza()) { self.plaza = plaza; debounced = PoolPlaza.keyword(plaza.q) }

    var typed: String { PoolPlaza.keyword(plaza.q) }
    /// 停止输入 300ms 后的关键词；清空立即生效
    var keyword: String { typed.isEmpty ? "" : debounced }
    private var pending: Bool { typed != keyword }
    private var filterQuery: [String: String] { plaza.filter(keyword: keyword) }
    private var listQuery: [String: String] {
        plaza.mode == .job ? plaza.listQuery(keyword: keyword, seed: seed)
            : filterQuery.merging(["page_size": "\(JobPool.companyPageSize)"]) { $1 }
    }
    var countsKey: String? { pending ? nil : ReadCache.key(path: "", query: filterQuery) }
    var listKey: String? { pending ? nil : "\(plaza.mode.rawValue)#\(revision)#" + ReadCache.key(path: "", query: listQuery) }

    /// 当前条件的列表；还没到时为 nil
    var data: PoolList? { list?.key == listKey && listKey != nil ? list : nil }
    var failed: Bool { listKey != nil && failedKey == listKey }
    var loadingMore: Bool { loadingKey != nil && loadingKey == listKey }
    var moreFailed: Bool { moreFailedKey != nil && moreFailedKey == listKey }
    /// 数字还没到时为 nil
    var intent: PoolIntent? { counts.map { PoolIntent($0["intent"]) } }

    func retry() { revision += 1 }
    func clear() { plaza = plaza.cleared() }

    func patch(_ id: String, _ key: String, _ value: String) {
        guard let items = list?.items, let index = items.firstIndex(where: { $0.text("id") == id }) else { return }
        list?.items[index] = items[index].with(key, .string(value))
    }

    func settleKeyword() async {
        let next = typed
        guard next != debounced else { return }
        if !next.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        if !Task.isCancelled { debounced = next }
    }

    func loadCounts(_ api: any APIClient) async {
        guard let key = countsKey else { return }
        countsLoading = true
        let value = try? await api.careerRequest(path: "/api/job-pool/count", method: "GET", query: filterQuery, body: nil)
        guard !Task.isCancelled, key == countsKey else { return }
        if let value { counts = value }
        countsLoading = false
    }

    func loadFirst(_ api: any APIClient) async {
        guard let key = listKey, list?.key != key else { return }
        failedKey = nil; loadingKey = nil; moreFailedKey = nil
        let jobs = plaza.mode == .job
        do {
            let page = try await api.careerRequest(path: path, method: "GET", query: jobs ? listQuery : listQuery.merging(["page": "1"]) { $1 }, body: nil)
            guard key == listKey else { return }
            list = PoolList(key: key, items: page["items"]?.items ?? [], cursor: jobs ? page.text("next_cursor").nonEmptyValue : nil,
                            page: jobs ? nil : Self.nextPage(1, page))
        }
        catch is CancellationError {}
        catch { if !Task.isCancelled, key == listKey { failedKey = key } }
    }

    func loadMore(_ api: any APIClient) async {
        guard let current = data, current.hasMore, loadingKey != current.key else { return }
        loadingKey = current.key; moreFailedKey = nil
        defer { if loadingKey == current.key { loadingKey = nil } }
        var query = listQuery
        if let cursor = current.cursor { query["cursor"] = cursor }
        if let page = current.page { query["page"] = "\(page)" }
        do {
            let page = try await api.careerRequest(path: path, method: "GET", query: query, body: nil)
            guard var latest = list, latest.key == current.key, latest.cursor == current.cursor, latest.page == current.page else { return }
            let known = Set(latest.items.map { $0.text("id") })
            latest.items += (page["items"]?.items ?? []).filter { !known.contains($0.text("id")) }
            if current.cursor != nil { latest.cursor = page.text("next_cursor").nonEmptyValue }
            if let number = current.page { latest.page = Self.nextPage(number, page) }
            list = latest
        } catch { if list?.key == current.key { moreFailedKey = current.key } }
    }

    private var path: String { plaza.mode == .job ? "/api/job-pool" : "/api/job-pool/by-company" }
    private static func nextPage(_ number: Int, _ page: JSONValue) -> Int? {
        JobPool.nextPage(number, pageSize: page["page_size"]?.integer ?? JobPool.companyPageSize, total: page["total"]?.integer ?? 0)
    }
}

/// 岗位广场这次打开期间共用的东西：广场与各公司页的列表、页头数字、全部方向。
@MainActor @Observable final class PoolShelf {
    let plaza = PoolFeed()
    private var companies: [String: PoolFeed] = [:]
    private(set) var summary: PoolSummary? = SavedSummary.read()?.value
    private(set) var summaryFailed = false
    private(set) var categories: [String] = []
    private(set) var groups: [PoolCategoryGroup] = []
    private(set) var categoriesLoading = true

    func company(_ id: String) -> PoolFeed? { companies[id] }

    /// 打开公司页：`plaza` 为 nil 时接着上次在这家公司选的条件。
    func openCompany(_ id: String, _ plaza: PoolPlaza?) {
        if plaza == nil, companies[id] != nil { return }
        var next = plaza ?? PoolPlaza()
        next.companyID = id
        companies[id] = PoolFeed(next)
    }

    /// 加入或下线后，广场和公司页的列表一起改。
    func patch(_ id: String, _ key: String, _ value: String) {
        for feed in [plaza] + Array(companies.values) { feed.patch(id, key, value) }
    }

    /// 页头数字与方向列表都是附加信息：失败时不显示；数字有上次的就继续用上次的，5 分钟内不重读。
    func load(_ api: any APIClient) async {
        async let numbers: Void = loadSummary(api)
        async let directions: Void = loadCategories(api)
        _ = await (numbers, directions)
    }

    private func loadSummary(_ api: any APIClient) async {
        if let saved = SavedSummary.read(), Date().timeIntervalSince(saved.at) < 300 { summary = saved.value; return }
        do {
            let value = try await api.send(JobPoolAPI.summary())
            summary = value
            SavedSummary(at: Date(), value: value).write()
        } catch { if !Task.isCancelled, summary == nil { summaryFailed = true } }
    }

    private func loadCategories(_ api: any APIClient) async {
        guard categories.isEmpty else { return }
        let value = try? await api.careerRequest(path: "/api/job-pool/filters", method: "GET", query: [:], body: nil)
        guard !Task.isCancelled else { return }
        categories = JobPool.sortCategories((value?["categories"]?.items ?? []).compactMap(\.stringValue))
        groups = (value?["category_groups"]?.items ?? []).map(PoolCategoryGroup.init)
        categoriesLoading = false
    }
}

/// 上次读到的页头数字，只在北京时间同一天内有效（「今日新增」过了零点就不对了）。
private struct SavedSummary: Codable {
    static let key = "drawoffer.pool-summary:v1"
    let at: Date
    let value: PoolSummary

    static func read() -> SavedSummary? {
        guard let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode(SavedSummary.self, from: data),
              Beijing.calendar.isDate(saved.at, inSameDayAs: Date()) else { return nil }
        return saved
    }
    func write() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}

extension View {
    /// 按条件变化取数字和列表。
    func poolFeed(_ feed: PoolFeed) -> some View { modifier(PoolFeedLoader(feed: feed)) }
}

private struct PoolFeedLoader: ViewModifier {
    @Environment(SessionStore.self) private var session
    let feed: PoolFeed
    func body(content: Content) -> some View {
        content
            .task(id: feed.typed) { await feed.settleKeyword() }
            .task(id: feed.countsKey) { await feed.loadCounts(session.api) }
            .task(id: feed.listKey) { await feed.loadFirst(session.api) }
    }
}
