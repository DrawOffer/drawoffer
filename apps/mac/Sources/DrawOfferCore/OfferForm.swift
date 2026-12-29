import Foundation

/// 口头和正式 Offer 的弹窗填同一张表（Web `offerForm.ts`、`offerPay.ts`）：初值、校验和提交内容都在这里。
public struct OfferForm: Equatable, Sendable {
    public enum Kind: Sendable { case oral, formal }

    public var receivedOn: Date?
    public var replyDue: Date?
    public var amount = ""
    /// hour / day / month / year
    public var period = "month"
    public var currency = "CNY"
    public var months = ""
    public var signing = ""
    public var housing = ""
    public var meal = ""
    public var insurance = ""
    public var probation = ""
    public var location = ""
    public var hours = ""
    /// 口头说的入职时间常常只到月份，照原文写；正式 Offer 用日期。
    public var startText = ""
    public var startOn: Date?
    public var note = ""
    /// 旧记录里的联系人、福利说明：有内容才列出来。
    public var contact = ""
    public var benefits = ""
    /// nil 表示没改过关联的文件，提交时不带这个字段。
    public var materialIDs: [String]?

    public init() {}

    // MARK: 初值

    public init(oral app: JSONValue, now: Date = Date()) {
        let recorded = Self.hasOral(app)
        receivedOn = CareerApplication.date(app.text("oc_communicated_at")) ?? (recorded ? nil : now)
        fill(Self.oralTerms(app))
        insurance = app.display("oc_insurance"); probation = app.display("oc_probation")
        location = app.display("oc_base_location").nonEmptyValue ?? (recorded ? "" : app["job_snapshot"]?.display("work_city") ?? "")
        hours = app.display("oc_working_hours"); startText = app.display("oc_start_text")
        note = app.display("oc_note"); contact = app.display("oc_contact")
    }

    /// 还没记录过正式 Offer 时，带入口头 Offer 里填过的内容。
    public init(formal app: JSONValue, now: Date = Date()) {
        let fresh = Self.isFresh(app), oral = OfferForm(oral: app, now: now), formal = Self.formalTerms(app)
        func value(_ key: String, _ spoken: String) -> String { app.display(key).nonEmptyValue ?? (fresh ? spoken : "") }
        receivedOn = CareerFormat.offerDate(app.text("offer_received_on")) ?? (fresh ? now : nil)
        replyDue = CareerFormat.offerDate(app.text("offer_reply_due_on"))
        startOn = CareerFormat.offerDate(app.text("offer_start_on"))
        fill(fresh && formal.amount == nil && Self.hasOral(app) ? Self.oralTerms(app) : formal)
        insurance = value("offer_insurance", oral.insurance); probation = value("offer_probation", oral.probation)
        location = value("offer_base_location", oral.location); hours = value("offer_working_hours", oral.hours)
        startText = app.display("oc_start_text")
        note = app.display("offer_note"); benefits = app.display("offer_benefits_description")
        if case .array(let items)? = app["offer_materials"] { materialIDs = items.map { $0.display("dataset_id") } }
    }

    public static func isInternship(_ app: JSONValue) -> Bool { app["job_snapshot"]?.text("employment_type") == "internship" }
    /// 还没记录过正式 Offer。
    public static func isFresh(_ app: JSONValue) -> Bool { ["", "none"].contains(app.text("offer_status")) }

    static func hasOral(_ app: JSONValue) -> Bool {
        ["oc_communicated_at", "oc_salary", "oc_salary_text"].contains { !app.display($0).isEmpty }
            || (app["stages"]?.items ?? []).contains { $0.text("stage_type") == "oc" }
    }

    // MARK: 条件

    struct Terms {
        var amount: Double?, currency = "CNY", period = "month", months: Double?
        var signing: Double?, housing: Double?, meal: Double?
        /// 只有文字、认不出数字的口头薪资。
        var text: String?
    }

