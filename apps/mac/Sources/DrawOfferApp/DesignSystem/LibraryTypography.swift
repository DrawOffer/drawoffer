import CoreText
import Foundation
import SwiftUI

/// 全端的两种字体：正文用系统字体，标题用随包的衬线体。
enum LibraryTypography {
    static let registered: Void = {
        for (name,ext) in [("LibrarySerif-SemiBold","ttf")] {
            if let url = Bundle.module.url(forResource:name,withExtension:ext,subdirectory:"Library") {
                CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
            }
        }
    }()
    /// 正文用系统字体（拉丁 SF、中文苹方），和 Web `--ui-font-sans` 在 macOS 上实际落到的 PingFang SC 一致，
    /// 有真实的中粗 / 粗体字重；随包的思源黑体只有常规一档，粗体靠模拟，屏幕上发虚，已不再使用。
    static func sans(_ size:CGFloat,weight:Font.Weight = .regular) -> Font {
        .system(size:size,weight:weight)
    }
    static func serif(_ size:CGFloat) -> Font {
        _ = registered
        return .custom("LinkResumeLibrarySerif-SemiBold",size:size)
    }
}
