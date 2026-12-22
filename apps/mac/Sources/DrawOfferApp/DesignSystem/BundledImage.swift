import AppKit

/// 随 App 打包的图片：按名字只读一次盘，之后共用同一份。
/// 界面会反复重画，不要在 `body` 里直接 `NSImage(contentsOf:)`。
@MainActor enum BundledImage {
    private static var cache: [String: NSImage?] = [:]

    static func named(_ name: String, _ type: String = "png", in directory: String? = nil) -> NSImage? {
        let key = "\(directory ?? "")/\(name).\(type)"
        if let hit = cache[key] { return hit }
        let image = Bundle.module.url(forResource: name, withExtension: type, subdirectory: directory).flatMap(NSImage.init(contentsOf:))
        cache[key] = .some(image)
        return image
    }
}
