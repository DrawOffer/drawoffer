import DrawOfferCore
import DrawOfferRender
import SwiftUI

/// 简历或模板的缩略纸面：按当前宽度画成图片显示，宽度填满、超出高度的部分裁掉。外框与圆角由调用方加。
struct PaperThumbnail<Failure: View>: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.displayScale) private var displayScale
    /// 同一份内容的固定名字（简历或模板 id）。
    let key: String
    /// 没有可画的内容时为 nil，直接显示失败。
    let source: ResumeRenderRequest?
    var loading = true
    @ViewBuilder let failure: () -> Failure
    @State private var image: NSImage?
    @State private var failed = false

    private struct Job: Equatable { let key: String; let source: ResumeRenderRequest?; let width: CGFloat; let scale: CGFloat }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width.rounded()
            Group {
                if failed { failure() }
                else if let image = image ?? remembered(width) {
                    Image(nsImage: image).resizable().interpolation(.high)
                        .frame(width: geometry.size.width, height: geometry.size.width * 1123 / 794)
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading).clipped()
                } else if loading { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
                // 不显示加载圈时也要留一个占位：`Group` 里什么都没有，下面的 `.task` 就挂不上，纸面永远画不出来
                else { Color.clear }
            }
            .task(id: Job(key: key, source: source, width: width, scale: displayScale)) { await draw(width) }
        }
    }

    /// 再次进入页面时第一帧就有图，不先闪一下加载圈。
    private func remembered(_ width: CGFloat) -> NSImage? {
        source.flatMap { PaperThumbnailer.shared.cached(key, source: $0, width: width, scale: displayScale) }
    }

    private func draw(_ width: CGFloat) async {
        guard let source else { failed = true; return }
        guard width > 0 else { return }
        failed = false
        let thumbnailer = PaperThumbnailer.shared, api = session.api, scale = displayScale
        if let hit = thumbnailer.cached(key, source: source, width: width, scale: scale) { image = hit; return }
        do {
            // 拖动窗口时宽度一直在变：先把旧图拉伸着用，停下来再按新宽度画
            if image != nil { try await Task.sleep(for: .milliseconds(200)) }
            let drawn = try await thumbnailer.image(key, source: source, width: width, scale: scale) { try await api.preparePaper(source) }
            try Task.checkCancellation()
            image = drawn
        } catch {
            if !Task.isCancelled, !(error is CancellationError) { failed = true }
        }
    }
}
