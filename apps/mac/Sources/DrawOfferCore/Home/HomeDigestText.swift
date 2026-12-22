import Foundation

/// 日常首页上的文字（Web `home/DigestHome.tsx`）：结论全部来自后端 `digest`，这里只拼句子，不挑选也不排序。
public enum HomeDigestText {
    public static let statuses: [HomeMastery] = [.held, .partial, .weak, .none]

    public static func label(_ status: HomeMastery) -> String {
        switch status {
        case .held: "已掌握"
        case .partial: "待加强"
        case .weak: "未掌握"
        case .none, .unknown: "未练习"
        }
    }

    // MARK: 开场

    /// 开场句：有 14 天内的面试时写还有几天，否则写建议。
    public static func greeting(_ digest: HomeDigest) -> String {
        guard let focus = digest.focus else { return conclusion(digest) }
        let subject = "「\(focus.tech ?? focus.name)」"
        let unpractised = focus.reason == "unpractised"
        if let deadline = focus.deadline {
            return "距\(round(deadline.session))还有 \(deadline.days) 天，\(subject)\(unpractised ? "尚未练习" : "尚未达标")"
        }
        return subject + (unpractised ? "尚未练习，建议先练一次" : "尚未达标，建议优先补强")
    }

    /// 没有可补的知识点时的结论（开场句和主卡标题同一句）。
    public static func conclusion(_ digest: HomeDigest) -> String {
        digest.focusReason == "all_held" ? "已考察的知识点均已掌握" : "暂无可判断的知识点"
    }

    /// 开头是全角「时左边自带半个字的空白，整行往左收半个字和下一行对齐。
    public static func quoted(_ greeting: String) -> Bool { greeting.hasPrefix("「") }

