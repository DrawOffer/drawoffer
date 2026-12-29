import SwiftUI

/// 文件类型图标：一张折角的纸，按格式换颜色和标记。资料库、上传和导入的文件行共用。
struct FileTypeIcon: View {
    let format: String
    var size: CGFloat = 40
    var body: some View {
        let format = format.lowercased()
        let image = ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(format)
        let video = ["mp4", "mov"].contains(format), audio = ["webm", "m4a", "mp3", "wav", "ogg", "aac"].contains(format)
        let tone: (paper: UInt32, corner: UInt32, ink: UInt32) = image ? (0xEEF6F0, 0xCFE6D6, 0x3B9A5B) : video ? (0xFBF1E6, 0xF2D6B8, 0xD9822B) : audio ? (0xF3EEFA, 0xDDD0F0, 0x8A5CC7)
            : format == "pdf" ? (0xFBF2F2, 0xF3D3D3, 0xD64545) : format.hasPrefix("doc") ? (0xEAF0FB, 0xC9D7F4, 0x3F6FD8) : (0xF1F1EF, 0xDCDCD8, 0x55554F)
        let mark = format == "pdf" ? "PDF" : format.hasPrefix("doc") ? "W" : format == "md" ? "MD" : nil
        Canvas { context, _ in
            context.scaleBy(x: size / 40, y: size / 40)
            var paper = Path()
            paper.move(to: CGPoint(x: 10, y: 2)); paper.addLine(to: CGPoint(x: 24.5, y: 2)); paper.addLine(to: CGPoint(x: 33, y: 10.5)); paper.addLine(to: CGPoint(x: 33, y: 36))
            paper.addQuadCurve(to: CGPoint(x: 31, y: 38), control: CGPoint(x: 33, y: 38)); paper.addLine(to: CGPoint(x: 10, y: 38))
            paper.addQuadCurve(to: CGPoint(x: 8, y: 36), control: CGPoint(x: 8, y: 38)); paper.addLine(to: CGPoint(x: 8, y: 4))
            paper.addQuadCurve(to: CGPoint(x: 10, y: 2), control: CGPoint(x: 8, y: 2)); paper.closeSubpath()
            context.fill(paper, with: .color(Color(hex: tone.paper)))
            var corner = Path()
            corner.move(to: CGPoint(x: 24.5, y: 2)); corner.addLine(to: CGPoint(x: 24.5, y: 8.5))
            corner.addQuadCurve(to: CGPoint(x: 26.5, y: 10.5), control: CGPoint(x: 24.5, y: 10.5)); corner.addLine(to: CGPoint(x: 33, y: 10.5)); corner.closeSubpath()
            context.fill(corner, with: .color(Color(hex: tone.corner)))
            if let mark {
                context.draw(Text(verbatim: mark).font(.system(size: mark == "W" ? 14 : mark == "MD" ? 11 : 10, weight: .bold)).foregroundColor(Color(hex: tone.ink)), at: CGPoint(x: 20.5, y: 27))
                return
            }
            var ink = Path()
            if image {
                context.fill(Path(ellipseIn: CGRect(x: 22.3, y: 17.3, width: 4.4, height: 4.4)), with: .color(Color(hex: tone.ink)))
                ink.addLines([CGPoint(x: 11.5, y: 31), CGPoint(x: 17, y: 24), CGPoint(x: 21, y: 28.5), CGPoint(x: 23.5, y: 26), CGPoint(x: 28.5, y: 31)]); ink.closeSubpath()
                context.fill(ink, with: .color(Color(hex: tone.ink))); return
            }
            if video {
                ink.move(to: CGPoint(x: 16.5, y: 18.5)); ink.addLine(to: CGPoint(x: 16.5, y: 31)); ink.addLine(to: CGPoint(x: 26.5, y: 24.75)); ink.closeSubpath()
                context.fill(ink, with: .color(Color(hex: tone.ink))); return
            }
            if audio {
                for (x, y, h) in [(12.0, 23.5, 3.0), (15.5, 20.5, 9.0), (19.0, 18.0, 14.0), (22.5, 21.5, 7.0), (26.0, 19.5, 11.0), (29.0, 23.0, 3.0)] {
                    ink.move(to: CGPoint(x: x, y: y)); ink.addLine(to: CGPoint(x: x, y: y + h))
                }
            } else {
                for (y, w) in [(20.0, 14.0), (24.5, 14.0), (29.0, 9.0)] { ink.move(to: CGPoint(x: 13, y: y)); ink.addLine(to: CGPoint(x: 13 + w, y: y)) }
            }
            context.stroke(ink, with: .color(Color(hex: tone.ink)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}
