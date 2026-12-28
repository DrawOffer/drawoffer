import DrawOfferCore
import SwiftUI

/// 手绘小插画：64 画布等比缩放，只是装饰。
struct HomeDoodleView: View {
    let id: String
    let size: CGFloat
    var body: some View {
        Canvas { context, canvas in
            guard let doodle = HomeDoodle.named(id) else { return }
            context.scaleBy(x: canvas.width / 64, y: canvas.height / 64)
            let ink = GraphicsContext.Shading.color(Color(hex: 0x2A2A27)), red = GraphicsContext.Shading.color(SketchTone.accent.color)
            func pen(_ width: CGFloat = 1.7, dash: [CGFloat] = []) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash) }
            context.fill(SVGPath.parse(doodle.wash).applying(CGAffineTransform(translationX: 3, y: 3)), with: .color(Color(hex: 0xECD9BF)))
            for stroke in doodle.strokes {
                switch stroke {
                case .ink(let d): context.stroke(SVGPath.parse(d), with: ink, style: pen())
                case .bold(let d): context.stroke(SVGPath.parse(d), with: ink, style: pen(3.2))
                case .accent(let d): context.stroke(SVGPath.parse(d), with: red, style: pen())
                case .dashed(let d): context.stroke(SVGPath.parse(d), with: red, style: pen(dash: [2, 4]))
                case .filled(let d):
                    context.fill(SVGPath.parse(d), with: .color(SketchTone.accent.color.opacity(0.85)))
                    context.stroke(SVGPath.parse(d), with: red, style: pen())
                case .dot(let x, let y, let r):
                    context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(SketchTone.accent.color.opacity(0.85)))
                }
            }
        }.frame(width: size, height: size).allowsHitTesting(false).accessibilityHidden(true)
    }
}
