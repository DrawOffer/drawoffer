import SwiftUI

/// 「我的简历」和「简历模板」共用的卡片网格：每张至少 200 宽、列距 20、行距 32，同一个窗口宽度下两页的卡片一样大。
struct PaperGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 20, alignment: .top)], alignment: .leading, spacing: 32, content: content)
    }
}

/// 卡片里纸面的圆角。
enum PaperCard { static let radius: CGFloat = 10 }

extension View {
    /// 卡片里的 A4 纸面：圆角 10、不描边，只靠很淡的投影和页面分开，悬停时投影加深。
    func paperCard(hover: Bool) -> some View {
        aspectRatio(210.0 / 297, contentMode: .fit).background(.white).clipShape(RoundedRectangle(cornerRadius: PaperCard.radius))
            .shadow(color: .black.opacity(hover ? 0.14 : 0.07), radius: hover ? 10 : 6, y: hover ? 4 : 2)
    }

    /// 纸面下面的两行：名称 16 高、距纸面 14；第二行（标签或时间）20 高、距名称 4。
    func paperCardName() -> some View {
        font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.tail).frame(height: 16).padding(.top, 14)
    }
    func paperCardMeta() -> some View { frame(height: 20).padding(.top, 4) }

    /// 空状态、加载失败：在页头下面剩下的高度里居中（放在 `V3Page` 里用）。
    func pageCentered() -> some View {
        frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { height, _ in max(320, height - V3PageMetrics.top - V3PageMetrics.head - 60) }
    }
}
