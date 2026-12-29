import DrawOfferCore
import SwiftUI

/// 公司笔试题（Web `written/WrittenBankPage.tsx` + `writtenBank.css`）：左边选招聘季和公司，右边按题型看这一季的题，答案点开才显示。
struct WrittenBankPage: View {
    let applicationID: String
    /// nil 先看投递的这家
    let company: String?
    let api: any APIClient
    let back: () -> Void

    private struct Request: Equatable { var company: String?; var season: String?; var attempt = 0 }
    private static let shownCompanies = 3

    @State private var request: Request?
    @State private var bank: WrittenBank?
    @State private var loading = true
    @State private var failure: String?
    /// "all" 或题型的原值
    @State private var picked = "all"
    @State private var allCompanies = false

    private var current: Request { request ?? Request(company: company) }

    var body: some View {
        Group {
            if let bank { page(bank) } else { waiting }
        }
        .background(.white).foregroundStyle(V3.txt)
        .task(id: current) { await load(current) }
    }

    private var waiting: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                WEBackRow(back: back)
                Group {
                    if let failure, !loading { V3LoadFailed(message: failure, retry: retry) }
                    else { V3Loading("正在加载笔试题…", retry: retry) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, V3Page<EmptyView>.gutter(card: geometry.size.width)).pageTop(40)
        }
    }

    private func retry() {
        var next = current
        next.attempt += 1
        request = next
    }

    private func load(_ wanted: Request) async {
        loading = true; failure = nil
        do {
            let next = try await api.send(StudySheetAPI.bank(applicationID, company: wanted.company, season: wanted.season))
            guard !Task.isCancelled else { return }
            bank = next; picked = "all"
        } catch {
            guard !Task.isCancelled else { return }
            failure = CareerErrors.message(error)
        }
        loading = false
    }

    private func direction(_ bank: WrittenBank) -> String? { bank.direction == "其他" ? nil : bank.direction.nonEmptyValue }

    private func page(_ bank: WrittenBank) -> some View {
        let season = bank.seasons.first { $0.code == bank.season }
        let meta = [direction(bank), season?.label, "\(bank.questions.count) 题"].compactMap { $0 }.joined(separator: " · ")
        return GeometryReader { geometry in
            let stacked = geometry.size.width <= 980
            V3Page(top: 40, bottom: 39) {
                VStack(alignment: .leading, spacing: 0) {
                    WEBackRow(back: back)
                    WEHead(lead: bank.companyName, mark: "笔试题", meta: meta, bottom: 50) {
                        CareerArt("written-stack", width: 150, height: 118).padding(.top, 12).padding(.trailing, 18)
                    }.zIndex(1)
                    WESheet(stacked: stacked) { side(bank) } main: { main(bank, stacked: stacked) }
                }
            }
        }
    }

    // MARK: 左边：招聘季和公司

    private func side(_ bank: WrittenBank) -> some View {
        let companies = allCompanies ? bank.companies : Array(bank.companies.prefix(Self.shownCompanies))
        return VStack(alignment: .leading, spacing: 0) {
            heading(bank.companyName)
            VStack(spacing: 0) {
                ForEach(bank.seasons) { item in
                    WEListRow(title: item.label, detail: "\(item.total) 题", on: item.code == bank.season) {
                        request = Request(company: bank.companyName, season: item.code, attempt: current.attempt + 1)
                    }
                }
            }.padding(.top, 13)
            if !bank.companies.isEmpty {
                Rectangle().fill(V3.line).frame(height: 1).padding(.top, 20)
                heading(direction(bank).map { "其他公司的\($0)笔试题" } ?? "其他公司的笔试题").padding(.top, 23)
                VStack(spacing: 0) {
                    ForEach(companies) { item in
                        WEListRow(title: item.name, detail: "\(item.total) 题", on: false) { request = Request(company: item.name, attempt: current.attempt + 1) }.help(item.name)
                    }
                }.padding(.top, 13)
                if bank.companies.count > companies.count {
                    WELink(title: "全部 \(bank.companies.count) 家 →") { allCompanies = true }.padding(.top, 13)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("招聘季和公司")
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(V3.sans(16, weight: .medium)).frame(minHeight: 24).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 右边：题型页签和题目

    private struct Row: Identifiable { let id: String; let no: Int; let question: WrittenBank.Question }

    private func rows(_ bank: WrittenBank) -> [Row] {
        let shown = bank.questions.filter { picked == "all" || ($0.type ?? "other") == picked }
        return shown.enumerated().map { index, question in
            Row(id: "\(bank.companyName)-\(bank.season)-\(question.text)-\(question.options.joined(separator: ","))", no: index + 1, question: question)
        }
    }

    private func main(_ bank: WrittenBank, stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            tabs(bank)
            if let failure { Text(failure).font(V3.sans(13)).foregroundStyle(Color(hex: 0xC43B3B)).frame(minHeight: 20) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows(bank)) { row in
                    WEBankQuestion(question: row.question, no: row.no)
                }
            }
        }
        .padding(EdgeInsets(top: 39, leading: stacked ? 43 : 44, bottom: 46, trailing: 43))
        .accessibilityElement(children: .contain).accessibilityLabel("笔试题")
    }

    private func tabs(_ bank: WrittenBank) -> some View {
        let items: [(key: String, label: String)] = [("all", "全部 \(bank.questions.count)")]
            + bank.types.map { ($0.type ?? "other", "\($0.kind.name) \($0.count)") }
        return FlowLayout(spacing: 31, lineSpacing: 8) {
            ForEach(items, id: \.key) { item in
                let on = item.key == picked
                HoverRegion { hovering in
                    Button { picked = item.key } label: {
                        Text(item.label).font(V3.sans(14, weight: on ? .medium : .regular))
                            .foregroundStyle(on || hovering ? V3.txt : V3.sub).fixedSize()
                            .frame(height: 24).padding(.bottom, 9)
                            .background(alignment: .bottom) { if on { WEPickLine() } }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// 一道题：题号、题干、题型，选项，点开的答案和解析。
private struct WEBankQuestion: View {
    let question: WrittenBank.Question
    let no: Int
    @State private var open = false

    private var choice: Bool { WrittenQuestion.Kind(question.type).choice }
    private var right: [String] { choice && open ? (question.answer ?? "").components(separatedBy: ",") : [] }
    private var answer: String? { choice ? nil : question.answer?.nonEmptyValue }
    private var explanation: String? { question.explanation?.nonEmptyValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: "\(no)").font(V3.serif(20)).frame(width: 40, height: 28, alignment: .leading)
                Text(question.text).font(V3.serif(20)).lineHeight(20, 28, .serif)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                Text(WrittenQuestion.Kind(question.type).name).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28).padding(.leading, 16)
            }
            VStack(alignment: .leading, spacing: 0) {
                if choice && !question.options.isEmpty { options }
                if open && (answer != nil || explanation != nil) { solution.padding(.top, 20) }
                footer.padding(.top, 24)
            }.padding(.leading, 40)
        }
        .padding(.top, no == 1 ? 32 : 29).padding(.bottom, 24)
        .overlay(alignment: .top) { if no > 1 { Rectangle().fill(V3.line).frame(height: 1) } }
    }

    private var options: some View {
        let marked = right
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                let letter = index < WrittenQuestion.letters.count ? WrittenQuestion.letters[index] : ""
                let correct = marked.contains(letter)
                HStack(alignment: .top, spacing: 0) {
                    WrittenPickMark(multiple: question.type == "multiple", picked: false, seed: no * 7 + index + 1, verdict: correct ? true : nil)
                        .padding(.top, 1).frame(width: 36, alignment: .leading)
                    Text(letter).font(V3.sans(14)).frame(width: 15, alignment: .leading).frame(height: 22)
                    optionText(option, correct: correct).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 20).padding(.leading, -4)
    }

    private func optionText(_ option: String, correct: Bool) -> Text {
        let text = Text(option).font(V3.sans(14))
        guard correct else { return text }
        return text + Text("\u{2003}\u{2002}正确答案").font(V3.sans(12)).foregroundColor(V3.fnt)
    }

    private var solution: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let answer {
                entry("参考答案") {
                    if question.type == "algorithm" { code(answer) } else { paragraph(answer, V3.txt) }
                }
            }
            if let explanation { entry("解析") { paragraph(explanation, V3.sub) } }
        }
    }

    private func entry<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(width: 64, height: 22, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func paragraph(_ text: String, _ color: Color) -> some View {
        Text(text).font(V3.sans(14)).foregroundStyle(color).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    private func code(_ text: String) -> some View {
        ScrollView(.horizontal) {
            Text(text).font(.system(size: 12.5, design: .monospaced)).lineSpacing(5).fixedSize().textSelection(.enabled)
                .padding(.leading, 15).padding(.bottom, 5)
        }
        .overlay(alignment: .leading) { Rectangle().fill(V3.line).frame(width: 1) }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if question.answer?.nonEmptyValue != nil || explanation != nil {
                WELink(title: open ? "收起答案" : "查看答案") { open.toggle() }
            }
            Spacer(minLength: 0)
            Text("\(question.recordedCount) 人记录过").font(V3.sans(12)).foregroundStyle(V3.fnt)
        }.frame(minHeight: 20)
    }
}

// MARK: - 和测评经验介绍共用的纸面版式（Web `writtenEntry.css` 的 `.we-*`）

/// 左上返回「← 投递详情」。
struct WEBackRow: View {
    let back: () -> Void
    var body: some View {
        Button(action: back) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left").font(.system(size: 12))
                Text("投递详情").font(V3.sans(13))
            }.foregroundStyle(V3.sub).contentShape(Rectangle())
        }
        .buttonStyle(.plain).titleRowControl().frame(height: 20).accessibilityLabel("返回投递详情")
    }
}

