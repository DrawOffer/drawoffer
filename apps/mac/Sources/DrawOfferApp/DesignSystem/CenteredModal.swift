import SwiftUI

/// macOS 设计稿（Figma NuYmNOz50Af48mtAaj1kZA，2026-11-16 定）：所有弹窗与确认框都在窗口正中显示，四角圆角、无灰色遮罩。
/// 系统 `.sheet` / `.alert` / `.confirmationDialog` 在 macOS 上只能贴在标题栏下方，所以统一换成这里的浮层：
/// 各页用 `.centeredSheet` / `.centeredAlert` / `.centeredConfirmation`（参数与系统版相同），
/// 窗口根部（`WorkspaceView`）用 `.modalHost()` 统一画在整个窗口正中；弹窗里再弹的，画在上一层弹窗正中。

// MARK: Presentation plumbing

struct ModalEntry: Identifiable {
    let id: String
    /// true：由宿主套白底圆角卡片（Sheet）；false：内容自己画外观（Alert）。
    let framed: Bool
    let view: AnyView
}

struct ModalPreferenceKey: PreferenceKey {
    static var defaultValue: [ModalEntry] { [] }
    static func reduce(value: inout [ModalEntry], nextValue: () -> [ModalEntry]) { value += nextValue() }
}

/// 浮层里的“关闭”：替代系统 `@Environment(\.dismiss)`（浮层不是系统 Sheet，dismiss 不起作用）。
struct ModalCloseAction {
    var run: () -> Void = {}
    func callAsFunction() { run() }
}

private struct ModalCloseKey: EnvironmentKey {
    static var defaultValue: ModalCloseAction { ModalCloseAction() }
}

extension EnvironmentValues {
    var closeModal: ModalCloseAction {
        get { self[ModalCloseKey.self] }
        set { self[ModalCloseKey.self] = newValue }
    }
}

private struct ModalPresenter: ViewModifier {
    let entry: ModalEntry?
    let presented: Bool
    let onDismiss: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .transformPreference(ModalPreferenceKey.self) { value in if let entry { value.append(entry) } }
            .onChange(of: presented) { old, new in if old && !new { onDismiss?() } }
    }
}

/// 把子视图登记的浮层画在自己正中；登记不再往上传，避免外层宿主重复画。
private struct ModalHost: ViewModifier {
    /// 上下至少留多少
    let margin: CGFloat
    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(ModalPreferenceKey.self) { entries in
                GeometryReader { window in ZStack {
                    ForEach(entries) { entry in
                        ZStack {
                            // 不加灰色遮罩，但挡住下层的点击（与系统模态一致）
                            Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture {}
                                .accessibilityHidden(true)
                            ModalCenterLayout(margin: margin) {
                                if entry.framed { ModalCard { ModalScroll(room: window.size.height - margin * 2) { entry.view }.modalHost() } }
                                else { entry.view.modalHost() }
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .animation(.easeOut(duration: 0.16), value: entries.map(\.id)) }
            }
            .transformPreference(ModalPreferenceKey.self) { $0.removeAll() }
    }
}

/// 按内容的理想尺寸摆在正中；超过可用空间时收进窗口（左右各留 24，上下各留 margin），内容里的滚动区自己滚。
private struct ModalCenterLayout: Layout {
    let margin: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = CGSize(width: min(ideal.width, max(0, bounds.width - 48)), height: min(ideal.height, max(0, bounds.height - margin * 2)))
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(size))
        }
    }
}

/// 弹窗比窗口高时：内容能收矮的（用了 `modalFrame`，里面有自己的滚动区）收到窗口高度，头尾一直看得见；
/// 收不矮的整张弹窗滚动，不把标题和按钮裁掉。放得下时和没有这一层一样。
private struct ModalScroll<Content: View>: View {
    let room: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView(.vertical) { ModalFit(room: max(0, room)) { content } }.scrollBounceBehavior(.basedOnSize)
            // 系统设为始终显示滚动条时，滚动条会占掉右侧一条宽度，弹窗左右留白就不等了
            .scrollIndicators(.never)
    }
}

private struct ModalFit: Layout {
    let room: CGFloat