    /// “基于 6 场面试、2 份简历、3 个在投岗位”；一项都没有时不写。
    public static func basis(_ basis: HomeDigest.Basis) -> String? {
        let parts = [basis.interviews > 0 ? "\(basis.interviews) 场面试" : nil, basis.resumes > 0 ? "\(basis.resumes) 份简历" : nil,
                     basis.jobs > 0 ? "\(basis.jobs) 个在投岗位" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : "基于 " + parts.joined(separator: "、")
    }

    // MARK: 主卡与纸片

    public static func eyebrow(_ focus: HomeDigest.Card?) -> String {
        join(["当前优先补强", focus?.deadline.map { "距\(round($0.session)) \($0.days) 天" }])
    }

    /// 主卡标题下的一段：平台写的总结；没有答题记录时说明原因；写好之前整段不出现（不贴题目原文）。
    public static func summary(_ digest: HomeDigest) -> String? {
        guard let focus = digest.focus else {
            return digest.focusReason == "all_held" ? "继续练习可以考察更多知识点。" : "完成一场模拟面试后，这里显示当前最需要补强的知识点。"
        }
        if focus.evidence != nil { return present(focus.note) }
        return focus.reason == "unpractised" ? "在投岗位要求这一项，目前还没有练习记录。" : "这一项尚未达标，目前没有可展示的答题记录。"
    }

    /// 出处：“模拟面试 · 12月9日 · 没讲到混合回收阶段”
    public static func source(_ evidence: HomeDigest.Evidence) -> String {
        let session = evidence.session
        return join([session.kind == .mock ? "模拟面试" : session.name.isEmpty ? "真实面试" : session.name, monthDay(session.date), evidence.errors.first])
    }

    /// 主卡底部：“考察 3 次，均未达标。星澜示例、云帆示例的岗位要求 JVM。”
    public static func focusFoot(_ focus: HomeDigest.Card) -> String {
        let names = companies(focus.requiredBy).prefix(3).joined(separator: "、")
        let required = names.isEmpty ? "" : "\(names)的岗位要求\(focus.tech.map { " " + $0 } ?? "")。"
        return asked(status: focus.status, asked: focus.asked, reached: focus.reached) + "。" + required
    }

    /// “考察 3 次，均未达标”；没考察过时只写状态。
    public static func asked(status: HomeMastery, asked: Int, reached: Int) -> String {
        if asked == 0 { return label(status) }
        if reached == 0 { return asked == 1 ? "考察 1 次，未达标" : "考察 \(asked) 次，均未达标" }
        return "考察 \(asked) 次，达标 \(reached) 次"
    }

    /// “星澜示例、云帆示例的岗位要求”；没有岗位要求时为空。
    public static func required(_ jobs: [String]) -> String? {
        let names = companies(jobs)
        return names.isEmpty ? nil : names.prefix(3).joined(separator: "、") + "的岗位要求"
    }

    /// 纸片底部左边：“考察 1 次，未掌握”
    public static func cardStatus(_ card: HomeDigest.Card) -> String {
        card.asked > 0 ? "考察 \(card.asked) 次，\(label(card.status))" : label(card.status)
    }

    // MARK: 图谱

    public static func graphHint(_ digest: HomeDigest) -> String? {
        let total = statuses.reduce(0) { $0 + (digest.mastery.totals[$1.rawValue] ?? 0) }
        guard total > 0 else { return nil }
        return "\(total) 个知识点 · \((digest.graph?.techs.count ?? 0) + (digest.graph?.hiddenTechs ?? 0)) 个技术"
    }

    // MARK: 可能考察

    public static func likelyTitle(_ likely: HomeDigest.Likely?) -> String { likely?.session != nil ? "下一场面试可能考察" : "在投岗位可能考察" }

    public static func likelyWhere(_ likely: HomeDigest.Likely) -> String {
        join([likely.job.company, likely.job.title, likely.session.map { "\($0.name) \(monthDay($0.date) ?? "")".trimmingCharacters(in: .whitespaces) }])
    }

    public static func likelyWhy(_ point: HomeDigest.Point) -> String {
        join([label(point.status), !point.requiredBy.isEmpty ? "岗位要求" + (point.tech.map { " " + $0 } ?? "") : point.asked > 0 ? "考察 \(point.asked) 次" : nil])
    }

    /// 预测的被问概率只给档位：数字看着比实际更精确。
    public static func chance(_ probability: Double) -> String { probability >= 0.6 ? "可能性高" : probability >= 0.3 ? "可能性中" : "可能性低" }

    // MARK: 掌握情况

    /// 一行右边的说明：“2 个在投岗位要求 · 星澜示例二面 12月15日”
    public static func rowNote(_ row: HomeDigest.Row) -> String {
        join([(row.required ?? 0) > 0 ? "\(row.required ?? 0) 个在投岗位要求" : nil, row.next.map { "\(round($0)) \(monthDay($0.date) ?? "")".trimmingCharacters(in: .whitespaces) }])
    }

    /// 悬停卡第二行：“未掌握 · 考察 3 次，均未达标”
    public static func tip(_ point: HomeDigest.Point) -> String {
        point.asked > 0 ? "\(label(point.status)) · \(asked(status: point.status, asked: point.asked, reached: point.reached))" : label(point.status)
    }

    // MARK: 小工具

    /// “12月9日”；日期读不出来时为空。
    public static func monthDay(_ iso: String?) -> String? {
        guard let parts = iso?.prefix(10).split(separator: "-"), parts.count == 3, parts[0].count == 4, let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        return "\(month)月\(day)日"
    }

    /// “快手二面”
    public static func round(_ session: HomeDigest.Session) -> String { (session.company ?? "") + session.name }

    /// 岗位名是“公司 · 职位”，只留公司，去重。
    static func companies(_ jobs: [String]) -> [String] {
        var seen = Set<String>()
        return jobs.map { $0.components(separatedBy: " · ")[0] }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func join(_ parts: [String?]) -> String { parts.compactMap(present).joined(separator: " · ") }
    private static func present(_ text: String?) -> String? { text?.isEmpty == false ? text : nil }
}
