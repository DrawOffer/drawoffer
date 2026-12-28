import DrawOfferCore
import SwiftUI

/// 面经详情（稿 01.07）：左侧题目目录（追问和原题同级列出），右侧所有题连续往下排。
struct NoteDetailPage: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let id: String
    /// 上一级的名字：题库、我的收藏或我的投稿
    let parent: String
    let back: () -> Void
    let browse: () -> Void
    let library: NoteLibrary
    @State private var note: NoteDetail?
    @State private var failure: Failure?
    @State private var tick = 0
    @State private var liking = false
    @State private var saving = false
    @State private var notice: MockNotice?
    private enum Failure { case missing, other }

    var body: some View {
        GeometryReader { window in
            ScrollViewReader { reader in
                V3Page {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolCrumbs(label: parent, back: back, current: note?.card.companyName)
                        if let note {
                            head(note).padding(.top, 20)
                            if note.status != .published { state(note).padding(.top, 16) }
                            NoteQuestions(note: note, viewport: window.size.height, split: V3Page<EmptyView>.split(card: window.size.width),
                                          jump: { anchor in withAnimation(.easeInOut(duration: 0.35)) { reader.scrollTo(anchor, anchor: .top) } },
                                          ask: note.status == .published ? { ask(note, $0) } : nil)
                        } else if failure == .missing {
                            NoteEmpty(title: "这份面经已不可用", message: "它可能已被投稿人或平台下架。") { Button("浏览面经", action: browse).buttonStyle(PoolGhostStyle()) }
                        } else if failure == .other {
                            V3LoadFailed { failure = nil; tick += 1 }.padding(.top, 28)
                        } else {
                            V3Loading("正在加载面经…").frame(maxWidth: .infinity).padding(.top, 200)
                        }
                    }
                }
            }
        }
        .overlay { MockNoticeToast(notice: $notice) }
        .task(id: tick) { await load() }
    }

    private func head(_ note: NoteDetail) -> some View {
        HStack(spacing: 20) {
            NoteLogo(note: note.card, size: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(note.card.heading).font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 40, .serif)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    NoteSourceTag(source: note.card.sourceType)
                    if let company = note.card.companyName?.nonEmptyValue { Text(company).lineLimit(1); Text("·").foregroundStyle(V3.fnt2) }
                    Text("\(note.card.interviewDate) 面试").lineLimit(1)
                }.font(V3.sans(13)).foregroundStyle(V3.fnt).frame(height: 22)
                jobLine(note.job)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if note.status == .published { actions(note).fixedSize() }
        }
        .padding(.bottom, 28).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
    }

    @ViewBuilder private func jobLine(_ job: NoteJob?) -> some View {
        let meta = ([job?.location ?? ""] + (job?.tags ?? [])).filter { !$0.isEmpty }.joined(separator: " · ")
        if !meta.isEmpty || job?.poolJobId != nil {
            HStack(spacing: 12) {
                if !meta.isEmpty { Text(meta).font(V3.sans(13)).foregroundStyle(V3.sub).lineLimit(1) }
                if let id = job?.poolJobId {
                    Button { router?.jump(.poolJob(id)) } label: { Text("岗位详情"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium)) }
                        .buttonStyle(NotePillStyle(height: 28, size: 12))
                }
            }
        }
    }

    private func actions(_ note: NoteDetail) -> some View {
        HStack(spacing: 8) {
            Button { Task { await favorite(note) } } label: {
                Image(systemName: note.favorited ? "bookmark.fill" : "bookmark").font(.system(size: 12)); Text(note.favorited ? "已收藏" : "收藏")
            }.buttonStyle(NotePillStyle()).disabled(saving).accessibilityAddTraits(note.favorited ? .isSelected : [])
            Button { Task { await like(note) } } label: {
                Image(systemName: note.liked ? "heart.fill" : "heart").font(.system(size: 12)); Text("\(note.card.likeCount)")
            }
            .buttonStyle(NotePillStyle(liked: note.liked)).disabled(liking || note.isMine).help(note.isMine ? "不能给自己的投稿点赞" : "")
            .accessibilityLabel(note.liked ? "取消点赞" : "点赞").accessibilityValue("\(note.card.likeCount)")
            let count = note.content.practiceCount
            if count > 0 {
                Button("照这份面经练一场") { router?.jump(.mockNote(.init(id: note.card.id, label: note.card.title, count: count))) }
                    .buttonStyle(CareerPillStyle(kind: .dark)).help("按原来的顺序提问，追问也照原样问")
            }
        }
    }

    private func state(_ note: NoteDetail) -> some View {
        Text(note.resultText ?? (note.status == .pending ? "审核中，通过前只有你能看到。" : "这份投稿已撤下，只有你能看到。"))
            .font(V3.sans(13)).foregroundStyle(note.resultText == nil ? V3.sub : V3.warnText).fixedSize(horizontal: false, vertical: true)
    }

    private func ask(_ note: NoteDetail, _ number: Int) { router?.jump(.askNote(.init(id: note.card.id, label: note.card.title, number: number))) }

    private func load() async {
        do { note = try await session.api.send(InterviewNotesAPI.detail(id)) }
        catch {
            guard !Task.isCancelled else { return }
            if case APIError.server(let status, let code) = error, status == 404 || code == "INTERVIEW_NOTE_NOT_FOUND" { failure = .missing } else { failure = .other }
        }
    }

    private func like(_ current: NoteDetail) async {
        guard !liking, !current.isMine else { return }
        liking = true
        defer { liking = false }
        do {
            let result = try await session.api.send(InterviewNotesAPI.like(id, on: !current.liked))
            note?.liked = result.liked; note?.card.likeCount = result.likeCount
            library.liked(id, count: result.likeCount)
        } catch { notice = MockNotice(title: InterviewNotesAPI.errorMessage(error, fallback: "没能点赞，请稍后再试。")) }
    }

    private func favorite(_ current: NoteDetail) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let result = try await session.api.send(InterviewNotesAPI.favorite(id, on: !current.favorited))
            if result.favorited != current.favorited { library.favorited(result.favorited) }
            note?.favorited = result.favorited
            notice = MockNotice(kind: .success, title: result.favorited ? "已收藏，可以在「我的收藏」里找到" : "已取消收藏")
        } catch { notice = MockNotice(title: InterviewNotesAPI.errorMessage(error, fallback: "没能收藏，请稍后再试。")) }
    }
}

