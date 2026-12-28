import SwiftUI

/// 挂在按钮旁边的窗口内浮层（macOS 稿 17 页 03 · A2 / A3）：不带箭头、不伸出窗口，点别处或按 Esc 关闭。
/// 用法：按钮上 `.anchoredPanel(isPresented:placement:width:)`，窗口根部（`WorkspaceView`）调用一次 `.anchoredPanelHost()`。
enum AnchoredPanelPlacement {
    /// 在按钮下方，左边对齐按钮
    case below
    /// 在按钮上方，左边对齐按钮
    case above
}

struct AnchoredPanelEntry {
    let id: String
    let anchor: Anchor<CGRect>
    let placement: AnchoredPanelPlacement
    /// 右边对齐按钮（默认左边）
    let trailing: Bool
    let width: CGFloat
    let corner: CGFloat
    let close: () -> Void
    /// 参数是浮层最多能有多高（到窗口边留 16），内容自己决定怎么滚动
    let view: (CGFloat) -> AnyView
}

struct AnchoredPanelKey: PreferenceKey {
    static var defaultValue: AnchoredPanelEntry? { nil }
    static func reduce(value: inout AnchoredPanelEntry?, nextValue: () -> AnchoredPanelEntry?) { value = value ?? nextValue() }
}

extension View {
    func anchoredPanel<Content: View>(isPresented: Binding<Bool>, placement: AnchoredPanelPlacement, trailing: Bool = false, width: CGFloat, corner: CGFloat = 14,
                                      @ViewBuilder content: @escaping (CGFloat) -> Content) -> some View {
        modifier(AnchoredPanelPresenter(isPresented: isPresented, placement: placement, trailing: trailing, width: width, corner: corner, panel: content))
    }

    /// 窗口根部调用一次：本视图里登记的浮层都画在它上面。
    func anchoredPanelHost() -> some View { modifier(AnchoredPanelHost()) }
}

private struct AnchoredPanelPresenter<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let placement: AnchoredPanelPlacement
    let trailing: Bool
    let width: CGFloat
    let corner: CGFloat
    let panel: (CGFloat) -> Panel
    @State private var id = UUID().uuidString

    func body(content: Content) -> some View {
        let binding = $isPresented, shown = isPresented
        // 同一个按钮可以挂两个浮层（铃铛的通知和首次上传提示），所以用 transform 而不是直接覆盖
        return content.transformAnchorPreference(key: AnchoredPanelKey.self, value: .bounds) { value, anchor in
            guard shown, value == nil else { return }
            value = AnchoredPanelEntry(id: id, anchor: anchor, placement: placement, trailing: trailing, width: width, corner: corner, close: { binding.wrappedValue = false },
                                       view: { AnyView(panel($0)) })
        }
    }
}

private struct AnchoredPanelHost: ViewModifier {
    private static let gap: CGFloat = 6, margin: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(AnchoredPanelKey.self) { entry in
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        if let entry {
                            layer(entry, target: proxy[entry.anchor], in: proxy.size).id(entry.id).transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.14), value: entry?.id)
                }
            }
            .transformPreference(AnchoredPanelKey.self) { $0 = nil }
    }

    private func layer(_ entry: AnchoredPanelEntry, target: CGRect, in size: CGSize) -> some View {
        let x = max(Self.margin, min(entry.trailing ? target.maxX - entry.width : target.minX, size.width - entry.width - Self.margin))
        let below = entry.placement == .below
        let room = below ? size.height - target.maxY - Self.gap - 16 : target.minY - Self.margin - 16
        let card = entry.view(max(120, room)).frame(width: entry.width).modifier(AnchoredPanelCard(corner: entry.corner))
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture(perform: entry.close).accessibilityHidden(true)
            Button("", action: entry.close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            if below {
                card.padding(.leading, x).padding(.top, target.maxY + Self.gap)
            } else {
                card.padding(.leading, x).padding(.bottom, size.height - target.minY + Self.margin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// 内容多高就占多高，最多 `limit`。`frame(maxHeight:)` 会一直撑到上限，短菜单下面会空出一大块。
struct HeightLimit: Layout {
    let limit: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: limit)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: limit))
    }
}

/// 浮层外观：白底、圆角（默认 14）、10% 黑描边、两层阴影。
private struct AnchoredPanelCard: ViewModifier {
    let corner: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background(.white, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.1)))
            // 点在浮层空白处不关闭
            .contentShape(shape).onTapGesture {}
            .background {
                shape.fill(.white)
                    .shadow(color: .black.opacity(0.14), radius: 18, y: 12)
                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
            }
            .accessibilityElement(children: .contain)
    }
}
