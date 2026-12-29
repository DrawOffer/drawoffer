import Foundation
import Testing
@testable import DrawOfferCore

@Test func offerFormCarriesOralTerms() {
    let oral: JSONValue = .object(["offer_status": .string("none"), "oc_base_location": .string("杭州"), "oc_salary": .string("28000.00"),
                                   "oc_salary_currency": .string("CNY"), "oc_salary_period": .string("month"), "oc_probation": .string("3 个月")])
    let offer = OfferPrefill(oral)
    #expect(offer.location == "杭州" && offer.salary == "28000" && offer.probation == "3 个月" && offer.period == "month" && offer.payMonths == nil)

    let spoken = OfferPrefill(.object(["offer_status": .string("none"), "oc_salary_text": .string("28K × 15")]))
    #expect(spoken.salary == "28000" && spoken.payMonths == 15)
    #expect(OfferPrefill(.object(["oc_salary_text": .string("面议")])).salary.isEmpty)

    // 正式 Offer 记过之后，空着就是空着，不再拿口头的补
    let recorded = OfferPrefill(.object(["offer_status": .string("received"), "oc_base_location": .string("杭州"), "offer_salary": .string("400000"), "offer_salary_period": .string("year")]))
    #expect(recorded.location.isEmpty && recorded.salary == "400000" && recorded.period == "year")

    #expect(OfferPrefill.payMonths(period: "year", salary: 1, spoken: 15) == ["pay_months": .null])
    #expect(OfferPrefill.payMonths(period: "month", salary: 1, spoken: nil).isEmpty)
}

@Test func employmentKindsMatchWeb() {
    #expect(CareerProfileRules.employmentLabel(["campus", "internship"]) == "校招和实习")
    #expect(CareerProfileRules.employmentLabel(["internship", "campus", "experienced"]) == "不限")
    #expect(CareerProfileRules.employmentLabel(["experienced"]) == "社招")
    #expect(CareerProfileRules.employmentLabel(["internship", "full_time"]) == "实习和全职都可以")
    #expect(CareerProfileRules.employmentLabel(["full_time"]) == "全职（社招 / 校招）")
    #expect(CareerProfileRules.employmentLabel([]).isEmpty)
}

@Test func tierNameComesFromTheServer() {
    #expect(BillingSummary(json: .object(["tier": .string("advanced"), "membership": .object(["title": .string("旧版进阶会员")])])).tierLabel == "旧版进阶会员")
    #expect(BillingSummary(json: .object(["tier": .string("basic")])).tierLabel == "初级会员")
    #expect(BillingSummary(json: .object(["tier": .string("none"), "membership": .null])).tierLabel == "免费版")
}
