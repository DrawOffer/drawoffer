import Foundation

/// Offer 的收入（Web `progress/offerPay.ts`）：口头和正式 Offer 用同一套条件算首年能拿多少。
public struct OfferPay: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        /// 一年多少元；nil 是待确认。
        public let yuan: Double?
        /// 工资和年终奖以外的收入。
        public let extra: Bool
    }
    public let headline: String
    public let note: String?
    /// 首年合计；按天、按小时或外币的不合计。
    public let total: Double?
    public let rows: [Row]

    public static func formal(_ app: JSONValue) -> OfferPay? { from(OfferForm.formalTerms(app), spoken: false) }
    /// `spoken`：详情页停在口头 Offer 时列出待确认的几项；作为对照时只看填过的。
    public static func oral(_ app: JSONValue, spoken: Bool = false) -> OfferPay? { from(OfferForm.oralTerms(app), spoken: spoken) }

    /// 420000 → 42 万。
    public static func wan(_ yuan: Double, digits: Int = 2) -> String {
        let scale = pow(10, Double(digits))
        return OfferPrefill.plain((yuan / 10_000 * scale).rounded() / scale) + " 万"
    }
    /// 合计写到千元就够。
    public static func totalText(_ yuan: Double) -> String { wan(yuan, digits: 1) + "元" }

    static func from(_ terms: OfferForm.Terms, spoken: Bool) -> OfferPay? {
        let unit = OfferForm.unit(terms.currency)
        let extras: [(String, String, Double?)] = [("signing", "签字费", terms.signing), ("housing", "房补", terms.housing.map { $0 * 12 }), ("meal", "饭补", terms.meal.map { $0 * 12 })]
        let extraRows = extras.compactMap { $0.2 == nil && !spoken ? nil : Row(id: $0.0, name: $0.1, yuan: $0.2, extra: true) }
        let known = (terms.amount ?? 0) != 0 || terms.text != nil || extras.contains { $0.2 != nil }
        if !known && !spoken { return nil }

        guard let amount = terms.amount, amount != 0 else {
            let salary = spoken && terms.text == nil ? [Row(id: "base", name: "基本工资", yuan: nil, extra: false), Row(id: "bonus", name: "年终奖", yuan: nil, extra: false)] : []
            return OfferPay(headline: terms.text ?? (spoken ? "薪资待确认" : "薪资待填写"), note: nil, total: nil, rows: salary + extraRows)
        }
        if terms.currency != "CNY" || ["hour", "day"].contains(terms.period) {
            func part(_ name: String, _ value: Double?, _ tail: String) -> String? { value.flatMap { $0 == 0 ? nil : "\(name) \(OfferForm.thousands($0)) \(unit)\(tail)" } }
            let note = [part("签字费", terms.signing, ""), part("房补", terms.housing, "/月"), part("饭补", terms.meal, "/月")].compactMap { $0 }.joined(separator: "，")
            let period = ["hour": "时", "day": "天", "year": "年"][terms.period] ?? "月"
            return OfferPay(headline: "\(OfferForm.thousands(amount)) \(unit) / \(period)", note: note.nonEmptyValue, total: nil, rows: [])
        }

        let yearly = terms.period == "year", paid = terms.months ?? 12
        let base = yearly ? amount : amount * min(12, paid), bonus = yearly ? 0 : amount * max(0, paid - 12)
        let total = base + bonus + extras.reduce(0) { $0 + ($1.2 ?? 0) }
        if yearly && extraRows.isEmpty { return OfferPay(headline: "年薪 " + totalText(amount), note: nil, total: total, rows: []) }
        let signing = (terms.signing ?? 0) != 0, allowance = (terms.housing ?? 0) != 0 || (terms.meal ?? 0) != 0
        let with: String? = signing && allowance ? "含签字费和补贴" : signing ? "含签字费" : allowance ? "含补贴" : nil
        let pay = yearly ? "年薪 " + totalText(amount) : "\(OfferForm.thousands(amount)) 元 × \(OfferPrefill.plain(paid)) 个月"
        var rows = [Row(id: "base", name: yearly ? "年薪" : "基本工资", yuan: base, extra: false)]
        if bonus > 0 { rows.append(Row(id: "bonus", name: "年终奖", yuan: bonus, extra: false)) }
        else if spoken && !yearly && terms.months == nil { rows.append(Row(id: "bonus", name: "年终奖", yuan: nil, extra: false)) }
        return OfferPay(headline: "首年 " + totalText(total), note: [pay, with].compactMap { $0 }.joined(separator: "，"), total: total, rows: rows + extraRows)
    }

    /// 口头 Offer 里还没说清的几项（Web `offerForm.ts` `oralMissing`）。
    public static func missing(_ app: JSONValue) -> [String] {
        let terms = OfferForm.oralTerms(app)
        let empty = { (key: String) in app.display(key).isEmpty }
        return [
            terms.amount == nil && terms.text == nil ? "薪资" : nil,
            terms.amount != nil && terms.period == "month" && terms.months == nil ? "发放月数" : nil,
            terms.signing == nil ? "签字费" : nil,
            terms.housing == nil && terms.meal == nil ? "房补和饭补" : terms.housing == nil ? "房补" : terms.meal == nil ? "饭补" : nil,
            empty("oc_insurance") && !OfferForm.isInternship(app) ? "五险一金比例" : nil,
            !empty("oc_base_location") || CareerScene.jobCity(app) != nil ? nil : "工作地点",
            empty("oc_working_hours") ? "工作时间" : nil,
            empty("oc_start_text") ? "入职时间" : nil,
            empty("oc_probation") ? "试用期" : nil,
        ].compactMap { $0 }
    }
}
