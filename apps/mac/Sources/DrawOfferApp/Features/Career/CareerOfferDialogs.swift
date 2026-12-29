import DrawOfferCore
import SwiftUI

// Offer 的弹窗（Figma 07 页 456:5093；Web `progress/OfferDialogs.tsx`）：添加和修改口头、正式 Offer 用同一组字段；接受和婉拒各一个。

/// 三排字段：日期和薪资、补贴和试用期、工作安排；`extended` 是修改时才有的几项。
struct OfferFields: View {
    let kind: OfferForm.Kind
    @Binding var form: OfferForm
    let internship: Bool
    /// 旧记录里认不出数字的口头薪资。
    var spokenPay: String? = nil
    var extended = false
    /// 修改时从资料库选 Offer 材料。
    var api: (any APIClient)? = nil

    var body: some View {
        let unit = OfferForm.unit(form.currency)
        FlowDateField(label: "收到日期", value: $form.receivedOn, clearable: kind == .formal)
        if kind == .formal { FlowDateField(label: "答复截止", value: $form.replyDue, clearable: true) }
        FlowPopField(label: OfferForm.periodName(form.period), value: form.salaryText ?? spokenPay) { close in salary(close) }
        if form.period == "month" {
            FlowPopField(label: "发放月数", value: form.months.isEmpty ? nil : "\(form.months) 个月") { close in
                amount($form.months, label: "发放月数", unit: "个月", placeholder: "15", limit: 4, close)
            }
        }
        money("签字费", $form.signing, unit: unit, placeholder: "30000")
        money("房补", $form.housing, unit: "\(unit)/月", placeholder: "1500").flowPlace(breaks: true)
        money("饭补", $form.meal, unit: "\(unit)/月", placeholder: "600")
        if !internship || !form.insurance.isEmpty { FlowTextField(label: "五险一金", text: $form.insurance, placeholder: "例如：公积金 12%", limit: 100) }
        FlowTextField(label: "试用期", text: $form.probation, placeholder: "例如：6 个月", limit: 100)
        FlowTextField(label: "工作地点", text: $form.location, placeholder: "例如：北京", limit: 100).flowPlace(wide: true, breaks: true)
        FlowTextField(label: "工作时间", text: $form.hours, placeholder: "例如：10:00 – 19:00，双休", limit: 100).flowPlace(wide: true)
        if kind == .oral { FlowTextField(label: "入职时间", text: $form.startText, placeholder: "例如：2027 年 7 月", limit: 100) }
        else { FlowDateField(label: "入职时间", value: $form.startOn, placeholder: form.startText.nonEmptyValue ?? "添加", year: true, clearable: true) }
        if extended, kind == .formal {
            if let api { OfferMaterialField(ids: $form.materialIDs, api: api).flowPlace(wide: true, breaks: true) }
            FlowTextField(label: "其他福利", text: $form.benefits, placeholder: "例如：补充医疗、年假", limit: 500).flowPlace(wide: true)
        }
    }

    private func salary(_ close: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            row("金额") { FlowInput(text: $form.amount, placeholder: "28000", limit: 13, digits: true, label: "薪资", submit: close) }
            row("周期") { choice(OfferForm.periodName(form.period), ["month", "year", "day", "hour"].map { ($0, OfferForm.periodName($0)) }, form.period) { form.period = $0 } }
            row("币种") { choice(OfferPrefill.currencyLabel(form.currency), OfferPrefill.currencies(including: form.currency).map { ($0, OfferPrefill.currencyLabel($0)) }, form.currency) { form.currency = $0 } }
            HStack { Spacer(); Button("完成", action: close).buttonStyle(V3ButtonStyle(kind: .dark, height: 28, small: true)) }
        }.padding(12).frame(width: 288)
    }
    private func row<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) { Text(label).font(V3.sans(13)).foregroundStyle(V3.fnt).frame(width: 52, alignment: .leading); content() }
    }
    private func choice(_ value: String, _ options: [(String, String)], _ selected: String, pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.0) { option in
                Button { pick(option.0) } label: { if option.0 == selected { Label(option.1, systemImage: "checkmark") } else { Text(option.1) } }
            }
        } label: {
            HStack {
                Text(value).font(V3.sans(13)).foregroundStyle(V3.txt); Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.fnt)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 32)
            .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(V3.cl)).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }

    private func amount(_ text: Binding<String>, label: String, unit: String, placeholder: String, limit: Int, _ close: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            FlowInput(text: text, placeholder: placeholder, limit: limit, digits: true, label: label, submit: close)
            Text(unit).font(V3.sans(13)).foregroundStyle(V3.sub).fixedSize()
        }.padding(12).frame(width: 288)
    }
    /// 签字费、房补、饭补：填多少，或者确认没有。
    private func money(_ label: String, _ text: Binding<String>, unit: String, placeholder: String) -> some View {
        FlowPopField(label: label, value: OfferForm.money(text.wrappedValue, unit: unit)) { close in
            VStack(alignment: .trailing, spacing: 0) {
                amount(text, label: label, unit: unit, placeholder: placeholder, limit: 13, close)
                V3TextLink(title: "没有\(label)", chevron: false) { text.wrappedValue = "0"; close() }.padding(.horizontal, 12).padding(.bottom, 12)
            }
        }
    }
}