    static func oralTerms(_ app: JSONValue) -> Terms {
        func number(_ key: String) -> Double? { Double(app.display(key)) }
        var terms = Terms(months: number("oc_pay_months"), signing: number("oc_signing_bonus"), housing: number("oc_housing_allowance"), meal: number("oc_meal_allowance"))
        if let amount = number("oc_salary") {
            terms.amount = amount
            terms.currency = app.text("oc_salary_currency").nonEmptyValue ?? "CNY"
            terms.period = app.text("oc_salary_period").nonEmptyValue ?? "month"
        } else if let spoken = OfferPrefill.spoken(app.text("oc_salary_text")) {
            terms.amount = spoken.amount; terms.months = spoken.months
        } else {
            terms.text = app.text("oc_salary_text").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue
        }
        return terms
    }

    /// 旧记录认不出数字的口头薪资原文。
    public static func spokenPay(_ app: JSONValue) -> String? { oralTerms(app).text }

    static func formalTerms(_ app: JSONValue) -> Terms {
        func number(_ key: String) -> Double? { Double(app.display(key)) }
        // 旧记录的发放月数写在福利里（「15 薪」）
        let written = app.text("offer_benefits_description").firstMatch(of: #/(\d{2})\s*薪/#).flatMap { Double($0.1) }.flatMap { (12...24).contains($0) ? $0 : nil }
        return Terms(amount: number("offer_salary"), currency: (app.text("offer_salary_currency").nonEmptyValue ?? "CNY").uppercased(),
                     period: app.text("offer_salary_period").nonEmptyValue ?? "month", months: number("offer_pay_months") ?? written,
                     signing: number("offer_signing_bonus"), housing: number("offer_housing_allowance"), meal: number("offer_meal_allowance"))
    }

    private mutating func fill(_ terms: Terms) {
        func plain(_ value: Double?) -> String { value.map(OfferPrefill.plain) ?? "" }
        amount = plain(terms.amount); currency = terms.currency; period = terms.period; months = plain(terms.months)
        signing = plain(terms.signing); housing = plain(terms.housing); meal = plain(terms.meal)
    }

    // MARK: 文字

    public static func periodName(_ period: String) -> String { ["hour": "时薪", "day": "日薪", "year": "年薪"][period] ?? "月薪" }
    public static func unit(_ currency: String) -> String { currency == "CNY" ? "元" : currency }

    /// 「28,000 元」；0 是确认没有，写「无」；没填返回 nil，写错的照原文显示。
    public static func money(_ value: String, unit: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        guard let amount = Double(value) else { return value }
        return amount == 0 ? "无" : "\(thousands(amount)) \(unit)"
    }
    static func thousands(_ value: Double) -> String {
        value.formatted(.number.grouping(.automatic).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US")))
    }
    public var salaryText: String? {
        let unit = Self.unit(currency)
        return Self.money(amount, unit: period == "month" ? unit : "\(unit)/\(OfferPrefill.periodLabel(period))")
    }

    // MARK: 校验与提交

    public var problem: String? {
        for (name, value) in [("薪资", amount), ("签字费", signing), ("房补", housing), ("饭补", meal)] {
            let value = value.trimmingCharacters(in: .whitespaces)
            if !value.isEmpty, value.wholeMatch(of: #/\d{1,10}(\.\d{1,2})?/#) == nil { return "\(name)需要是数字，最多两位小数。" }
        }
        let months = months.trimmingCharacters(in: .whitespaces)
        if period == "month", !months.isEmpty,
           months.wholeMatch(of: #/\d{1,2}(\.\d)?/#) == nil || !(1...36).contains(Double(months) ?? 0) { return "发放月数需要在 1 到 36 之间。" }
        return nil
    }

    private func number(_ value: String) -> JSONValue { Double(value.trimmingCharacters(in: .whitespaces)).map(JSONValue.number) ?? .null }
    private func words(_ value: String) -> JSONValue { value.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue.map(JSONValue.string) ?? .null }
    /// 按年、按天、按小时计薪时没有发放月数。
    private var payMonths: JSONValue { period == "month" ? number(months) : .null }

    public static func day(_ date: Date?) -> JSONValue { date.map { .string(Beijing.text($0, "yyyy-MM-dd", locale: Beijing.posix)) } ?? .null }

    /// 只选到哪一天：没改日期时原样保留，今天收到的记当前时间，补记以前的记当天中午。
    private func toldAt(_ saved: String, now: Date) -> JSONValue {
        guard let receivedOn else { return .null }
        let calendar = Beijing.calendar
        if let old = CareerApplication.date(saved), calendar.isDate(old, inSameDayAs: receivedOn) { return .string(saved) }
        let moment = calendar.isDate(now, inSameDayAs: receivedOn) ? now : calendar.date(bySettingHour: 12, minute: 0, second: 0, of: receivedOn) ?? receivedOn
        return .string(ISO8601DateFormatter().string(from: moment))
    }

    /// 口头 Offer 的字段（`POST /stages`，`stage_type: oc`）。
    public func oralFields(_ app: JSONValue, now: Date = Date()) -> [String: JSONValue] {
        let salary = number(amount), empty = salary == .null
        var fields: [String: JSONValue] = [
            "oc_communicated_at": toldAt(app.text("oc_communicated_at"), now: now), "oc_salary": salary,
            "oc_salary_currency": empty ? .null : .string(currency), "oc_salary_period": empty ? .null : .string(period),
            "oc_pay_months": payMonths, "oc_signing_bonus": number(signing), "oc_housing_allowance": number(housing), "oc_meal_allowance": number(meal),
            "oc_insurance": words(insurance), "oc_working_hours": words(hours), "oc_base_location": words(location), "oc_probation": words(probation),
            "oc_start_text": words(startText), "oc_note": words(note), "oc_contact": words(contact),
        ]
        // 从旧文字「28K × 15」认出来的薪资被清空时，文字也要一起清掉
        if empty, Self.oralTerms(app).amount != nil { fields["oc_salary_text"] = .null }
        return fields
    }

    /// 正式 Offer 的字段（`POST /offer`）。
    public func formalFields() -> [String: JSONValue] {
        let salary = number(amount), empty = salary == .null
        var fields: [String: JSONValue] = [
            "received_on": Self.day(receivedOn), "reply_due_on": Self.day(replyDue), "start_on": Self.day(startOn), "base_location": words(location),
            "salary": salary, "salary_currency": empty ? .null : .string(currency), "salary_period": empty ? .null : .string(period),
            "pay_months": payMonths, "signing_bonus": number(signing), "housing_allowance": number(housing), "meal_allowance": number(meal),
            "insurance": words(insurance), "working_hours": words(hours), "probation": words(probation), "offer_note": words(note), "benefits_description": words(benefits),
        ]
        if let materialIDs { fields["material_dataset_ids"] = .array(materialIDs.map(JSONValue.string)) }
        return fields
    }

    // MARK: 接受与婉拒

    /// 接受弹窗里写的收入：人民币月薪、年薪写首年合计（「首年收入 45.5 万元」），其余写薪资原样。
    public static func firstYear(_ app: JSONValue) -> (label: String, value: String)? {
        let terms = formalTerms(app)
        guard let amount = terms.amount, amount > 0 else { return nil }
        guard terms.currency == "CNY", ["month", "year"].contains(terms.period) else {
            return ("薪资", "\(thousands(amount)) \(unit(terms.currency)) / \(OfferPrefill.periodLabel(terms.period))")
        }
        let pay = terms.period == "year" ? amount : amount * (terms.months ?? 12)
        let total = pay + (terms.signing ?? 0) + ((terms.housing ?? 0) + (terms.meal ?? 0)) * 12
        return ("首年收入", OfferPrefill.plain((total / 1000).rounded() / 10) + " 万元")
    }

    public static let declineReasons: [(String, String)] = [
        ("salary", "薪资不符合预期"), ("location", "工作地点不合适"), ("role", "岗位内容不合适"),
        ("other_offer", "选择了其他 Offer"), ("personal", "个人安排"), ("other", "其他原因"),
    ]
}
