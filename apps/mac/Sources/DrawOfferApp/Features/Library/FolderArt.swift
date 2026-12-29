import DrawOfferCore
import SwiftUI

extension LibraryColor {
    static let choices: [(color: LibraryColor, label: String)] = [(.blue, "蓝色"), (.green, "绿色"), (.orange, "橙色"), (.purple, "紫色"), (.red, "红色"), (.yellow, "黄色"), (.gray, "灰色")]
    fileprivate var hex: UInt32 {
        switch self {
        case .blue, .unknown: 0x3F6FD8
        case .green: 0x3B9A5B
        case .orange: 0xD9822B
        case .purple: 0x8A5CC7
        case .red: 0xD64545
        case .yellow: 0xD9A23A
        case .gray: 0x6C6C65
        }
    }
    var tint: Color { Color(hex: hex) }
    /// 混进黑或白：`keep` 是原来的颜色占几成。
    fileprivate func mixed(_ keep: Double, with other: Double) -> Color {
        func part(_ shift: UInt32) -> Double { Double(hex >> shift & 0xFF) / 255 * keep + other * (1 - keep) }
        return Color(red: part(16), green: part(8), blue: part(0))
    }
}

/// 资料库的文件夹（Web `FolderArt`）：后板深一档、前板浅一档，中间插着最近的三份资料。画在 240×220 里按宽度缩放。
/// 打开时纸张上浮散开，前板以底边为轴向前倾，印在前板上的文字跟着一起倾。
struct FolderArt<Label: View>: View {
    let color: LibraryColor
    var papers: [DatasetRecord] = []
    var width: CGFloat = 152
    var open = false
    /// 鼠标正指着第几张纸，那一张抽出来摆正
    var lifted: Int? = nil
    @ViewBuilder var label: () -> Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func height(_ width: CGFloat) -> CGFloat { width * 220 / 240 }
    private struct Pose { let x, y, turn: CGFloat }
    private static var rest: [Pose] { [Pose(x: 30, y: 38, turn: 1), Pose(x: 38, y: 60, turn: -1), Pose(x: 46, y: 82, turn: 0.5)] }
    private static var spread: [Pose] { [Pose(x: 22, y: 8, turn: 3), Pose(x: 38, y: 36, turn: -1.5), Pose(x: 54, y: 64, turn: -3)] }
    private static var raised: [Pose] { [Pose(x: 24, y: -8, turn: 0), Pose(x: 44, y: 18, turn: 0), Pose(x: 52, y: 44, turn: 0)] }

    /// 打开以后这个位置上露出来的是第几张纸；前板和空处返回 nil。按打开的位置算，抽出来的那张不会因为移开而来回跳。
    static func paper(at point: CGPoint, width: CGFloat, count: Int) -> Int? {
        let x = point.x * 240 / width, y = point.y * 240 / width
        guard y < 124 else { return nil }
        return (0..<min(3, count)).last { CGRect(x: spread[$0].x, y: spread[$0].y, width: 168, height: 120).contains(CGPoint(x: x, y: y)) }
    }

    var body: some View {
        let k = width / 240
        ZStack(alignment: .topLeading) {
            FolderBack().fill(color.mixed(0.9, with: 0)).frame(width: 240 * k, height: 176 * k).offset(y: 44 * k)
            ForEach(Array(papers.prefix(3).enumerated()), id: \.element.id) { index, item in
                let raised = open && lifted == index, pose = raised ? Self.raised[index] : open ? Self.spread[index] : Self.rest[index]
                FolderPaper(item: item, k: k)
                    .shadow(color: .black.opacity(raised ? 0.12 : 0.05), radius: raised ? 10 : 2, y: raised ? 10 : -1)
                    .rotationEffect(.degrees(pose.turn)).offset(x: pose.x * k, y: pose.y * k)
                    .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26).delay(Double(index) * 0.02), value: open)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: lifted)
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12 * k).fill(color.mixed(0.84, with: 1))
                    .shadow(color: .black.opacity(open ? 0.1 : 0.05), radius: (open ? 7 : 3) * k, y: -2 * k)
                label()
            }
            .frame(width: 240 * k, height: 112 * k)
            .rotation3DEffect(.degrees(open ? -35 : 0), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.25)
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.3), value: open)
            .offset(y: 108 * k)
        }
        .frame(width: width, height: Self.height(width), alignment: .topLeading)
    }
}

extension FolderArt where Label == EmptyView {
    init(color: LibraryColor, papers: [DatasetRecord] = [], width: CGFloat, open: Bool = false) {
        self.init(color: color, papers: papers, width: width, open: open, lifted: nil) { EmptyView() }
    }
}

/// 后板：左上带一截标签，240×176。
private struct FolderBack: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 12))
        path.addArc(tangent1End: .zero, tangent2End: CGPoint(x: 12, y: 0), radius: 12)
        path.addLine(to: CGPoint(x: 78, y: 0))
        path.addCurve(to: CGPoint(x: 94, y: 10), control1: CGPoint(x: 86, y: 0), control2: CGPoint(x: 90, y: 4))
        path.addLine(to: CGPoint(x: 98, y: 16))
        path.addArc(tangent1End: CGPoint(x: 240, y: 16), tangent2End: CGPoint(x: 240, y: 28), radius: 12)
        path.addArc(tangent1End: CGPoint(x: 240, y: 176), tangent2End: CGPoint(x: 228, y: 176), radius: 12)
        path.addArc(tangent1End: CGPoint(x: 0, y: 176), tangent2End: CGPoint(x: 0, y: 164), radius: 12)
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / 240, y: rect.height / 176))
    }
}

