import SwiftUI

// 全端唯一的空状态（Web `components/ui/empty-state.tsx`、`design-system/components/empty.css`）。按空出来的地方多大选一种：
// `SceneEmpty` 整页都没有内容；`SpotEmpty` 页面里的一块没有内容、筛选无结果；`V3LoadFailed` 没加载出来；`LineEmpty` 弹窗、小面板里的一行灰字。
// 整页为空时操作放在这里，页头不再重复放同一个按钮。

/// 整页：大图 560×224 + 衬线 24 标题 + 一行说明 + 44 高按钮（主操作黑、次操作白，用 `.scene(_:)`）。
struct SceneEmpty<Actions: View>: View {
    /// `Resources/Branding/Empty` 里的图名。
    let scene: String
    let title: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            EmptyArt(name: scene, width: 560, height: 224)
            Text(title).font(V3.serif(24)).foregroundStyle(V3.txt).lineHeight(24, 32, .serif).padding(.top, 28).accessibilityAddTraits(.isHeader)
            Text(detail).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).frame(maxWidth: 480).padding(.top, 8)
            if Actions.self != EmptyView.self { HStack(spacing: 12, content: actions).padding(.top, 28) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .modifier(EmptyPlacement(ratio: 0.4))
    }
}

/// 中号：小图 160×112 + 16 号标题 + 说明 + 36 高白底按钮（用 `.spot`）。
struct SpotEmpty<Actions: View>: View {
    let spot: String
    let title: String
    var detail: String? = nil
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            EmptyArt(name: spot, width: 160, height: 112)
            Text(title).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).lineHeight(16, 24).padding(.top, 16).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).frame(maxWidth: 480).padding(.top, 6) }
            if Actions.self != EmptyView.self { HStack(spacing: 12, content: actions).padding(.top, 20) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .modifier(EmptyPlacement(ratio: 0.37))
    }
}

extension SpotEmpty where Actions == EmptyView {
    init(spot: String, title: String, detail: String? = nil) { self.init(spot: spot, title: title, detail: detail) { EmptyView() } }
}

/// 加载失败：文案默认一致，只有意思不同时才传自己的。
struct V3LoadFailed: View {
    static let detail = "网络不稳定或服务暂时不可用，已有内容不受影响。"
    var title = "内容没有加载出来"
    var detail = Self.detail
    let retry: () -> Void
    var body: some View {
        SpotEmpty(spot: "failed", title: title, detail: detail) { Button("重新加载", action: retry).buttonStyle(.spot) }
    }
}

/// 弹窗里的加载失败：一行字加白底按钮，不放图。
struct LineFailed: View {
    let text: String
    var button = "重试"
    var size: CGFloat = 13, color = V3.sub, spacing: CGFloat = 12
    let retry: () -> Void
    var body: some View {
        VStack(spacing: spacing) {
            Text(text).font(V3.sans(size)).foregroundStyle(color).multilineTextAlignment(.center)
            Button(button, action: retry).buttonStyle(V3ButtonStyle())
        }.frame(maxWidth: .infinity)
    }
}

/// 小号：弹窗、小面板里的一行灰字，需要时加一个蓝色文字按钮，不放图。
struct LineEmpty: View {
    let text: String
    var link: (title: String, action: () -> Void)?
    var body: some View {
        VStack(spacing: 8) {
            Text(text).foregroundStyle(V3.sub).multilineTextAlignment(.center).lineHeight(13, 20)
            if let link { Button(link.title, action: link.action).buttonStyle(.plain).fontWeight(.medium).foregroundStyle(V3.link).pointingHandCursor() }
        }
        .font(V3.sans(13)).frame(maxWidth: .infinity).padding(.vertical, 32).padding(.horizontal, 16)
    }
}

extension ButtonStyle where Self == V3ButtonStyle {
    /// 整页空状态里的按钮
    static func scene(_ kind: V3ButtonStyle.Kind) -> V3ButtonStyle { V3ButtonStyle(kind: kind, height: 44, width: 148) }
    /// 中号空状态、加载失败里的按钮
    static var spot: V3ButtonStyle { V3ButtonStyle(kind: .ghost, height: 36, width: 132) }
}

private struct EmptyArt: View {
    let name: String
    let width: CGFloat, height: CGFloat
    var body: some View {
        if let image = BundledImage.named(name, "svg", in: "Branding/Empty") {
            Image(nsImage: image).resizable().aspectRatio(width / height, contentMode: .fit).frame(maxWidth: width).accessibilityHidden(true)
        }
    }
}

// MARK: - 上下位置（Web `useCenterInContent`）

private struct ContentCanvasKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// 内容区的高（页头算在内）；0 是不在页面里（弹窗），空状态用固定内边距
    fileprivate var contentCanvas: CGFloat {
        get { self[ContentCanvasKey.self] }
        set { self[ContentCanvasKey.self] = newValue }
    }
}

private let contentCanvasSpace = "content-canvas"

extension View {
    /// 标出整块内容区，里面的空状态按它的高度定上下位置。滚动页面放在滚动的内容上，`height` 传可视高度。
    func contentCanvas(height: CGFloat) -> some View { coordinateSpace(name: contentCanvasSpace).environment(\.contentCanvas, height) }
}

/// 上方留白占全部留白的 `ratio`，以整块内容区为准，不是只在页头下面那一半里居中；放不下时用固定内边距，不会压到页头。
private struct EmptyPlacement: ViewModifier {
    let ratio: CGFloat
    @Environment(\.contentCanvas) private var canvas
    @State private var block: CGFloat = 0
    @State private var top: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { block = $0 }
            .padding(.top, canvas > 0 ? max(48, ((canvas - block) * ratio - top).rounded()) : 48)
            .padding(.horizontal, 24).padding(.bottom, 40)
            // 占满剩下的高度、内容靠上：自己的顶边不随上面的留白变，不会来回算
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(contentCanvasSpace)).minY }) { top = $0 }
            .opacity(canvas > 0 && block == 0 ? 0 : 1)
            .accessibilityElement(children: .contain)
    }
}
