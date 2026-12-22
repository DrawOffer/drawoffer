import SwiftUI

/// 长滚动内容里的一行：离开可见范围一屏以上时，换成等高的空白，回来再画。
///
/// 系统每滚一帧都要走一遍页面里的全部底层视图，上百条消息都留着就会掉帧。与 `LazyVStack` 不同，
/// 这里每行先真实排版过一次、记住高度，总高度始终准确，「滚到底部」和滚动条不会跳。
/// 行里自己的 `@State` 离开后会丢，有折叠、输入等状态的行把 `enabled` 关掉。
struct OffscreenRow<Key: Equatable & Sendable, Content: View>: View {
    /// 会影响高度的一切（内容、宽度、字号）；变了就重新排版、重新量。
    let key: Key
    var enabled = true
    /// 占位时读屏仍能读到的文字。
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var near = true
    @State private var width: CGFloat = 0
    /// 最近一次真实排版的结果。
    @State private var laid: Measure?

    private struct Measure: Equatable, Sendable { let key: Key; let size: CGSize; let near: Bool; let real: Bool }

    /// 占位用的高度；内容或宽度变过就作废，先真实排一次。
    private var spare: CGFloat? {
        guard enabled, !near, let laid, laid.key == key, laid.size.width == width else { return nil }
        return laid.size.height
    }

    var body: some View {
        let spare = spare, real = spare == nil
        Group {
            if let spare { Color.clear.frame(height: spare).accessibilityElement().accessibilityLabel(label) } else { content() }
        }
        // 固定占满给定宽度：内容偶尔比可用宽度宽时，真实行和占位的宽度也一致，不会来回切换
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Measure.self) { [key] proxy in
            var near = true
            if let visible = proxy.bounds(of: .scrollView) {
                let margin = max(600, visible.height)
                near = visible.maxY > -margin && visible.minY < proxy.size.height + margin
            }
            return Measure(key: key, size: proxy.size, near: near, real: real)
        } action: { next in
            if next.real { laid = next }
            if width != next.size.width { width = next.size.width }
            if near != next.near { near = next.near }
        }
    }
}
