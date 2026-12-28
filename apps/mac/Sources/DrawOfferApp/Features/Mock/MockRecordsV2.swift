import Foundation
import DrawOfferCore
import SwiftUI

/// 全部面试记录（Figma 09 · 04；Web `v2/RecordsPage.tsx`）：平铺的表格，按时间从新到旧一行一场，列是面试、日期、待加强、面经（投稿）、得分。
/// 整行点开复盘；中途放弃的默认收起，显示后排在最后，可以按原设置重新开始。
struct MockRecordsV2: View {
    @Environment(SessionStore.self) private var session
    /// 后台导入推进了一步就重读（Web `subscribeMockInterviews`）。
    @Environment(RecordImports.self) private var recordImports: RecordImports?
    let back: () -> Void
    let openReport: (String) -> Void
    let open: (String) -> Void
    /// 真实面试的复盘在投递那一边（会话 id、投递 id）。
    var openReal: (String, String?) -> Void = { _, _ in }

    @State private var overview: JSONValue?
    @State private var failed = false
    @State private var unfolded = false
    @State private var filter = "all"
    /// 打开导入弹窗；带着会话 id 时先选中那一场（「补录题目」）
    @State private var importing: MockImportRequest?
    @State private var submitting: MockNoteRequest?
    @State private var notice: MockNotice?
    @State private var tick = 0
    @State private var repeating = false

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private static let tabs = [("all", "全部"), ("real", "真实面试"), ("mock", "模拟练习")]