/// 页头：衬线标题（后半截下面一道手绘线）、一行说明、主按钮，右上插图（不占高度）。
struct WEHead<Art: View>: View {
    let lead: String
    let mark: String
    let meta: String
    var action: (label: String, run: () -> Void)? = nil
    var bottom: CGFloat = 28
    @ViewBuilder let art: () -> Art

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(lead).font(V3.serif(36)).lineLimit(1).minimumScaleFactor(0.6)
                Text(mark).font(V3.serif(36)).fixedSize().overlay(alignment: .bottom) {
                    if let line = BundledImage.named("title-line", "svg", in: "Branding/Flow") {
                        Image(nsImage: line).resizable().frame(height: 14).offset(y: 9).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .frame(height: 46).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Text(meta).font(V3.sans(14)).foregroundStyle(V3.sub).lineLimit(1).frame(height: 22).padding(.top, 14)
            if let action {
                Button(action.label, action: action.run).buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 131)).padding(.top, 18)
            }
        }
        .padding(.top, 20).padding(.bottom, bottom).padding(.trailing, 200)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) { art().allowsHitTesting(false) }
    }
}

/// 一张纸：左栏 372，右栏吃掉余下宽度，中间一道细线；内容区窄时上下排。
struct WESheet<Side: View, Main: View>: View {
    let stacked: Bool
    @ViewBuilder let side: () -> Side
    @ViewBuilder let main: () -> Main

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            side().padding(EdgeInsets(top: 39, leading: 44, bottom: 40, trailing: 44))
                .frame(minWidth: stacked ? nil : 372, maxWidth: stacked ? .infinity : 372, alignment: .leading)
            main().frame(maxWidth: .infinity, alignment: .topLeading)
                .overlay(alignment: .top) { if stacked { Rectangle().fill(V3.line).frame(height: 1) } }
        }
        .frame(maxWidth: .infinity, minHeight: stacked ? nil : 600, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            if !stacked { Rectangle().fill(V3.line).frame(width: 1).padding(.top, 47).padding(.bottom, 48).padding(.leading, 372) }
        }
        .background {
            RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFAF9F5))
                .shadow(color: Color(hex: 0x3C321E).opacity(0.14), radius: 20, y: 10)
        }
        .overlay { RoundedRectangle(cornerRadius: 4).stroke(V3.line).allowsHitTesting(false) }
    }
}