/// 白底描边胶囊；点过赞的红字浅红底。
private struct NotePillStyle: ButtonStyle {
    var height: CGFloat = 36
    var size: CGFloat = 14
    var liked = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.label }.font(V3.sans(size, weight: .medium)).foregroundStyle(liked ? V3.red : V3.txt).lineLimit(1).fixedSize()
            .padding(.horizontal, height >= 36 ? 18 : 12).frame(height: height)
            .background(liked ? V3.redSoft : configuration.isPressed ? V3.field : .white, in: Capsule())
            .overlay(Capsule().strokeBorder(liked ? Color(hex: 0xF2CFCF) : V3.cl)).opacity(enabled ? 1 : 0.5).contentShape(Capsule())
    }
}

// MARK: - 题目

private struct NoteQuestions: View {
    let note: NoteDetail
    let viewport: CGFloat
    let split: (side: CGFloat, gap: CGFloat)
    let jump: (String) -> Void
    /// 只有已发布的面经能问 AI
    let ask: ((Int) -> Void)?
    @State private var current = 0
    @State private var inBand: Set<Int> = []
    /// 点目录跳转途中不让经过的题抢走高亮
    @State private var jumping: Int?
    @State private var height: CGFloat = 0

    private var questions: [NoteQuestion] { note.content.questions }
    private var followTotal: Int { questions.reduce(0) { $0 + $1.followUps.count } }

