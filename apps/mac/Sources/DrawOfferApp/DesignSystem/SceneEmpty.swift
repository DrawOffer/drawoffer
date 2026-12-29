import SwiftUI

/// 整页都没有内容时的空状态（Web `EmptyState scene`）：大图 560×224 + 衬线 24 标题 + 一行说明 + 按钮。
/// 操作放在这里，页头不再重复放同一个按钮；按钮用 `V3ButtonStyle(height: 44, width: 148)`。
struct SceneEmpty<Actions: View>: View {
    /// `Resources/Branding/Empty` 里的图名。
    let scene: String
    let title: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            if let image = BundledImage.named(scene, "svg", in: "Branding/Empty") {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 560, height: 224).accessibilityHidden(true)
            }
            Text(title).font(V3.serif(24)).foregroundStyle(V3.txt).lineHeight(24, 32, .serif).padding(.top, 28)
            Text(detail).font(V3.sans(14)).foregroundStyle(V3.sub).multilineTextAlignment(.center).lineHeight(14, 22).padding(.top, 8)
            HStack(spacing: 12, content: actions).padding(.top, 28)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .contain)
    }
}