/// Offer 材料：从资料库选一份文件。
private struct OfferMaterialField: View {
    @Binding var ids: [String]?
    let api: any APIClient
    @State private var files: [JSONValue]?
    var body: some View {
        let current = ids?.first ?? ""
        let name = files?.first { $0.display("id") == current }?.text("file_name")
        FlowSelectField(label: "Offer 材料", value: name, placeholder: files == nil ? "正在加载资料库…" : files!.isEmpty ? "资料库还没有文件" : "从资料库选择文件",
                        options: (current.isEmpty ? [] : [(id: "", name: "不关联文件")]) + (files ?? []).map { (id: $0.display("id"), name: $0.text("file_name")) },
                        selected: current) { ids = $0.isEmpty ? [] : [$0] }
            .disabled(files == nil || (files!.isEmpty && current.isEmpty))
            .task {
                let result = try? await api.careerRequest(path: "/api/datasets", method: "GET", query: [:], body: nil)
                files = (result?["datasets"]?.items ?? []).filter { ($0.text("asset_kind").nonEmptyValue ?? "document") == "document" && $0.text("upload_status") == "succeeded" }
            }
    }
}

// MARK: - 填写与修改正式 Offer

/// 修改口头 Offer 的接口没有对桌面端开放，这里只改正式 Offer。
struct CareerOfferSheet: View {
    let application: JSONValue
    let api: any APIClient
    let close: () -> Void
    let done: () -> Void
    @State private var form: OfferForm
    @State private var busy = false
    @State private var error: String?

    init(application: JSONValue, api: any APIClient, close: @escaping () -> Void, done: @escaping () -> Void) {
        self.application = application; self.api = api; self.close = close; self.done = done
        _form = State(initialValue: OfferForm(formal: application))
    }

    var body: some View {
        FlowDialog(art: .offer, grid: true, note: $form.note, noteLimit: 500, problem: error, busy: busy) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(lead: OfferForm.isFresh(application) ? "填写" : "修改", mark: "正式 Offer")
        } fields: {
            OfferFields(kind: .formal, form: $form, internship: OfferForm.isInternship(application), extended: true, api: api)
        } foot: {
            FlowFootButtons(label: "保存", busy: busy, close: close) { Task { await save() } }
        }
        .onChange(of: form) { _, _ in error = nil }
    }

    private func save() async {
        guard !busy else { return }
        if let problem = form.problem { error = problem; return }
        busy = true; error = nil; defer { busy = false }
        do {
            var body = form.formalFields()
            body["base_lock_version"] = .number(Double(application["lock_version"]?.integer ?? 0))
            _ = try await api.careerRequest(path: "/api/job-applications/\(application.text("id"))/offer", method: "POST", query: [:], body: .object(body))
            done()
        } catch { self.error = CareerErrors.message(error) }
    }
}

// MARK: - 只读

/// 口头 Offer 和已经结束的投递只能看：列出填过的几项（Web `EditOfferDialog` 的 `readOnly`）。
struct CareerOfferFactsSheet: View {
    let application: JSONValue
    let api: any APIClient
    let close: () -> Void