    var body: some View {
        if !questions.isEmpty {
            HStack(alignment: .top, spacing: 0) {
                contents.frame(width: split.side)
                VStack(alignment: .leading, spacing: 0) { ForEach(questions.indices, id: \.self) { group($0) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, split.gap)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            }
            .task(id: jumping) {
                guard jumping != nil else { return }
                try? await Task.sleep(for: .milliseconds(1200))
                if !Task.isCancelled { jumping = nil }
            }
        }
    }

    // MARK: 目录

    /// 目录跟着页面走，滚到题目区后停在顶上；比窗口高时自己滚。
    private var contents: some View {
        let rows = questions.count + followTotal
        let full = CGFloat(rows) * 36 + 80, limit = max(200, viewport - 32), shown = min(full, limit), room = max(0, height - shown)
        return ScrollViewReader { reader in
            Group {
                if full > limit { ScrollView { list } } else { list }
            }
            .onChange(of: current) { _, index in withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo("toc-\(index)") } }
        }
        .frame(height: shown, alignment: .top)
        .overlay(alignment: .trailing) { Rectangle().fill(V3.line).frame(width: 1) }
        .visualEffect { content, proxy in content.offset(y: min(room, max(0, 16 - proxy.frame(in: .scrollView(axis: .vertical)).minY))) }
        .accessibilityElement(children: .contain).accessibilityLabel("面试问题")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("面试问题").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                Text("\(questions.count) 题 · \(followTotal) 条追问").font(V3.sans(12)).foregroundStyle(V3.fnt)
            }.frame(height: 22).padding(.leading, 12).padding(.bottom, 10)
            ForEach(questions.indices, id: \.self) { index in
                let active = index == current
                VStack(spacing: 0) {
                    row(String(format: "%02d", index + 1), questions[index].text, active: active) { open(index, Self.anchor(index)) }
                    ForEach(questions[index].followUps.indices, id: \.self) { at in
                        row("\(index + 1).\(at + 1)", questions[index].followUps[at], active: active, follow: true) { open(index, Self.anchor(index, at)) }
                    }
                }
                .background(active ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 8)).id("toc-\(index)")
            }
        }.padding(.vertical, 24).padding(.trailing, 20)
    }

    private func row(_ number: String, _ text: String, active: Bool, follow: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(number).font(V3.number(12, weight: .regular)).foregroundStyle(follow ? V3.warnText : active ? V3.txt : V3.fnt2).fixedSize().frame(width: 24, alignment: .leading)
                Text(text.replacingOccurrences(of: "\n", with: " ")).font(V3.sans(14, weight: active && !follow ? .medium : .regular)).foregroundStyle(active ? V3.txt : V3.sub).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private static func anchor(_ index: Int, _ follow: Int? = nil) -> String { "note-q-\(index)" + (follow.map { "-\($0)" } ?? "") }

    private func open(_ index: Int, _ anchor: String) { jumping = index; current = index; jump(anchor) }

    // MARK: 正文

    private func group(_ index: Int) -> some View {
        let question = questions[index]
        return VStack(alignment: .leading, spacing: 0) {
            if index > 0 { Rectangle().fill(V3.line).frame(height: 1) }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("第 \(index + 1) 题").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                    Spacer(minLength: 12)
                    if let ask { Button { ask(index + 1) } label: { Image(systemName: "sparkles").font(.system(size: 12)); Text("问 AI 这道题") }.buttonStyle(NotePillStyle(height: 32, size: 13)) }
                }.frame(minHeight: 32).padding(.bottom, 12)
                title(question.text)
                NoteAnswerView(text: question.answer, kind: question.answerKind, tagged: true)
            }.padding(.top, index == 0 ? 24 : 28).padding(.bottom, 28).id(Self.anchor(index))
            ForEach(question.followUps.indices, id: \.self) { at in
                Rectangle().fill(V3.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 0) {
                    Text("追问 \(index + 1).\(at + 1)").font(V3.sans(12, weight: .medium)).foregroundStyle(V3.warnText).frame(height: 18).padding(.bottom, 8)
                    title(question.followUps[at])
                    NoteAnswerView(text: Self.item(question.followUpAnswers, at), kind: Self.item(question.followUpAnswerKinds, at), tagged: (question.answer ?? "").isEmpty && at == 0)
                }.padding(.vertical, 28).id(Self.anchor(index, at))
            }
        }
        // 窗口上方 30% 这条带子里的第一道题就是当前题；一道题连同追问是一组
        .onGeometryChange(for: Bool.self, of: { proxy in
            guard let shown = proxy.bounds(of: .scrollView(axis: .vertical)) else { return false }
            return shown.minY < proxy.size.height && shown.minY + shown.height * 0.3 > 0
        }) { visible in
            if visible { inBand.insert(index) } else { inBand.remove(index) }
            guard let first = inBand.min() else { return }
            if let target = jumping { if inBand.contains(target) { jumping = nil } } else { current = first }
        }
    }

    private static func item<Value>(_ list: [Value?]?, _ index: Int) -> Value? { list.flatMap { $0.indices.contains(index) ? $0[index] : nil } }

    private func title(_ text: String) -> some View {
        Text(text).font(V3.serif(20)).foregroundStyle(V3.txt).lineHeight(20, 30, .serif).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 答案（`NoteAnswer` 解析出的几种块）；没有答案时不画。
private struct NoteAnswerView: View {
    let text: String?
    let kind: NoteQuestion.AnswerKind?
    /// 「AI 生成，仅供参考」每道题只出现一次
    let tagged: Bool
    private static let parsed = Memo<[NoteAnswer.Block]>(limit: 200)
    private static let styled = Memo<AttributedString>(limit: 2000)

    var body: some View {
        let source = text ?? ""
        let blocks = Self.parsed(source) { NoteAnswer.parse(source) }
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(kind == .approach ? "回答思路" : "参考答案").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                    if tagged { Text("AI 生成，仅供参考").font(V3.sans(12)).foregroundStyle(V3.fnt).padding(.horizontal, 6).frame(height: 20).background(V3.field, in: RoundedRectangle(cornerRadius: 4)) }
                }.frame(height: 22).padding(.bottom, 8)
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, item in
                    block(item).padding(.top, index == 0 ? 0 : Self.isItem(item) && Self.isItem(blocks[index - 1]) ? 4 : 12)
                }
            }.padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func isItem(_ block: NoteAnswer.Block) -> Bool { if case .item = block { true } else { false } }

    @ViewBuilder private func block(_ block: NoteAnswer.Block) -> some View {
        switch block {
        case .text(let text): line(text)
        case .bold(let text): line(text).fontWeight(.medium)
        case .quote(let text): line(text, V3.sub).padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(V3.line).frame(width: 2) }
        case .item(let marker, let text, let depth):
            HStack(alignment: .top, spacing: 0) {
                Group {
                    if let marker { Text(marker).font(V3.number(14, weight: .regular)).foregroundStyle(V3.sub) } else { Text("•").font(V3.sans(14)).foregroundStyle(V3.fnt) }
                }.fixedSize().frame(minWidth: 20, alignment: .leading).frame(height: 24)
                line(text)
            }.padding(.leading, CGFloat(depth) * 20)
        case .code(let code):
            ScrollView(.horizontal) {
                Text(verbatim: code).font(.system(size: 13, design: .monospaced)).foregroundStyle(V3.txt).lineSpacing(4).fixedSize().textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 12)
            }.background(V3.field, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func line(_ text: String, _ color: Color = V3.txt) -> some View {
        Text(Self.styled(text) { Self.style(text) }).font(V3.sans(14)).foregroundStyle(color).lineHeight(14, 24)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    /// 只留加粗、斜体和行内代码；链接按普通文字显示。
    private static func style(_ source: String) -> AttributedString {
        var text = (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(source)
        text.link = nil
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true { text[run.range].font = .system(size: 13, design: .monospaced) }
        return text
    }
}

// MARK: - 对话里的面经引用

/// 用户消息上方的面经引用卡（Web `.assistant-note-quote`）：点开看这份面经。
struct AssistantNoteQuote: View {
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let quote: NoteQuote
    @State private var hover = false
    var body: some View {
        Button { router?.jump(.note(quote.id)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(quote.head).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
                if !quote.question.isEmpty { Text(quote.question).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22) }
                if !quote.followUp.isEmpty { Text(quote.followUp).font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20) }
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: 400, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(hover ? V3.fnt2 : V3.cl)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