    private func offer(_ proposal: ProposedViewSize, _ subviews: Subviews) -> ProposedViewSize {
        let ideal = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return ProposedViewSize(width: proposal.width ?? ideal.width, height: min(ideal.height, room))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(offer(proposal, subviews)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: offer(ProposedViewSize(width: bounds.width, height: nil), subviews))
    }
}

/// 弹窗外观（Figma「macOS / 弹窗阴影」）：白底、四角 16、细描边、一层大而柔的阴影。
private struct ModalCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .modalChrome()
    }
}

extension View {
    /// 弹窗的描边与阴影；自己画外框的弹窗（`centeredPanel`）也用它。
    func modalChrome() -> some View {
        overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.2), radius: 28, y: 20)
            .shadow(color: .black.opacity(0.14), radius: 0.75)
    }

    /// 弹窗的设计尺寸：窗口放得下就是这么大，放不下时跟着收小，里面的滚动区自己滚。用在有滚动区的弹窗上，代替写死的 `frame(width:height:)`。
    func modalFrame(width: CGFloat, height: CGFloat, alignment: Alignment = .center) -> some View {
        frame(minWidth: 0, idealWidth: width, maxWidth: width, minHeight: 0, idealHeight: height, maxHeight: height, alignment: alignment)
    }

    /// 窗口根部调用一次：本视图里登记的浮层都画在它正中。窗口这一层上下留 42，再高的弹窗也不压到红绿灯。
    func modalHost(margin: CGFloat = 24) -> some View { modifier(ModalHost(margin: margin)) }

    /// 与 `.sheet(isPresented:onDismiss:content:)` 相同，但画在窗口正中。
    func centeredSheet<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(CenteredSheetModifier(isPresented: isPresented, onDismiss: onDismiss, sheet: content))
    }

    /// 与 `.sheet(item:onDismiss:content:)` 相同，但画在窗口正中。
    func centeredSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        modifier(CenteredItemSheetModifier(item: item, onDismiss: onDismiss, sheet: content))
    }

    /// 与 `.alert(_:isPresented:actions:message:)` 相同：400 宽，衬线标题 + 一句说明，按钮在右下横排。`actions` 里先写主按钮、最后写「取消」，画出来从右往左排。
    func centeredAlert<Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>,
                                                     @ViewBuilder actions: @escaping () -> Actions,
                                                     @ViewBuilder message: @escaping () -> Message) -> some View {
        modifier(CenteredAlertModifier(title: title, isPresented: isPresented, actions: actions, message: message))
    }

    func centeredAlert<Actions: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> Actions) -> some View {
        centeredAlert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    /// 与 `.alert(_:isPresented:presenting:actions:message:)` 相同。
    func centeredAlert<T, Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>, presenting data: T?,
                                                        @ViewBuilder actions: @escaping (T) -> Actions,
                                                        @ViewBuilder message: @escaping (T) -> Message) -> some View {
        centeredAlert(title, isPresented: Binding(get: { isPresented.wrappedValue && data != nil }, set: { isPresented.wrappedValue = $0 }),
                      actions: { if let data { actions(data) } }, message: { if let data { message(data) } })
    }

    /// `.confirmationDialog` 在 macOS 上也是确认框，统一用同一个 Alert；调用方须自己放「取消」按钮。
    func centeredConfirmation<Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>,
                                                            @ViewBuilder actions: @escaping () -> Actions,
                                                            @ViewBuilder message: @escaping () -> Message) -> some View {
        centeredAlert(title, isPresented: isPresented, actions: actions, message: message)
    }

    func centeredConfirmation<Actions: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> Actions) -> some View {
        centeredAlert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }
}

private struct CenteredSheetModifier<Sheet: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let sheet: () -> Sheet
    @State private var id = UUID().uuidString

    func body(content: Content) -> some View {
        let binding = $isPresented
        let entry = isPresented
            ? ModalEntry(id: id, framed: true, view: AnyView(sheet().environment(\.closeModal, ModalCloseAction { binding.wrappedValue = false })))
            : nil
        return content.modifier(ModalPresenter(entry: entry, presented: isPresented, onDismiss: onDismiss))
    }
}