    var body: some View {
        let oral = OfferForm.isFresh(application)
        let form = oral ? OfferForm(oral: application) : OfferForm(formal: application)
        let notes = [form.note, application.text("offer_decision_note")].compactMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue }
        FlowDialog(art: .offer) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(mark: oral ? "口头 Offer" : "正式 Offer")
        } fields: {
            ForEach(facts(form, oral: oral), id: \.0) { FlowFact(label: $0.0, value: $0.1) }
        } foot: {
            Text(notes.joined(separator: "\n")).font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button("关闭", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).keyboardShortcut(.cancelAction)
        }
    }

    private func facts(_ form: OfferForm, oral: Bool) -> [(String, String)] {
        let unit = OfferForm.unit(form.currency)
        let all: [(String, String?)] = [
            ("收到日期", form.receivedOn.map { FlowText.day($0) }), ("答复截止", form.replyDue.map { FlowText.day($0) }),
            (OfferForm.periodName(form.period), form.salaryText ?? (oral ? OfferForm.spokenPay(application) : nil)),
            ("发放月数", form.period == "month" ? form.months.nonEmptyValue.map { "\($0) 个月" } : nil),
            ("签字费", OfferForm.money(form.signing, unit: unit)), ("房补", OfferForm.money(form.housing, unit: "\(unit)/月")), ("饭补", OfferForm.money(form.meal, unit: "\(unit)/月")),
            ("五险一金", form.insurance), ("试用期", form.probation), ("工作地点", form.location), ("工作时间", form.hours),
            ("入职时间", oral ? form.startText : form.startOn.map { FlowText.day($0, year: true) }), ("联系人", form.contact), ("其他福利", form.benefits),
            ("婉拒原因", OfferForm.declineReasons.first { $0.0 == application.text("offer_decline_reason") }?.1),
        ]
        return all.compactMap { label, value in value?.nonEmptyValue.map { (label, $0) } }
    }
}

// MARK: - 接受与婉拒

/// 确认后这条投递结束。
struct CareerOfferDecisionSheet: View {
    enum Decision: String, Identifiable { case accepted, declined; var id: String { rawValue } }
    let decision: Decision
    let application: JSONValue
    let api: any APIClient
    let close: () -> Void
    let done: () -> Void
    @State private var reason = ""
    @State private var note = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let accepting = decision == .accepted
        FlowDialog(art: accepting ? .offer : .end, note: $note, noteLimit: 500, problem: error, busy: busy) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(mark: accepting ? "接受" : "婉拒", tail: " Offer")
        } fields: {
            if accepting {
                if let pay = OfferForm.firstYear(application) { FlowFact(label: pay.label, value: pay.value) }
                if let place = application.display("offer_base_location").nonEmptyValue ?? application["job_snapshot"]?.display("work_city").nonEmptyValue { FlowFact(label: "工作地点", value: place) }
                if let start = CareerFormat.offerDate(application.text("offer_start_on")) { FlowFact(label: "入职时间", value: FlowText.day(start, year: true)) }
            } else {
                if let due = CareerFormat.offerDate(application.text("offer_reply_due_on")) { FlowFact(label: "答复截止", value: FlowText.day(due)) }
                FlowSelectField(label: "婉拒原因", value: OfferForm.declineReasons.first { $0.0 == reason }?.1, options: OfferForm.declineReasons.map { (id: $0.0, name: $0.1) }, selected: reason) { reason = $0 }
            }
        } foot: {
            FlowFootButtons(label: accepting ? "接受 Offer" : "确认婉拒", busy: busy, close: close) { Task { await save() } }
        }
    }

    private func save() async {
        guard !busy else { return }
        busy = true; error = nil; defer { busy = false }
        do {
            var body: [String: JSONValue] = [
                "base_lock_version": .number(Double(application["lock_version"]?.integer ?? 0)), "status": .string("closed"), "offer_status": .string(decision.rawValue),
                "decision_note": note.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue.map(JSONValue.string) ?? .null,
            ]
            if decision == .declined { body["decline_reason"] = reason.isEmpty ? .null : .string(reason) }
            _ = try await api.careerRequest(path: "/api/job-applications/\(application.text("id"))/close", method: "POST", query: [:], body: .object(body))
            done()
        } catch { self.error = CareerErrors.message(error) }
    }
}
