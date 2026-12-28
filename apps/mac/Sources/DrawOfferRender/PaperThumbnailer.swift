import AppKit
import DrawOfferCore
import WebKit

/// 把简历纸面画成图片，给卡片这类只看不点的地方用。
///
/// 每个 `ResumePaperView` 都带一个独立的网页进程（几十 MB、要重新载入一遍纸面资源）。一页十来张卡片时改由这里
/// 共用一个不上屏的纸面排队出图，图片按内容记住：再次进入页面直接显示。需要滚动、选中或高亮的预览仍用 `ResumePaperView`。
@MainActor
public final class PaperThumbnailer {
    public static let shared = PaperThumbnailer()

    private final class Entry { let source: ResumeRenderRequest; let drawn: Drawn; init(_ source: ResumeRenderRequest, _ drawn: Drawn) { self.source = source; self.drawn = drawn } }
    /// `complete` 为假：页面说有图片显示不出来。
    private struct Drawn { let image: NSImage; let complete: Bool; var found: [[CGRect?]] = [] }
    private let cache = { let cache = NSCache<NSString, Entry>(); cache.countLimit = 80; return cache }()
    private var last: Task<Drawn, any Error>?
    private var stage: Stage?
    private var release: Task<Void, Never>?

    /// 已经画好的图；`source` 与当时的内容不同就不算。
    public func cached(_ key: String, source: ResumeRenderRequest, width: CGFloat, scale: CGFloat) -> NSImage? {
        guard let entry = cache.object(forKey: Self.key(key, width, scale)), entry.source == source else { return nil }
        return entry.drawn.image
    }

    /// 画出 `width` 点宽的整张纸面。`prepare` 在轮到自己之前补齐私有图片等资源；视图消失（任务取消）时跳过。
    /// 有图片没读到时照常返回（那里是占位），但不记住，下次进入页面会重新取。
    public func image(_ key: String, source: ResumeRenderRequest, width: CGFloat, scale: CGFloat,
                      prepare: () async throws -> PaperPreparation) async throws -> NSImage {
        try await draw(key, source: source, width: width, scale: scale, finding: [], prepare: prepare).image
    }

    /// 画出纸面，同时找出几段文字在纸上的位置：`finding` 每一项是同一段文字的几种写法，结果和它一一对应，找不到的是 nil。
    /// 位置以纸面左上角为原点，按纸宽为 1 换算。同一段文字出现多次时取字重最大的那处（通常是标题）。
    public func image(_ key: String, source: ResumeRenderRequest, width: CGFloat, scale: CGFloat, finding: [[String]],
                      prepare: () async throws -> PaperPreparation) async throws -> (image: NSImage, found: [[CGRect?]]) {
        let drawn = try await draw(key + "|" + finding.map { $0.joined(separator: "\u{1}") }.joined(separator: "\u{2}"), source: source, width: width, scale: scale, finding: finding, prepare: prepare)
        return (drawn.image, drawn.found)
    }

    private func draw(_ key: String, source: ResumeRenderRequest, width: CGFloat, scale: CGFloat, finding: [[String]],
                      prepare: () async throws -> PaperPreparation) async throws -> Drawn {
        if let entry = cache.object(forKey: Self.key(key, width, scale)), entry.source == source { return entry.drawn }
        let prepared = try await prepare()
        try Task.checkCancellation()
        let previous = last
        let task = Task<Drawn, any Error> {
            _ = await previous?.result
            try Task.checkCancellation()
            return try await self.render(prepared.request, width: width, scale: scale, finding: finding)
        }
        last = task
        let drawn = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        if drawn.complete, prepared.missingImageCount == 0 { cache.setObject(Entry(source, drawn), forKey: Self.key(key, width, scale)) }
        return drawn
    }

    /// 退出或换账号时清空。
    public func clear() { cache.removeAllObjects() }

    private static func key(_ key: String, _ width: CGFloat, _ scale: CGFloat) -> NSString { "\(key)|\(Int(width.rounded()))|\(scale)" as NSString }