/// 选中项下面那一笔。
struct WEPickLine: View {
    var body: some View {
        if let image = BundledImage.named("written-pick", "svg", in: "Career/Sheet") {
            Image(nsImage: image).resizable().frame(height: 8).accessibilityHidden(true)
        }
    }
}

/// 左栏的一行（`.wb-list`）。
struct WEListRow: View {
    let title: String
    var detail: String? = nil
    let on: Bool
    /// 目录下半部分的三节用大一号的字
    var large = false
    let action: () -> Void

    var body: some View {
        HoverRegion { hovering in
            Button(action: action) {
                HStack(spacing: 16) {
                    Text(title).font(V3.sans(large ? 16 : 14, weight: on || large ? .medium : .regular))
                        .foregroundStyle(on || large || hovering ? V3.txt : V3.sub).lineLimit(1)
                        .padding(.top, 5).padding(.bottom, 7)
                        .background(alignment: .bottom) { if on { WEPickLine() } }
                    Spacer(minLength: 0)
                    if let detail { Text(detail).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize() }
                }
                .frame(minHeight: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// 蓝色文字链（`.v3-link.is-blue.is-md`）。
private struct WELink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        HoverRegion { hovering in
            Button(action: action) {
                Text(title).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.link).underline(hovering).contentShape(Rectangle())
            }.buttonStyle(.plain).pointingHandCursor()
        }
    }
}