    var body: some View {
        let empty = overview.map { MockRecords.kept($0).isEmpty && MockRecords.abandoned($0, filter: "all").isEmpty } ?? false
        GeometryReader { geometry in
            let width = max(0, geometry.size.width - V3Page<EmptyView>.gutter(card: geometry.size.width) * 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    MockBackCrumb(label: "模拟面试", action: back)
                    HStack(spacing: 24) {
                        Text("全部面试记录").font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 36, .serif).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        if overview != nil && !empty {
                            Button { importing = MockImportRequest() } label: {
                                HStack(spacing: 6) { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)); Text("导入真实面试") }
                            }.buttonStyle(MockPillStyle(height: 32, padding: 14, size: 13))
                        }
                    }.frame(height: 36).padding(.top, 20)
                    if let overview {
                        if empty {
                            emptyState.padding(.top, max(48, (geometry.size.height - 560) * 0.4))
                        } else {
                            tabs(MockRecords.counts(overview)).padding(.top, 24)
                            table(overview, width: width)
                        }
                    } else if failed {
                        HStack(spacing: 4) {
                            Text("记录没有加载出来。").font(V3.sans(14)).foregroundStyle(V3.quiet)
                            Button("重新加载") { tick += 1 }.buttonStyle(MockLinkStyle(blue: true, size: 14))
                        }.padding(.top, 24)
                    } else {
                        V3Loading("正在加载面试记录…").frame(maxWidth: .infinity).padding(.top, 120)
                    }
                }
                .frame(width: width, alignment: .leading).frame(maxWidth: .infinity).pageTop(38).padding(.bottom, 60)
            }
        }
        .background(.white)
        .overlay { MockNoticeToast(notice: $notice) }
        .task(id: "\(account):\(tick)") { await load() }
        .onChange(of: recordImports?.changed) { _, _ in tick += 1 }
        .centeredPanel(item: $importing) { request in
            MockImportDialog(sessionID: request.sessionID, close: { importing = nil }, done: {
                importing = nil
                // Web `onDone`：关弹窗、重读；进度在铃铛里，页面不再弹提示
                tick += 1
            })
        }
        .centeredPanel(item: $submitting) { request in
            MockNoteDialog(source: request.source, id: request.sourceID, close: { submitting = nil }, done: {
                submitting = nil; tick += 1
                notice = MockNotice(kind: .success, title: "已提交审核", message: "审核通过后收进面经库，可以在「面经 · 我的投稿」里查看")
            })
        }
    }

    private func tabs(_ counts: [String: Int]) -> some View {
        HStack(spacing: 24) {
            ForEach(Self.tabs, id: \.0) { key, label in
                MockRecordTab(title: "\(label) \(counts[key] ?? 0)", on: filter == key) { filter = key }
            }
        }
    }

    @ViewBuilder private func table(_ overview: JSONValue, width: CGFloat) -> some View {
        let lines = MockRecords.lines(MockRecords.rows(overview, filter: filter), overview)
        let off = MockRecords.lines(MockRecords.abandoned(overview, filter: filter), overview)
        let columns = MockRecordColumns(total: width + 24)
        if !lines.isEmpty || unfolded {
            LazyVStack(spacing: 0) {
                columns.row { head("面试") } date: { head("日期") } weak: { head("待加强") } note: { head("面经") } result: { head("得分") }
                    .frame(height: 32)
                ForEach(lines) { line in
                    MockRecordRow(line: line, columns: columns, api: session.api, open: { tap(line) }, submit: {
                        submitting = MockNoteRequest(source: line.real ? .interview : .mock, sourceID: line.record.display("id"))
                    })
                }
                if unfolded {
                    ForEach(off) { line in
                        MockRecordOffRow(line: line, columns: columns, api: session.api, busy: repeating) { Task { await repeatInterview(line.record.display("id")) } }
                    }
                }
            }
            .frame(width: width + 24).padding(.horizontal, -12).padding(.top, 16).padding(.bottom, 8)
            .accessibilityElement(children: .contain).accessibilityLabel("面试记录列表")
        }
        if !off.isEmpty {
            HStack(spacing: 8) {
                Text(verbatim: unfolded ? "已显示 \(off.count) 场中途放弃" : "另有 \(off.count) 场中途放弃").font(V3.sans(12)).foregroundStyle(V3.quiet)
                Button(unfolded ? "收起" : "显示") { unfolded.toggle() }.buttonStyle(MockLinkStyle(size: 12, color: V3.txt))
            }.padding(.top, 12)
        }
    }

    private func head(_ text: String) -> some View { Text(verbatim: text).font(V3.sans(12)).foregroundStyle(V3.quiet).lineLimit(1) }

    /// 空态（Figma 09 · 04.03）。
    private var emptyState: some View {
        VStack(spacing: 0) {
            if let image = BundledImage.named("records", "svg", in: "Branding/Empty") {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 560, height: 224).accessibilityHidden(true)
            }
            Text("还没有面试记录").font(V3.serif(24)).foregroundStyle(V3.txt).lineHeight(24, 32, .serif).padding(.top, 28)
            Text("完成模拟面试或导入真实面试后，会按时间列在这里。").font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).padding(.top, 8)
            HStack(spacing: 12) {
                Button(action: back) { Text("开始模拟面试").frame(minWidth: 100) }.buttonStyle(MockPillStyle(height: 40, padding: 24, size: 14))
                Button { importing = MockImportRequest() } label: { Text("导入真实面试").frame(minWidth: 100) }.buttonStyle(MockPillStyle(kind: .ghost, height: 40, padding: 24, size: 14))
            }.padding(.top, 28)
        }
        .frame(maxWidth: .infinity)
    }

    private func tap(_ line: MockRecords.Line) {
        let id = line.record.display("id")
        if line.unrecorded { importing = MockImportRequest(sessionID: id); return }
        // 复盘还没生成，详情页没有可看的内容，留在列表里提示
        if line.reviewing { notice = MockNotice(kind: .queued, title: "复盘还在生成", message: "好了这一行会显示分数，到时再点开看"); return }
        if line.real { openReal(id, line.record.display("application_id").nonEmptyValue) } else { openReport(id) }
    }

    private func load() async {
        guard !account.isEmpty else { return }
        do {
            let value = try await session.api.careerRequest(path: "/api/mock-interviews/overview", method: "GET", query: [:], body: nil)
            if Task.isCancelled { return }
            overview = value; failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func repeatInterview(_ id: String) async {
        guard !repeating else { return }
        repeating = true
        defer { repeating = false }
        do {
            let result = try await session.api.careerRequest(path: "/api/mock-interviews/\(id)/repeat", method: "POST", query: [:], body: nil)
            open(result["mock_interview"]?.display("id") ?? "")
        } catch { notice = MockNotice(title: "没有开始新的一场", message: MockInterviewText.error(error)) }
    }
}

/// 打开导入弹窗的请求；sessionID 是要先选中的那一场。
struct MockImportRequest: Identifiable {
    let id = UUID()
    var sessionID: String? = nil
}

struct MockNoteRequest: Identifiable {
    let id = UUID()
    let source: InterviewNotesAPI.Source
    let sourceID: String
}

private struct MockRecordTab: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: title).font(V3.sans(14, weight: on ? .medium : .regular)).foregroundStyle(on || hover ? V3.txt : V3.sub)
                .frame(height: 30, alignment: .top)
                .overlay(alignment: .bottom) { Capsule().fill(on ? V3.txt : .clear).frame(height: 2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 表格的列宽（Web `.mr3-table`）：日期 96、待加强 30%、面经 96、得分 150，剩下的给面试；每格左右各留 12。
private struct MockRecordColumns {
    let total: CGFloat
    private var weak: CGFloat { total * 0.3 }
    private var name: CGFloat { max(0, total - 96 - weak - 96 - 150) }

    func row<A: View, B: View, C: View, D: View, E: View>(@ViewBuilder _ first: () -> A, @ViewBuilder date: () -> B, @ViewBuilder weak third: () -> C,
                                                          @ViewBuilder note: () -> D, @ViewBuilder result: () -> E) -> some View {
        HStack(spacing: 0) {
            cell(name) { first() }
            cell(96) { date() }
            cell(weak) { third() }
            cell(96) { note() }
            cell(150, .trailing) { result() }
        }
    }
    private func cell<V: View>(_ width: CGFloat, _ alignment: Alignment = .leading, @ViewBuilder _ content: () -> V) -> some View {
        content().padding(.horizontal, 12).frame(width: width, alignment: alignment)
    }
}

/// 公司图标 + 两行字；没绑定岗位的练习用 DrawOffer 的标。
private struct MockRecordName: View {
    let line: MockRecords.Line
    let api: any APIClient
    let color: Color
    var body: some View {
        HStack(spacing: 12) {
            if let company = line.company {
                CompanyLogo(name: company, url: line.logoURL, api: api, size: 28, corner: 6)
            } else {
                BrandMark().frame(width: 18, height: 18).frame(width: 28, height: 28).background(.white, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.06))).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: line.title).font(V3.sans(13.5, weight: .medium)).foregroundStyle(color).lineLimit(1).frame(height: 19).help(line.title)
                Text(verbatim: line.sub).font(V3.sans(12)).foregroundStyle(V3.quiet).lineLimit(1).frame(height: 17)
            }
        }
    }
}

