import SwiftUI

/// 悬停时要变样的一行或一张卡：悬停状态只存在这一小块里，鼠标划过时只重画它自己。
///
/// 列表里不要把「哪一行正被悬停」存成整页的 `@State`——鼠标每经过一行，整页都会重算一遍。
struct HoverRegion<Content: View>: View {
    @State private var hovering = false
    @ViewBuilder let content: (Bool) -> Content

    var body: some View { content(hovering).onHover { hovering = $0 } }
}

/// 把页面里变得很频繁的一块圈出来单独重画：`content` 里读到的 `@Observable` 属性只算在这一块头上，
/// 属性变了页面其余部分不动。对 `@State` 无效，高频状态要放进 `@Observable` 对象。
struct RedrawRegion<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}
