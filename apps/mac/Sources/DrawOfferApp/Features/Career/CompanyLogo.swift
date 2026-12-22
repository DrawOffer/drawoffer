import AppKit
import DrawOfferCore
import SwiftUI

/// 看板卡片右下角的公司图标；没有图标或没读到时显示公司名的第一个字。
/// 图片按内容哈希在内存里共用，读到后只重画这一个图标。
struct CompanyLogo: View {
    let item: CareerApplication
    let api: any APIClient
    let account: String
    /// 看板刷新一次换一个值：没读到的图标跟着重试，读到过的直接用缓存。
    let refresh: UUID
    @State private var loaded: (key: NSString, image: NSImage)?
    /// 键里带内容哈希，同一个键的图片永远不变。
    private static let cache = { let cache = NSCache<NSString, NSImage>(); cache.countLimit = 512; return cache }()

    var body: some View {
        Group {
            if let image = shown { Image(nsImage: image).resizable().scaledToFit() }
            else { Text(initial).font(V3.sans(9, weight: .semibold)).foregroundStyle(V3.sub) }
        }
        .frame(width: 20, height: 20).background(V3.field).clipShape(Circle())
        .overlay(Circle().stroke(Color(hex: 0xEBEBE7))).accessibilityHidden(true)
        .task(id: account + item.raw.text("company_logo_url") + refresh.uuidString) { await load() }
    }

    private var initial: String {
        let first = item.company.trimmingCharacters(in: .whitespaces).prefix(1)
        return first.isEmpty ? "企" : String(first)
    }

    private var key: NSString? { item.logoRequest.map { "\($0.path)?\($0.revision)" as NSString } }
    private var shown: NSImage? {
        guard let key else { return nil }
        return loaded?.key == key ? loaded?.image : Self.cache.object(forKey: key)
    }

    private func load() async {
        guard let logo = item.logoRequest, let key else { loaded = nil; return }
        if let hit = Self.cache.object(forKey: key) { loaded = (key, hit); return }
        guard let result = try? await api.careerRequest(path: logo.path, method: "GET", query: ["v": logo.revision], body: nil), !Task.isCancelled,
              let data = Data(base64Encoded: result.text("image_base64")), let made = NSImage(data: data) else { return }
        Self.cache.setObject(made, forKey: key); loaded = (key, made)
    }
}
