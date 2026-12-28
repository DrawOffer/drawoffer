import SwiftUI

/// 房间里每一件东西画好的图层，第一次用到时生成。`warm()` 在后台先画好，进页面不卡。
enum RoomArt {
    static let whiteboard = SketchArt(RoomFigures.whiteboard)
    static let leaves = RoomFigures.leaves.map(SketchArt.init)
    static let behindAsker = SketchArt(RoomFigures.pot + RoomFigures.asker.chair)
    static let askFar = SketchArt(RoomFigures.asker.far)
    static let askBody = SketchArt(RoomFigures.asker.body)
    static let askHeadBack = SketchArt(RoomFigures.asker.head.back)
    static let askEye = SketchArt([RoomFigures.asker.head.eye])
    static let askHeadFront = SketchArt(RoomFigures.asker.head.front)
    static let askNear = SketchArt(RoomFigures.asker.near)
    static let askHand = SketchArt(RoomFigures.asker.hand)
    static let armsFar = RoomFigures.arms.map { SketchArt($0.far) }
    static let armsNear = RoomFigures.arms.map { SketchArt($0.near) }
    private static func turned(_ marks: [SketchMark]) -> [SketchMark] { Sketch.moved(marks, RoomFigures.facing) }
    static let otherBehind = SketchArt(turned(RoomFigures.answerer.behind))
    static let otherHeadBack = SketchArt(turned(RoomFigures.answerer.head.back))
    static let otherEye = SketchArt(turned([RoomFigures.answerer.head.eye]))
    static let otherHeadFront = SketchArt(turned(RoomFigures.answerer.head.front))
    static let otherNear = SketchArt(turned(RoomFigures.answerer.near) + RoomFigures.bag + RoomFigures.tableTop)
    static let lid = SketchArt(RoomFigures.lid)
    static let onTable = SketchArt(RoomFigures.onTable)
    static let steam = RoomFigures.steam.map(SketchArt.init)
    static let floor = SketchArt(RoomFigures.floor)
    static let tangle = SketchArt(RoomFigures.tangle)
    static let askQuestion = SketchArt(RoomFigures.askQuestion), askGreeting = SketchArt(RoomFigures.askGreeting)
    static let sayQuote = SketchArt(RoomFigures.sayQuote), sayLine = SketchArt(RoomFigures.sayLine)

    static func warm() async {
        await Task.detached(priority: .userInitiated) {
            for art in [whiteboard, behindAsker, askFar, askBody, askHeadBack, askEye, askHeadFront, askNear, askHand, otherBehind, otherHeadBack, otherEye, otherHeadFront,
                        otherNear, lid, onTable, floor, tangle, askQuestion, askGreeting, sayQuote, sayLine] + leaves + steam { _ = art.box }
        }.value
    }
    /// 面试官接简历的每一格手臂，只有导入第一份简历时用到
    static func warmArms() async { await Task.detached(priority: .userInitiated) { _ = armsFar.count + armsNear.count + FirstResumeArt.warm() }.value }
}

/// 两个人此刻的姿势；平常是默认值，读简历的动画逐帧给。角度是度，位移是画布坐标。
struct RoomPose: Equatable {
    var askTurn = 0.0
    var askGaze = CGSize.zero
    var otherTurn = 0.0
    var otherGaze = CGSize.zero
    /// 接简历时用第几格手臂；nil 是平常那一只
    var arm: Int?
    var hand = CGSize.zero
    var handShown = true
    var lid = RoomFigures.lidOpen
}

/// 面试官和求职者隔着桌子坐着，右边立着白板（Web `room/Room.tsx`）。热气、叶子、眨眼一直在动，一秒十二格。
struct MockRoomScene: View {
    var pose = RoomPose()
    @Environment(\.accessibilityReduceMotion) private var still

    private static let neck = RoomFigures.base - 92 * RoomFigures.k
    var body: some View {
        let askHead = CGAffineTransform.rotate(pose.askTurn, RoomFigures.askerX + 6 * RoomFigures.k, Self.neck)
        // 求职者画的时候是朝右的，翻过来以后左右、转向都相反
        let otherHead = RoomFigures.facing.concatenating(.rotate(pose.otherTurn, RoomFigures.answererX + 6 * RoomFigures.k, Self.neck)).concatenating(RoomFigures.facing)
        SketchCanvas {
            SketchLayer(RoomArt.whiteboard)
            clock { time in
                ForEach(0..<RoomArt.leaves.count, id: \.self) { i in
                    // 4.7 秒从一边晃到另一边，四片叶子错开
                    let u = (time + Double(i) * 1.35).truncatingRemainder(dividingBy: 9.4) / 4.7
                    SketchLayer(RoomArt.leaves[i], move: still ? .identity : .rotate(-1.5 + 3 * Ease.inOut(u > 1 ? 2 - u : u), RoomFigures.leafAt.x, RoomFigures.leafAt.y))
                }
            }
            SketchLayer(RoomArt.behindAsker)
            SketchLayer(pose.arm.map { RoomArt.armsFar[$0] } ?? RoomArt.askFar)
            SketchLayer(RoomArt.askBody)
            SketchLayer(RoomArt.askHeadBack, move: askHead)
            clock { time in SketchLayer(RoomArt.askEye, move: blink(RoomArt.askEye, time, 4.1).concatenating(.init(translationX: pose.askGaze.width, y: pose.askGaze.height)).concatenating(askHead)) }
            SketchLayer(RoomArt.askHeadFront, move: askHead)
            SketchCanvas {
                SketchLayer(pose.arm.map { RoomArt.armsNear[$0] } ?? RoomArt.askNear)
                SketchLayer(RoomArt.askHand, move: .init(translationX: pose.hand.width, y: pose.hand.height), opacity: pose.handShown ? 1 : 0)
                SketchLayer(RoomArt.otherBehind)
                SketchLayer(RoomArt.otherHeadBack, move: otherHead)
                clock { time in SketchLayer(RoomArt.otherEye, move: blink(RoomArt.otherEye, time + 2.3, 4.7).concatenating(.init(translationX: -pose.otherGaze.width, y: pose.otherGaze.height)).concatenating(otherHead)) }
                SketchLayer(RoomArt.otherHeadFront, move: otherHead)
                SketchLayer(RoomArt.otherNear)
                SketchLayer(RoomArt.lid, move: .rotate(pose.lid, RoomFigures.lidAt.x, RoomFigures.lidAt.y))
                SketchLayer(RoomArt.onTable)
                clock { time in SketchLayer(RoomArt.steam[still ? 0 : Int(time / 0.17) % RoomArt.steam.count]) }
            }
            SketchLayer(RoomArt.floor)
        }
        .accessibilityHidden(true)
    }

    private func clock<V: View>(@ViewBuilder _ content: @escaping (Double) -> V) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: still)) { context in
            SketchCanvas { content(context.date.timeIntervalSinceReferenceDate) }
        }
    }

    /// 每隔几秒眨一次眼。
    private func blink(_ eye: SketchArt, _ time: Double, _ every: Double) -> CGAffineTransform {
        guard !still else { return .identity }
        let u = time.truncatingRemainder(dividingBy: every) / every
        let shut = u < 0.964 ? 0 : 1 - abs(u - 0.982) / 0.018
        return .scale(at: eye.box.midX, eye.box.midY, 1, max(0.1, 1 - 0.9 * shut))
    }
}
