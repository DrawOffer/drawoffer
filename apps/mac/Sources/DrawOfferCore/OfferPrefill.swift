import Foundation

/// 记正式 Offer 时表单的初值（Web `offerForm.ts` 的 `formalForm`）：已经记过就用记下的；还没记过时带入口头 Offer 里说过的条件。
/// 后端加 Offer 阶段时也会带一遍，但紧接着的 `POST /offer` 会按表单整份覆盖，所以表单必须先填好，空着提交等于清掉。
public struct OfferPrefill: Equatable, Sendable {
    public var location: String
    public var salary: String
    public var currency: String
    /// hour / day / month / year
    public var period: String
    public var probation: String
    public var benefits: String
    /// 旧记录的口头薪资只有文字（28K × 15）：认出来的发放月数要自己带上，后端不会从文字里带
    public var payMonths: Double?

    public init(_ application: JSONValue) {
        let fresh = ["", "none"].contains(application.display("offer_status"))
        func value(_ formal: String, _ oral: String) -> String {
            let saved = application.display(formal)
            return saved.isEmpty && fresh ? application.display(oral) : saved
        }
        location = value("offer_base_location", "oc_base_location")
        probation = value("offer_probation", "oc_probation")
        benefits = application.display("offer_benefits_description")
        var amount = Double(application.display("offer_salary"))
        var side = "offer"
        if amount == nil, fresh { amount = Double(application.display("oc_salary")); side = "oc" }
        if amount == nil, fresh, let spoken = Self.spoken(application.display("oc_salary_text")) {
            salary = Self.plain(spoken.amount); payMonths = spoken.months; currency = "CNY"; period = "month"
            return
        }
        salary = amount.map(Self.plain) ?? ""
        let unit = amount == nil ? "" : application.display(side + "_salary_currency"), every = amount == nil ? "" : application.display(side + "_salary_period")
        currency = unit.isEmpty ? "CNY" : unit.uppercased()
        period = every.isEmpty ? "month" : every
        payMonths = nil
    }

    /// 「28K × 15」这种写法；认不出来返回 nil，原文留在口头 Offer 里。
    static func spoken(_ text: String) -> (amount: Double, months: Double)? {
        guard let match = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: #/(\d+(?:\.\d+)?)\s*[kK千]\s*[*×xX·]\s*(\d{2}(?:\.\d)?)\s*薪?/#),
              let amount = Double(match.1), let months = Double(match.2) else { return nil }
        return (amount * 1000, months)
    }

    /// 28000.00 → 28000
    static func plain(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e12 ? String(Int(value)) : String(value)
    }

    /// 可选的币种（Web `OfferDialogs.tsx` 的 `CURRENCIES`）；带进来的不在里面时排在最前。
    public static func currencies(including current: String) -> [String] {
        let known = ["CNY", "HKD", "USD", "SGD", "EUR", "JPY"]
        return known.contains(current) ? known : [current] + known
    }
    public static func currencyLabel(_ currency: String) -> String { currency == "CNY" ? "人民币" : currency }

    public static func periodLabel(_ period: String) -> String { ["hour": "时", "day": "天", "year": "年"][period] ?? "月" }

    /// 发放月数随薪资一起提交：不是按月计薪时清掉，按月时只在从文字认出来的情况下补上，其余不带这个字段、保留后端已有的。
    public static func payMonths(period: String, salary: Double?, spoken: Double?) -> [String: JSONValue] {
        if salary != nil, period != "month" { return ["pay_months": .null] }
        if salary != nil, let spoken { return ["pay_months": .number(spoken)] }
        return [:]
    }
}