private struct MockRecordDate: View {
    let record: JSONValue
    var body: some View { Text(verbatim: MockHome.mmdd(record.text("at"))).font(V3.sans(12.5)).monospacedDigit().foregroundStyle(V3.sub) }
}

/// 一场记录：悬停时整行变成白卡、标题变蓝；「投稿」是单独的按钮，点它不会打开复盘。
private struct MockRecordRow: View {
    let line: MockRecords.Line
    let columns: MockRecordColumns
    let api: any APIClient
    let open: () -> Void
    let submit: () -> Void
    @State private var hover = false

    var body: some View {
        let on = hover && !line.blank
        ZStack {
            Button(action: open) {
                RoundedRectangle(cornerRadius: 12).fill(.white)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? V3.line : .clear))
                    .shadow(color: .black.opacity(on ? 0.04 : 0), radius: 4, y: 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(line.blank).accessibilityLabel(line.blank ? line.title : "打开 \(line.title)")
            columns.row {
                MockRecordName(line: line, api: api, color: line.blank ? V3.quiet : on ? V3.blue : V3.txt).allowsHitTesting(false)
            } date: {
                MockRecordDate(record: line.record).allowsHitTesting(false)
            } weak: {
                weak.allowsHitTesting(false)
            } note: {
                note
            } result: {
                score.allowsHitTesting(false)
            }
        }
        .frame(height: 60).zIndex(on ? 1 : 0)
        .onHover { hover = $0 }.animation(.easeOut(duration: 0.16), value: on)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var weak: some View {
        if line.unrecorded {
            Text("还没记录被问到的题").font(V3.sans(12.5)).foregroundStyle(V3.txt).lineLimit(1)
        } else if !line.blank, let stuck = MockRecords.stuck(line.record) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: stuck.topic).font(V3.sans(12.5)).foregroundStyle(V3.txt).lineLimit(1).help(stuck.topic)
                Text(verbatim: stuck.label).font(V3.sans(12)).foregroundStyle(V3.quiet).fixedSize()
            }
        }
    }

    @ViewBuilder private var note: some View {
        switch MockRecords.note(line.record) {
        case .submit?: Button("投稿", action: submit).buttonStyle(MockLinkStyle(size: 13, color: V3.link)).fontWeight(.medium)
        case .status(let text)?: muted(text).allowsHitTesting(false)
        case nil: EmptyView()
        }
    }

    @ViewBuilder private var score: some View {
        if line.blank { muted("没有作答") }
        else if line.unrecorded { Text("补录题目").font(V3.sans(12.5)).foregroundStyle(V3.sub) }
        else if line.reviewing { muted("复盘生成中") }
        else if let value = line.record["score"]?.numberValue {
            let score = Int(value), delta = line.record["delta"]?.numberValue.map { Int($0) } ?? 0
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if delta != 0 {
                    Text(verbatim: delta > 0 ? "+\(delta)" : "\(delta)").font(V3.number(12, weight: .semibold)).foregroundStyle(delta > 0 ? Color(hex: 0x2F6B4A) : V3.quiet).padding(.trailing, 2)
                }
                Text(verbatim: "\(score)").font(V3.number(18, weight: .semibold)).foregroundStyle(score < MockRecords.lowScore ? Color(hex: 0xA8641C) : V3.txt)
                Text("分").font(V3.sans(12)).foregroundStyle(V3.quiet)
            }
        } else { muted("—") }
    }
    private func muted(_ text: String) -> some View { Text(verbatim: text).font(V3.sans(12.5)).foregroundStyle(V3.quiet).lineLimit(1) }
}

/// 中途放弃的一行：灰标题；模拟面试可以按原设置重新开始。
private struct MockRecordOffRow: View {
    let line: MockRecords.Line
    let columns: MockRecordColumns
    let api: any APIClient
    let busy: Bool
    let restart: () -> Void
    var body: some View {
        columns.row {
            MockRecordName(line: line, api: api, color: V3.quiet)
        } date: {
            MockRecordDate(record: line.record)
        } weak: {
            Text(verbatim: MockRecords.offLabel(line.record)).font(V3.sans(12.5)).foregroundStyle(V3.quiet).lineLimit(1)
        } note: {
            EmptyView()
        } result: {
            if !line.real { Button("按原设置重新开始", action: restart).buttonStyle(MockLinkStyle(size: 13, color: V3.link)).fontWeight(.medium).disabled(busy) }
        }
        .frame(height: 60)
    }
}
