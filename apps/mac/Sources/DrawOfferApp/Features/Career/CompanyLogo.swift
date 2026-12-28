import AppKit
import DrawOfferCore
import SwiftUI

/// 投递卡片、列表行、导入表单里的公司图标（圆角方块）；没有图标或没读到时显示公司名的第一个字。
/// 图片在内存里共用，读到后只重画这一个图标。
struct CompanyLogo: View {
    let name: String
    /// 后端给的图标地址：岗位自带的（要登录读）、公司库的 `/api/company-logos/…`，或 https 外链
    let url: String
    let api: any APIClient
    /// 看板刷新一次换一个值：没读到的图标跟着重试，读到过的直接用缓存。
    var refresh = ""
    var size: CGFloat = 36
    var corner: CGFloat = 8
    @State private var loaded: (url: String, image: NSImage)?
    /// 岗位自带的和公司库的地址里都带内容版本，同一个地址的图片不变。
    private static let cache = { let cache = NSCache<NSString, NSImage>(); cache.countLimit = 512; return cache }()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        Group {
            if let image = shown { Image(nsImage: image).resizable().scaledToFit().background(.white) }
            else { Text(initial).font(V3.sans(size * 0.42, weight: .semibold)).foregroundStyle(V3.sub) }
        }
        .frame(width: size, height: size).background(V3.line).clipShape(shape)
        .overlay(shape.strokeBorder(.black.opacity(0.06))).accessibilityHidden(true)
        .task(id: url + "\n" + refresh) { await load() }
    }

    private var initial: String {
        let first = name.trimmingCharacters(in: .whitespaces).prefix(1)
        return first.isEmpty ? "企" : String(first)
    }
    private var shown: NSImage? { url.isEmpty ? nil : loaded?.url == url ? loaded?.image : Self.cache.object(forKey: url as NSString) }

    private func load() async {
        guard !url.isEmpty, shown == nil else { return }
        let address = url
        guard let data = await Self.data(address, api: api), !Task.isCancelled, let image = NSImage(data: data) else { return }
        Self.cache.setObject(image, forKey: address as NSString); loaded = (address, image)
    }

    private static func data(_ address: String, api: any APIClient) async -> Data? {
        if let logo = CareerApplication.logoRequest(address) {
            let result = try? await api.careerRequest(path: logo.path, method: "GET", query: ["v": logo.revision], body: nil)
            return result.flatMap { Data(base64Encoded: $0.text("image_base64")) }
        }
        let url = address.hasPrefix("/api/company-logos/") ? URL(string: address, relativeTo: api.origin)
            : URL(string: address).flatMap { $0.scheme == "https" && $0.user == nil && $0.host != nil ? $0 : nil }
        guard let url, let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { return nil }
        return data
    }
}