    private func render(_ request: ResumeRenderRequest, width: CGFloat, scale: CGFloat, finding: [[String]]) async throws -> Drawn {
        release?.cancel()
        // 闲下来 20 秒后放掉纸面，不长期占着网页进程
        defer {
            release = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                self?.stage?.close(); self?.stage = nil
            }
        }
        do { return try await attempt(request, width: width, scale: scale, finding: finding) }
        catch let error where !(error is PaperFailure) {
            try Task.checkCancellation()
            return try await attempt(request, width: width, scale: scale, finding: finding)
        }
    }

    private func attempt(_ request: ResumeRenderRequest, width: CGFloat, scale: CGFloat, finding: [[String]]) async throws -> Drawn {
        let stage = self.stage ?? Stage()
        self.stage = stage
        do { return try await stage.image(of: request, width: width.rounded(), scale: scale, finding: finding) }
        catch {
            // 网页进程崩溃或超时后换一个新的，不影响后面排队的
            if !(error is PaperFailure) { stage.close(); self.stage = nil }
            throw error
        }
    }

    /// 纸面自己报告画不出来（模板布局有问题），重建也没有用。
    struct PaperFailure: Error {}
    struct Timeout: Error {}

    /// 不上屏的窗口和里面唯一的纸面。
    @MainActor private final class Stage {
        private let window: NSWindow
        private let webView: WKWebView
        private let bridge: PaperBridge
        private var waiting: CheckedContinuation<Void, any Error>?
        private var turn = 0
        private var flawed = false

        init() {
            let frame = NSRect(x: 0, y: 0, width: 300, height: 424)
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            bridge = PaperBridge(onRendered: { _ in }, onError: { _ in })
            configuration.userContentController.add(bridge, name: "drawoffer")
            // 不上屏的窗口没有动画帧，页面每次都要等满 100 毫秒的兜底计时；这里改成立即回调（页面量尺寸时会自己同步排版）
            configuration.userContentController.addUserScript(WKUserScript(
                source: "window.requestAnimationFrame = callback => setTimeout(() => callback(performance.now()), 0);",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
            webView = WKWebView(frame: frame, configuration: configuration)
            webView.setValue(false, forKey: "drawsBackground")
            window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.isExcludedFromWindowsMenu = true
            window.contentView = webView
            bridge.attach(webView)
            bridge.onRendered = { [weak self] _ in self?.finish(.success(())) }
            // 「画好了」之后再来的错误是「部分图片不可用」，图照用
            bridge.onError = { [weak self] _ in
                guard let self else { return }
                if self.waiting == nil { self.flawed = true } else { self.finish(.failure(PaperFailure())) }
            }
            if let url = PaperBridge.page {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            }
        }

        func close() {
            finish(.failure(Timeout()))
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "drawoffer")
            bridge.detach(); webView.stopLoading()
            // 不调 `window.close()`：App 设了「关掉最后一个窗口就退出」，隐藏时关这个离屏窗口可能把 App 带走。放掉引用即可
            window.contentView = nil
        }

        private func finish(_ result: Result<Void, any Error>) { let next = waiting; waiting = nil; next?.resume(with: result) }

        func image(of request: ResumeRenderRequest, width: CGFloat, scale: CGFloat, finding: [[String]]) async throws -> Drawn {
            let size = NSSize(width: width, height: (width * 1123 / 794).rounded(.up))
            window.setContentSize(size); webView.frame = NSRect(origin: .zero, size: size)
            turn += 1; flawed = false
            let current = turn
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self, self.turn == current else { return }
                self.finish(.failure(Timeout()))
            }
            defer { timeout.cancel() }
            try await withCheckedThrowingContinuation { waiting = $0; bridge.render(request, force: true) }
            // 尺寸变化是异步送到网页的：等页面按新宽度缩放好；样式里的背景装饰图页面自己不等，这里等它解码完再截
            let ready = try await webView.callAsyncJavaScript("""
            for (let i = 0; i < 50 && Math.abs(document.documentElement.clientWidth - width) > 1; i++) await new Promise(r => setTimeout(r, 10));
            window.dispatchEvent(new Event("resize"));
            const urls = new Set();
            for (const node of document.querySelectorAll("#paper-root, #paper-root *")) for (const part of [null, "::before", "::after"]) {
              const style = getComputedStyle(node, part);
              for (const value of [style.backgroundImage, style.maskImage || style.webkitMaskImage, style.borderImageSource])
                if (value && value.includes("url(")) for (const hit of value.matchAll(/url\\("([^"]+)"\\)/g)) urls.add(hit[1]);
            }
            await Promise.all([...urls].map(url => { const image = new Image(); image.src = url; return image.decode().catch(() => {}); }));
            return Math.abs(document.documentElement.clientWidth - width) <= 1;
            """, arguments: ["width": Double(width)], in: nil, contentWorld: .page)
            guard ready as? Bool == true else { throw Timeout() }
            let configuration = WKSnapshotConfiguration()
            configuration.rect = NSRect(origin: .zero, size: size)
            configuration.snapshotWidth = NSNumber(value: Double(width * scale / max(1, window.backingScaleFactor)))
            let image = try await webView.takeSnapshot(configuration: configuration)
            image.size = size
            return Drawn(image: image, complete: !flawed, found: finding.isEmpty ? [] : await locate(finding))
        }

        /// 在排好的纸面上找文字（Web `home/resumeMarks.ts`）；找不成时都算找不到，图照用。
        private func locate(_ finding: [[String]]) async -> [[CGRect?]] {
            let result = try? await webView.callAsyncJavaScript("""
            const root = document.querySelector("#paper-root"), width = document.documentElement.clientWidth, chars = [];
            let text = "";
            const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
            for (let node = walker.nextNode(); node; node = walker.nextNode()) {
              if (node.parentElement?.closest("style, script, title")) continue;
              for (let offset = 0; offset < node.data.length; offset++) {
                if (/\\s/.test(node.data[offset])) continue;
                text += node.data[offset]; chars.push({ node, offset });
              }
            }
            const find = name => {
              const needle = name.replace(/\\s+|…$/g, "");
              if (!needle) return null;
              let best = null;
              for (let at = text.indexOf(needle); at >= 0; at = text.indexOf(needle, at + 1)) {
                const parent = chars[at].node.parentElement, weight = parent ? parseInt(getComputedStyle(parent).fontWeight, 10) || 400 : 400;
                if (!best || weight > best.weight) best = { at, weight };
              }
              if (!best) return null;
              const range = document.createRange(), first = chars[best.at], last = chars[best.at + needle.length - 1];
              range.setStart(first.node, first.offset); range.setEnd(last.node, last.offset + 1);
              const box = range.getBoundingClientRect();
              return box.width ? [box.left / width, box.top / width, box.width / width, box.height / width] : null;
            };
            return JSON.stringify(finding.map(names => names.map(find)));
            """, arguments: ["finding": finding], in: nil, contentWorld: .page) as? String
            let boxes = result.flatMap { try? JSONDecoder().decode([[[Double]?]].self, from: Data($0.utf8)) } ?? finding.map { $0.map { _ in nil } }
            return boxes.map { $0.map { $0.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil } } }
        }
    }
}