/// 露在外面的一张纸：格式、文件名，下面几道灰条。168×120。
private struct FolderPaper: View {
    let item: DatasetRecord
    let k: CGFloat
    private static let lines: [(y: CGFloat, width: CGFloat)] = [(29, 146), (40, 128), (51, 138), (62, 84), (73, 120)]
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5 * k)
        ZStack(alignment: .topLeading) {
            shape.fill(.white)
            HStack(spacing: 6 * k) {
                Text(verbatim: String(item.format.prefix(4))).fontWeight(.medium).foregroundStyle(V3.fnt).fixedSize()
                Text(verbatim: item.displayName).foregroundStyle(V3.txt)
            }
            .font(V3.sans(12 * k)).lineLimit(1).frame(width: 146 * k, height: 18 * k, alignment: .leading).offset(x: 11 * k, y: 4 * k)
            ForEach(Self.lines, id: \.y) { line in Capsule().fill(V3.line).frame(width: line.width * k, height: 4 * k).offset(x: 11 * k, y: line.y * k) }
            shape.strokeBorder(V3.cl)
        }
        .frame(width: 168 * k, height: 120 * k, alignment: .topLeading)
    }
}

/// 档案前板上的公司图标。
struct FolderLogo { let name: String, url: String }

/// 首页的一只文件夹：点开进去，点探出来的纸直接打开那份资料，鼠标指着时右上角有 ⋯。
struct FolderTile<Actions: View>: View {
    let name: String
    let meta: String
    let color: LibraryColor
    let papers: [DatasetRecord]
    var logo: FolderLogo? = nil
    var strong = false
    var faded = false
    let api: any APIClient
    let open: () -> Void
    let openPaper: (DatasetRecord) -> Void
    @ViewBuilder let actions: () -> Actions
    @State private var hover = false
    @State private var lifted: Int?
    @FocusState private var focused: Bool

    var body: some View {
        Button { if let lifted, papers.indices.contains(lifted) { openPaper(papers[lifted]) } else { open() } } label: {
            FolderArt(color: color, papers: papers, open: hover, lifted: lifted) {
                HStack(spacing: 8) {
                    if let logo { CompanyLogo(name: logo.name, url: logo.url, api: api, size: 34, corner: 8) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name).font(V3.sans(14, weight: .medium)).frame(height: 22)
                        Text(verbatim: meta).font(V3.sans(12, weight: strong ? .semibold : .regular)).opacity(strong ? 1 : 0.92).frame(height: 18)
                    }
                }
                .foregroundStyle(.white).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 19)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focused($focused).help(lifted.flatMap { papers.indices.contains($0) ? papers[$0].displayName : nil } ?? name)
        .accessibilityLabel("打开「\(name)」，\(meta)")
        .overlay(alignment: .topTrailing) {
            if hover || focused { Menu(content: actions) {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.txt).frame(width: 26, height: 26)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("「\(name)」操作菜单").padding(.top, 82).padding(.trailing, 8) }
        }
        .opacity(faded ? (hover ? 0.8 : 0.55) : 1)
        .onContinuousHover { phase in
            if case .active(let point) = phase { hover = true; lifted = FolderArt<EmptyView>.paper(at: point, width: 152, count: papers.count) }
            else { hover = false; lifted = nil }
        }
    }
}

/// 一排排文件夹：152 宽，横向两端对齐，最后一排靠左。
struct FolderGrid<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: () -> Content
    static func columns(_ width: CGFloat) -> (count: Int, gap: CGFloat) {
        let count = max(1, Int((width + 24) / 176))
        return (count, width > 900 && count > 1 ? (width - CGFloat(count) * 152) / CGFloat(count - 1) : 24)
    }
    var body: some View {
        let (count, gap) = Self.columns(width)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(152), spacing: gap), count: count), alignment: .leading, spacing: 24, content: content)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
    }
}

/// 文件夹没读到时的一排骨架。
struct FolderSkeletons: View {
    let width: CGFloat
    let label: String
    var body: some View {
        let (count, gap) = FolderGrid<EmptyView>.columns(width)
        HStack(spacing: gap) {
            ForEach(0..<min(9, count), id: \.self) { index in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(V3.sk2).frame(width: 64, height: 40).offset(y: 28)
                    RoundedRectangle(cornerRadius: 8).fill(V3.sk2).frame(width: 152, height: 60).offset(y: 38)
                    ForEach(0..<3, id: \.self) { paper in
                        RoundedRectangle(cornerRadius: 3).fill(.white).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(V3.cl))
                            .overlay(alignment: .topLeading) { V3Skeleton(width: 64, height: 5, radius: 2).padding(7) }
                            .frame(width: 107, height: 50).offset(x: [19, 24, 29][paper], y: [24, 38, 52][paper])
                    }
                    V3Skeleton(width: 152, height: 71, radius: 8).offset(y: 68)
                    Capsule().fill(.white).frame(width: [70, 56, 64][index % 3], height: 8).offset(x: 12, y: 92)
                    Capsule().fill(.white).frame(width: [96, 84, 90][index % 3], height: 6).offset(x: 12, y: 113)
                }.frame(width: 152, height: FolderArt<EmptyView>.height(152), alignment: .topLeading)
            }
        }
        .padding(.top, 8).accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}
