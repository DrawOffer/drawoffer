import SwiftUI

/// 侧栏收起后，内容区顶行左边是红绿灯、侧栏开关和铃铛（窗口里到 x≈150，全屏到 x≈74）。页面用这里的几个修饰让开它们；侧栏在的时候都按设计稿的位置。
@MainActor enum TitleRow {
    /// 顶行第一个按钮从哪开始：窗口里让开红绿灯；全屏没有红绿灯，往左和导航图标对齐
    static var start: CGFloat { MainWindowState.shared.fullScreen ? 12 : 88 }
    /// 贴着顶边的返回链接、面包屑让到顶行下面；本来就从 50 起排的页面不动
    static func top(_ design: CGFloat, taken: Bool) -> CGFloat { taken && design < 50 ? 60 : design }
    /// 自己占着顶行的页头，左边从按钮后面开始
    static func leading(_ design: CGFloat, taken: Bool) -> CGFloat { taken ? max(design, start + 84) : design }
}

private struct TitleRowTakenKey: EnvironmentKey { static var defaultValue: Bool { false } }

extension EnvironmentValues {
    /// 顶行左边是不是有开关和铃铛（侧栏收起）
    var titleRowTaken: Bool {
        get { self[TitleRowTakenKey.self] }
        set { self[TitleRowTakenKey.self] = newValue }
    }
}

/// 页面自己在顶行放了页头（资料预览）：外壳不再在顶行铺渐隐
struct TitleRowOwnedKey: PreferenceKey {
    static var defaultValue: Bool { false }
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// 页面内容的顶部留白
    func pageTop(_ design: CGFloat) -> some View { modifier(PageTop(design: design)) }
    /// 自己画在顶行里的一条（编辑器顶栏、对话预览的标签栏）要加上：标题栏的安全区正好是这 52 高，
    /// 紧挨在下面的底色和滚动区会往上铺满它，不压在上面就会被盖住、点不到
    func titleRowAbove() -> some View { zIndex(1) }
    /// 占着顶行的页头：左边让开按钮
    func titleRowHeader(leading: CGFloat) -> some View { modifier(TitleRowHeader(leading: leading)) }
}

private struct PageTop: ViewModifier {
    @Environment(\.titleRowTaken) private var taken
    let design: CGFloat
    func body(content: Content) -> some View { content.padding(.top, TitleRow.top(design, taken: taken)) }
}

private struct TitleRowHeader: ViewModifier {
    @Environment(\.titleRowTaken) private var taken
    let leading: CGFloat
    func body(content: Content) -> some View {
        content.padding(.leading, TitleRow.leading(leading, taken: taken)).preference(key: TitleRowOwnedKey.self, value: true)
    }
}

/// 往下滚时内容在顶行底下淡出，不从按钮后面穿过去（系统工具栏的滚动边缘效果）。
struct TitleRowFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.76), .init(color: .white.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: MainWindowSize.titleRow).allowsHitTesting(false).accessibilityHidden(true)
    }
}
