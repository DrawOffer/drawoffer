import DrawOfferCore
import SwiftUI

/// 面经题库（Web `features/interview-notes/InterviewNotesPage.tsx`）：题库 → 面经详情；我的收藏、我的投稿从页头进。
/// macOS 稿 09B · 面经题库 01 分区（289:2934）。
struct InterviewNotesView: View {
    enum Route: Hashable {
        case favorites, mine, detail(String)
        /// 作为上一级时面包屑上的名字
        var title: String { switch self { case .favorites: "我的收藏"; case .mine: "我的投稿"; case .detail: "面经题库" } }
    }

    /// 别处带来的面经编号；"" 为题库首页。
    @Binding var incoming: String?
    /// 打开题库首页时先选好的方向
    @Binding var direction: String?
    @State private var path: [Route] = []
    @State private var library = NoteLibrary()

    var body: some View {
        ZStack {
            // 题库一直挂着、只是藏起来：看完详情返回时条件、已翻到的页与滚动位置都还在。
            NoteLibraryPage(model: library, open: { path = [.detail($0)] }, show: { path = [$0] })
                .opacity(path.isEmpty ? 1 : 0).allowsHitTesting(path.isEmpty).accessibilityHidden(!path.isEmpty)
            switch path.last {
            case .favorites: NoteFavoritesPage(back: { path = [] }, open: { path.append(.detail($0)) }).background(.white)
            case .mine: NoteMinePage(back: { path = [] }, open: { path.append(.detail($0)) }, changed: { library.reload() }).background(.white)
            case .detail(let id):
                NoteDetailPage(id: id, parent: path.dropLast().last?.title ?? "面经题库", back: { path.removeLast() }, browse: { path = [] }, library: library)
                    .id(id).background(.white)
            case nil: EmptyView()
            }
        }
        .onChange(of: incoming, initial: true) { _, id in
            guard let id else { return }
            incoming = nil
            path = id.isEmpty ? [] : [.detail(id)]
            if let picked = direction { direction = nil; library.show(direction: picked) }
        }
    }
}

// MARK: - 共用

extension V3 {
    /// `--ds-color-warning-text`
    static let warnText = Color(hex: 0xB8691C)
}

/// 公司图标；没填公司的模拟面试用 DrawOffer 标志（`logo_fallback: brand`）。
struct NoteLogo: View {
    let note: NoteCard
    let size: CGFloat
    var body: some View {
        if note.logoUrl == nil, note.logoFallback == "brand" {
            BrandMark().padding(size * 0.12).frame(width: size, height: size)
                .background(V3.field, in: RoundedRectangle(cornerRadius: size >= 48 ? 12 : 6)).accessibilityHidden(true)
        } else {
            PoolLogo(name: note.companyName?.nonEmptyValue ?? "企", url: note.logoUrl ?? "", size: size, filled: true)
        }
    }
}

struct NoteSourceTag: View {
    let source: NoteCard.Source
    var body: some View {
        let real = source == .interview
        Text(source.label).font(V3.sans(11)).foregroundStyle(real ? V3.blue : V3.sub).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).frame(height: 20).background(real ? V3.blueSoft : V3.field, in: RoundedRectangle(cornerRadius: 4))
    }
}

/// 一张面经卡（`.notes-card`）。
private struct NoteCardView: View {
    let note: NoteCard
    let open: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    NoteLogo(note: note, size: 24)
                    Text(note.companyName?.nonEmptyValue ?? "未填写公司").font(V3.sans(13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    NoteSourceTag(source: note.sourceType)
                }
                Text(note.heading).font(V3.sans(17, weight: .semibold)).lineLimit(1).frame(height: 24).padding(.top, 16)
                HStack(spacing: 12) {
                    Text("\(note.questionCount) 题 · \(note.shortDate)").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) { Image(systemName: "heart").font(.system(size: 12)); Text("\(note.likeCount)") }
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(note.likeCount) 人点赞")
                }
                .font(V3.sans(13)).foregroundStyle(V3.fnt).frame(height: 20).padding(.top, 10)
            }
            .foregroundStyle(V3.txt).padding(.horizontal, 20).padding(.vertical, 18)
            .modifier(NoteCardFrame(hover: hover))
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct NoteCardFrame: ViewModifier {
    var hover = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        content.frame(maxWidth: .infinity, alignment: .leading).background(.white, in: shape)
            .overlay(shape.strokeBorder(hover ? V3.fnt2 : V3.cl)).contentShape(shape)
    }
}

/// 卡片网格：三列，内容区窄时两列。
struct NoteGrid<Content: View>: View {
    @State private var width: CGFloat = 0
    @ViewBuilder let content: () -> Content
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 16), count: width > 0 && width < 790 ? 2 : 3), spacing: 16, content: content)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }
}

struct NoteCards: View {
    let items: [NoteCard]
    let open: (String) -> Void
    var body: some View { NoteGrid { ForEach(items) { note in NoteCardView(note: note) { open(note.id) } } } }
}

/// 列表底：滚到这里自动取下一页；这一页没取到时留着可点的「加载更多」。
struct NoteMore: View {
    let cursor: String?
    let loading: Bool
    let more: () async -> Void
    var body: some View {
        if let cursor {
            // 用 ZStack 而不是 Group：Group 上的 onAppear 会挂到分支里，取失败换回按钮时又自动请求一次
            ZStack {
                if loading { V3SpinnerLine(label: "正在加载更多…") }
                else { Button("加载更多") { Task { await more() } }.buttonStyle(MockLinkStyle(color: V3.sub)) }
            }
            .frame(maxWidth: .infinity).padding(.top, 24).padding(.bottom, 8)
                .onAppear { Task { await more() } }.id(cursor)
        }
    }
}

/// 空状态（稿 01.14、01.16、01.19）：居中的衬线标题、一句说明和一个按钮。
struct NoteEmpty<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(V3.serif(24)).foregroundStyle(V3.txt).lineHeight(24, 34, .serif)
            Text(message).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).padding(.top, 6)
            HStack(spacing: 12) { actions() }.padding(.top, 24)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 180).padding(.bottom, 60)
    }
}