private struct CenteredItemSheetModifier<Item: Identifiable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let sheet: (Item) -> Sheet

    func body(content: Content) -> some View {
        let binding = $item
        // 换了一项时当作重新打开（与系统 Sheet 一致：内容状态重置）
        let entry = item.map { value in
            ModalEntry(id: "item-\(value.id)", framed: true,
                       view: AnyView(sheet(value).environment(\.closeModal, ModalCloseAction { binding.wrappedValue = nil })))
        }
        return content.modifier(ModalPresenter(entry: entry, presented: item != nil, onDismiss: onDismiss))
    }
}

private struct CenteredAlertModifier<Actions: View, Message: View>: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let actions: () -> Actions
    let message: () -> Message
    @State private var id = UUID().uuidString

    func body(content: Content) -> some View {
        let binding = $isPresented
        let entry = isPresented
            ? ModalEntry(id: id, framed: false, view: AnyView(
                AlertCard(title: title, close: { binding.wrappedValue = false }, actions: actions, message: message)
                    .environment(\.closeModal, ModalCloseAction { binding.wrappedValue = false })))
            : nil
        return content.modifier(ModalPresenter(entry: entry, presented: isPresented, onDismiss: nil))
    }
}

// MARK: Alert

/// 确认框：400 宽、四边 24，标题说明距 4，说明与按钮距 24；点任何按钮都会关闭（与系统 Alert 一致）。
private struct AlertCard<Actions: View, Message: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let message: () -> Message

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(V3.serif(20)).foregroundStyle(V3.txt).lineHeight(20, 28, .serif).fixedSize(horizontal: false, vertical: true)
            message().font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            TrailingRow(spacing: 8) { actions() }
                .buttonStyle(AlertActionStyle(close: close))
                .padding(.top, 24)
        }
        .padding(24).frame(width: 400, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .modalChrome()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// 从右往左排的一行：第一个在最右。
private struct TrailingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: max(width, proposal.width ?? width), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.maxX
        for subview in subviews {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
            x -= subview.sizeThatFits(.unspecified).width + spacing
        }
    }
}

private struct AlertSecondaryKey: EnvironmentKey { static let defaultValue = false }

private extension EnvironmentValues {
    var alertSecondary: Bool {
        get { self[AlertSecondaryKey.self] }
        set { self[AlertSecondaryKey.self] = newValue }
    }
}

extension View {
    /// 确认框里不是主操作、也不是「取消」的那个按钮：画成白玻璃，不接 Esc。
    func alertSecondary() -> some View { environment(\.alertSecondary, true) }
}

/// 按钮按 role 着色：普通是墨黑主按钮、destructive 红色、cancel 白色（并接 Esc）；点完先执行动作再关闭。
private struct AlertActionStyle: PrimitiveButtonStyle {
    let close: () -> Void
    func makeBody(configuration: Configuration) -> some View { Action(configuration: configuration, close: close) }

    private struct Action: View {
        let configuration: PrimitiveButtonStyleConfiguration
        let close: () -> Void
        @Environment(\.alertSecondary) private var secondary
        var body: some View {
            let role = configuration.role
            Button(role: role) {
                configuration.trigger()
                close()
            } label: { configuration.label }
                .buttonStyle(V3ButtonStyle(kind: role == .destructive ? .danger : role == .cancel || secondary ? .ghost : .dark, height: 36))
                .modifier(CancelShortcut(active: role == .cancel))
        }
    }
}

private struct CancelShortcut: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active { content.keyboardShortcut(.cancelAction) } else { content }
    }
}

// MARK: 自绘外框的弹窗

extension View {
    /// 与 `centeredSheet(item:)` 相同，但宿主不套白底卡片、不裁切：弹窗自己画外框，里面的下拉可以伸出弹窗边（模拟面试开始前确认）。
    func centeredPanel<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        modifier(CenteredPanelModifier(item: item, sheet: content))
    }
}

private struct CenteredPanelModifier<Item: Identifiable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    let sheet: (Item) -> Sheet

    func body(content: Content) -> some View {
        let binding = $item
        let entry = item.map { value in
            ModalEntry(id: "panel-\(value.id)", framed: false,
                       view: AnyView(sheet(value).environment(\.closeModal, ModalCloseAction { binding.wrappedValue = nil })))
        }
        return content.modifier(ModalPresenter(entry: entry, presented: item != nil, onDismiss: nil))
    }
}
