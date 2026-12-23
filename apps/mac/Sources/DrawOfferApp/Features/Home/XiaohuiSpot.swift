import DrawOfferCore
import SwiftUI

/// 首页右上角的小绘（Web `XiaohuiSpot`）：有话时进来约 1 秒开口、约 8 秒后收回，花的右上角留一个小圆点，鼠标移上来重新展开；
/// 没话时约 1 秒后一直写着「点我和小绘对话」。只有花能点，气泡不能点。
struct XiaohuiSpot: View {
    let given: HomeNudge?
    let pending: Bool
    /// 花左边到标题之间空出来的宽度
    let room: CGFloat
    let talk: (HomeNudge?) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(XiaohuiFlight.self) private var flight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 话还在写时另读一次得到的；`given` 换了就作废
    @State private var found: HomeNudge?
    /// 已经知道有没有话：还在写时先不出提示，免得提示刚出来又换成她的话
    @State private var asked = false
    @State private var speaking = false
    @State private var hinting = false
    @State private var hovering = false
    @State private var flower: CGRect = .zero
    @State private var bubbleWidth: CGFloat = 0

    private var nudge: HomeNudge? { given ?? found }
    private var settled: Bool { given != nil || !pending || asked }

    private struct Voice: Equatable { let id: String?; let settled: Bool }

    var body: some View {
        // 花和气泡之间留 15；左边放不下就画在花的下面，这时那句固定提示只在悬停时出现，不一直压着下面的内容
        let beside = bubbleWidth + 15 <= room
        let shown = speaking || hovering || (settled && nudge == nil && hinting && beside)
        Button {
            guard !flight.active else { return }
            let nudge = nudge
            flight.start(from: flower, still: reduceMotion) { talk(nudge) }
        } label: {
            XiaohuiFlower().frame(width: 40, height: 40)
                .overlay(alignment: .topTrailing) {
                    if nudge != nil && !shown { Circle().fill(Color(hex: 0xF26B33)).strokeBorder(.white, lineWidth: 1.5).frame(width: 9, height: 9) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(flight.active ? 0 : 1)
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { flower = $0 }
        .accessibilityLabel("和小绘对话").accessibilityValue(nudge?.sentence ?? "")
        .overlay(alignment: .topTrailing) {
            bubble(beside: beside).opacity(shown ? 1 : 0)
                .scaleEffect(shown || reduceMotion ? 1 : 0.96, anchor: .topTrailing).offset(x: shown || reduceMotion ? 0 : 12)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: shown)
                .padding(.trailing, beside ? 55 : 0).padding(.top, beside ? 1 : 52)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .onChange(of: given) { _, _ in found = nil }
        .task(id: pending && given == nil) {
            guard pending, given == nil, !asked else { return }
            let next = try? await session.api.send(HomeAPI.nudge())
            guard !Task.isCancelled else { return }
            found = next ?? nil
            asked = true
        }
        .task(id: Voice(id: nudge?.id, settled: settled)) {
            speaking = false; hinting = false
            guard settled else { return }
            do {
                try await Task.sleep(for: .seconds(1))
                if nudge == nil { hinting = true; return }
                speaking = true
                try await Task.sleep(for: .seconds(8))
                speaking = false
            } catch {}
        }
    }

    private func bubble(beside: Bool) -> some View {
        Text(nudge?.sentence ?? "点我和小绘对话").font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(3).digestLines(13, 20)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { bubbleWidth = $0 }
            .background {
                BubbleShape(up: !beside).fill(DigestPaper.fill)
                    .shadow(color: .black.opacity(0.04), radius: 2, y: 1).shadow(color: .black.opacity(0.07), radius: 20, y: 6)
            }
            // 最宽 263，短的话按文字宽
            .frame(width: 263, alignment: .topTrailing).fixedSize(horizontal: false, vertical: true)
    }
}

/// 圆角 14 的气泡，右边一个 10 × 16 的尖角对着花（顶 11，压进气泡 1）；画在花下面时尖角朝上，对着花的正中。
private struct BubbleShape: Shape {
    var up = false
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 14, style: .circular)
        var tail = Path()
        if up {
            tail.move(to: CGPoint(x: rect.maxX - 28, y: rect.minY + 1))
            tail.addLine(to: CGPoint(x: rect.maxX - 20, y: rect.minY - 9))
            tail.addLine(to: CGPoint(x: rect.maxX - 12, y: rect.minY + 1))
            tail.closeSubpath()
            path.addPath(tail)
            return path
        }
        tail.move(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 11))
        tail.addLine(to: CGPoint(x: rect.maxX + 9, y: rect.minY + 19))
        tail.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 27))
        tail.closeSubpath()
        path.addPath(tail)
        return path
    }
}

struct XiaohuiFlower: View {
    var body: some View {
        if let image = BundledImage.named("mark", in: "Branding") { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
    }
}
