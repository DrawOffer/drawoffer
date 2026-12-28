import DrawOfferCore
import SwiftUI

// 新用户几屏共用的画面（Web `scene/PaperScene.tsx`，Figma 02A1）：小人推着一张大简历，站在地面上。
// 纸上放什么由各屏给：空白简历、正在读的原文件、排好版的简历。

/// `time` 是进场走了多少毫秒：小人推着纸从左边走进来。`content` 铺在纸里面，坐标从纸的左上角往里 2 算起。
struct HomePaperScene<Content: View>: View {
    /// 纸里面放内容的地方，让出边线
    static var inside: CGRect { HomeFigures.paper.insetBy(dx: 2, dy: 2) }
    var time = Double.infinity
    var gaze = CGSize.zero
    @ViewBuilder var content: () -> Content
    @Environment(\.sketchScale) private var k
    private static var lasts: Double { 1500 }

    var body: some View {
        let u = time >= Self.lasts ? 1 : Ease.span(time, 0, Self.lasts), box = Self.inside
        SketchCanvas {
            SketchGroup(move: .init(translationX: -96 * pow(1 - u, 2.2), y: 0), opacity: time >= 260 ? 1 : Ease.span(time, 0, 260)) {
                SketchLayer(HomeArt.paperBack)
                SketchLayer(HomeArt.paperSheet)
                ZStack(alignment: .topLeading, content: content).frame(width: box.width * k, height: box.height * k, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 4 * k)).sketchTop(box.minX, box.minY)
                SketchLayer(HomeArt.paperFrame)
                HomePerson(walker: HomeArt.pusher, time: time, lasts: Self.lasts, gaze: gaze)
            }
            SketchLayer(HomeArt.floor)
        }
    }
}

/// 左栏：一行小标题、衬线大标题（`word` 下面两笔朱砂线）、两行说明；换成另一屏的文字时轻轻接上。
struct HomeIntro: View {
    let eyebrow, title, word: String
    let lines: [String]
    @Environment(\.sketchScale) private var k
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false

    var body: some View {
        let at = word.isEmpty ? nil : title.range(of: word)
        SketchCanvas {
            SketchWords(eyebrow, x: 56, y: 98, size: 16, bold: true, width: 420)
            HomeTitleLine(head: at.map { String(title[..<$0.lowerBound]) } ?? title, word: at == nil ? "" : word, rest: at.map { String(title[$0.upperBound...]) } ?? "", size: 36)
                .sketchPlace(.baseline(56, 157, .left, width: nil))
            ForEach(Array(lines.enumerated()), id: \.offset) { SketchWords($1, x: 56, y: 199.5 + Double($0) * 22, tone: .soft) }
        }
        .opacity(shown || still ? 1 : 0).offset(y: shown || still ? 0 : 6 * k)
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
    }
}

/// 左下角写着技术名的一块纸；`move` 是小绘搬着它时的变换。
struct HomeTile: View {
    let index: Int
    let name: String
    var move = CGAffineTransform.identity
    var opacity = 1.0
    @Environment(\.sketchScale) private var k
    /// 名称比纸块宽时先缩小字号，再从中间断开
    private static let breaks = ["Elasticsearch": "Elastic\u{200b}search", "OpenSearch": "Open\u{200b}Search", "ClickHouse": "Click\u{200b}House", "ShardingSphere": "Sharding\u{200b}Sphere"]

    var body: some View {
        typealias Tile = HomeFigures.Tile
        let text = Self.breaks[name] ?? name
        let widest = text.split { $0.isWhitespace || $0 == "\u{200b}" }.map { SketchText.width(String($0)) }.max() ?? 0
        let size = [12.0, 11, 10].first { widest * $0 <= Tile.size - 7 } ?? 10
        return SketchGroup(move: move, opacity: opacity) {
            SketchLayer(HomeArt.tiles[index])
            Text(verbatim: text).font(V3.sans(SketchType.size(size, k))).foregroundStyle(MockPalette.sub).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                .frame(width: 58 * k, height: Tile.size * k).sketchTop(Tile.x(index) + 3, Tile.y)
        }.accessibilityElement(children: .combine)
    }
}
