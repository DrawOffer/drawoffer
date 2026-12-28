import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 看板拖动的状态：正在拖哪张卡 / 哪一列、停在哪一列上。只有列和卡片读它，拖动时整页不重算。
@MainActor @Observable final class CareerBoardDrag {
    enum Payload: Equatable { case card(String), column(String) }
    /// 停留位置：分组时同一列在每个分组里各有一块，要分清是哪一块
    struct Spot: Equatable { let column: String; var lane = "" }

    private(set) var payload: Payload?
    private(set) var spot: Spot?
    /// 拖列时，停在目标列的右半边：放到它后面
    private(set) var after = false
    /// 放下后正在填的表单属于哪张卡、放进了哪一列：填完或取消前占位一直留着
    var pending: (card: String, spot: Spot)?

    /// 横向滚动区里的一个视图，拖到左右边缘时用它找到滚动区
    @ObservationIgnored weak var anchor: NSView?
    @ObservationIgnored private var watch: Task<Void, Never>?

    func begin(_ payload: Payload) {
        watch?.cancel()
        pending = nil; spot = nil
        // 系统没有「拖动结束」的回调：看左键有没有松开，松开后没有落在任何一列上就算取消
        watch = Task { [weak self] in
            // 先让系统把卡片的拖动图截好，再把原卡片藏起来
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            self?.payload = payload
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 == 1 {
                self?.scrollAtEdge()
                try? await Task.sleep(for: .milliseconds(16))
            }
            // 放在列上时系统可能晚一点才来通知，等它先处理
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.end() }
        }
    }

    func hover(_ value: Spot, after: Bool) {
        if spot != value { spot = value }
        if self.after != after { self.after = after }
    }
    func leave(_ value: Spot) { if spot == value { spot = nil } }
    func end() { watch?.cancel(); watch = nil; payload = nil; spot = nil }

    /// 拖到看板左右边缘 56 以内时自动横向滚动，越靠边越快。
    private func scrollAtEdge() {
        guard let scroll = anchor?.enclosingScrollView, let window = scroll.window, let document = scroll.documentView else { return }
        let point = scroll.convert(window.mouseLocationOutsideOfEventStream, from: nil), size = scroll.bounds.size
        guard point.y >= 0, point.y <= size.height, point.x >= -20, point.x <= size.width + 20 else { return }
        let left = 56 - point.x, right = point.x - (size.width - 56)
        let step = right > 0 ? min(right, 56) / 4 : left > 0 ? -min(left, 56) / 4 : 0
        guard step != 0 else { return }
        let clip = scroll.contentView, x = min(max(0, clip.bounds.minX + step), max(0, document.frame.width - clip.bounds.width))
        guard x != clip.bounds.minX else { return }
        clip.scroll(to: CGPoint(x: x, y: clip.bounds.minY)); scroll.reflectScrolledClipView(clip)
    }
}

/// 放在横向滚动的内容里，把自己登记给 `CareerBoardDrag` 找滚动区用。
struct CareerBoardScrollAnchor: NSViewRepresentable {
    let drag: CareerBoardDrag
    func makeNSView(context: Context) -> NSView { let view = NSView(); drag.anchor = view; return view }
    func updateNSView(_ view: NSView, context: Context) { drag.anchor = view }
}

/// 一列接收卡片和别的列；从别的程序拖进来的一律不接。
struct CareerColumnDrop: DropDelegate {
    let spot: CareerBoardDrag.Spot
    let width: CGFloat
    let drag: CareerBoardDrag
    /// 分组里的列不参与列排序，由最上面的列头接
    var acceptsColumns = true
    let drop: (CareerBoardDrag.Payload, _ after: Bool) -> Void

    private var accepts: Bool {
        switch drag.payload {
        case .card: true
        case .column: acceptsColumns
        case nil: false
        }
    }
    func validateDrop(info: DropInfo) -> Bool { accepts }
    func dropEntered(info: DropInfo) { if accepts { drag.hover(spot, after: info.location.x > width / 2) } }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard accepts else { return DropProposal(operation: .forbidden) }
        drag.hover(spot, after: info.location.x > width / 2)
        // 不能放的列也收下，由看板说明原因
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { drag.leave(spot) }
    func performDrop(info: DropInfo) -> Bool {
        guard let payload = drag.payload, accepts else { return false }
        let after = info.location.x > width / 2
        drag.end(); drop(payload, after)
        return true
    }
}
