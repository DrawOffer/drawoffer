import AppKit
import DrawOfferCore
import SwiftUI

/// 账号页「偏好」（Web `AccountPreferences.tsx`）：界面语言，AI 对话的语气和详略。改了就存，对话偏好记在用户画像上。
struct AccountPreferencesSection: View {
    @Environment(SessionStore.self) private var session
    let notify: (AccountToast) -> Void

    @State private var locale: String?
    @State private var localeFailed = false
    @State private var savingLocale = false
    @State private var style: [String: String]?
    @State private var styleFailed = false
    /// 连着改时排队保存，后一次总在前一次的版本上改。
    @State private var queue: Task<Void, Never>?
    @State private var pending = 0
    @State private var reload = 0

    private static let tone = "communication_style", detail = "communication_detail"
    private static let path = "/api/account/user-profile"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("偏好").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).frame(height: 24).padding(.bottom, 10)
            row("界面语言", note: nil) { language }
            if localeFailed { failure("偏好读取失败，请重新加载后重试。") }
            AccountHairline()
            row("对话语气", note: "直接指出问题，或先肯定再指出") { segment(Self.tone, [("auto", "默认"), ("direct", "直接"), ("gentle", "委婉")]) }
            AccountHairline()
            row("对话详略", note: "给出理由和例子，或只给结论") { segment(Self.detail, [("auto", "默认"), ("detailed", "详细"), ("brief", "简短")]) }
            if styleFailed { failure("对话偏好读取失败。") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: reload) { await load() }
    }

    private func row<Control: View>(_ label: String, note: String?, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 16) {
            Text(label).font(V3.sans(14)).foregroundStyle(V3.txt).frame(width: 112, alignment: .leading)
            Text(note ?? "").font(V3.sans(13)).foregroundStyle(V3.sub).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            control()
        }.frame(height: 52)
    }

    private func failure(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(V3.red)
            Button("重试") { reload += 1 }.buttonStyle(.plain).foregroundStyle(V3.link)
        }.font(V3.sans(12)).padding(.bottom, 10)
    }

    private var language: some View {
        let options = [("zh-CN", "简体中文"), ("en-US", "English")], value = locale ?? "zh-CN"
        return Menu {
            ForEach(options, id: \.0) { option in
                Button { if option.0 != value { Task { await saveLocale(option.0) } } } label: {
                    if option.0 == value { Label(option.1, systemImage: "checkmark") } else { Text(option.1) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.0 == value }?.1 ?? "简体中文").font(V3.sans(13)).foregroundStyle(V3.txt)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.sub)
            }.padding(.horizontal, 14).frame(height: 32).background(.white, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(V3.cl)).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().disabled(locale == nil || savingLocale).accessibilityLabel("界面语言")
    }

    private func segment(_ key: String, _ options: [(String, String)]) -> some View {
        V3Segmented(options: options, selection: Binding(get: { style?[key] ?? "auto" }, set: { save(key, $0) }), segmentWidth: 50, height: 30, fontSize: 13)
            .disabled(style == nil).opacity(style == nil ? 0.5 : 1)
    }

    private func load() async {
        localeFailed = false; styleFailed = false
        async let preferences = session.api.careerRequest(path: "/api/account/preferences", method: "GET", query: [:], body: nil)
        async let profile = session.api.careerRequest(path: Self.path, method: "GET", query: [:], body: nil)
        do { locale = try await preferences.text("locale").nonEmptyValue ?? "zh-CN" }
        catch is CancellationError {} catch { localeFailed = locale == nil }
        do { let value = try await profile; if pending == 0 { style = Self.style(value) } }
        catch is CancellationError {} catch { styleFailed = style == nil }
    }

    private static func style(_ profile: JSONValue) -> [String: String] {
        [tone: profile.text(tone).nonEmptyValue ?? "auto", detail: profile.text(detail).nonEmptyValue ?? "auto"]
    }

    private func saveLocale(_ next: String) async {
        guard !savingLocale else { return }
        savingLocale = true
        defer { savingLocale = false }
        do {
            let value = try await session.api.careerRequest(path: "/api/account/preferences", method: "PATCH", query: [:], body: .object(["locale": .string(next)]))
            locale = value.text("locale").nonEmptyValue ?? next
            notify(.init(kind: .success, title: "偏好已保存"))
        } catch { notify(.init(kind: .error, title: AccountRequest.errorMessage(error, fallback: "偏好保存失败，请重试。"))) }
    }

    private func save(_ key: String, _ value: String) {
        guard let before = style?[key], before != value else { return }
        style?[key] = value
        pending += 1
        let earlier = queue, api = session.api
        queue = Task {
            await earlier?.value
            defer { pending -= 1 }
            do {
                let latest = try await api.careerRequest(path: Self.path, method: "GET", query: [:], body: nil)
                let saved = try await api.careerRequest(path: Self.path, method: "PUT", query: [:], body: ResumeGuideModel.profileUpdate(latest, [key: .string(value)]))
                if pending == 1 { style = Self.style(saved) }
            } catch {
                // 没存上：排队的都结束后，以服务端现在的值为准
                if pending == 1, let saved = try? await api.careerRequest(path: Self.path, method: "GET", query: [:], body: nil) { style = Self.style(saved) }
                else if style?[key] == value { style?[key] = before }
                notify(.init(kind: .error, title: AccountRequest.errorMessage(error, fallback: "偏好保存失败，请重试。")))
            }
        }
    }
}

/// 「插件与小程序」（Web `ClientsSection.tsx`）：浏览器插件和微信小程序各一块。
struct AccountClientsSection: View {
    private static let stores = [
        ("Chrome", "browser-chrome", "https://chromewebstore.google.com/detail/cpeanneflippeialehmfeaonnofiheil"),
        ("Edge", "browser-edge", "https://microsoftedge.microsoft.com/addons/detail/icfljimphpfefcemkepogkbjdijpodpj"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("插件与小程序").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).frame(height: 24)
            HStack(spacing: 16) {
                block("浏览器插件", "筛选岗位，自动填写网申") {
                    HStack(spacing: 20) {
                        ForEach(Self.stores, id: \.0) { name, icon, link in
                            Button { if let url = URL(string: link) { NSWorkspace.shared.open(url) } } label: {
                                HStack(spacing: 6) {
                                    if let image = BundledImage.named(icon, "webp", in: "Branding/Clients") { Image(nsImage: image).resizable().interpolation(.high).frame(width: 20, height: 20) }
                                    Text(name).font(V3.sans(13)).foregroundStyle(V3.blue)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).pointingHandCursor().accessibilityLabel("安装 \(name) 插件")
                        }
                    }
                }
                block("微信小程序", "随时改简历、练面试") { Text("微信扫码打开").font(V3.sans(12)).foregroundStyle(V3.sub) }
                    .overlay(alignment: .trailing) {
                        if let code = BundledImage.named("mini-code", "webp", in: "Branding/Clients") {
                            Image(nsImage: code).resizable().interpolation(.high).frame(width: 88, height: 88).padding(.trailing, 14).accessibilityLabel("DrawOffer 微信小程序码")
                        }
                    }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func block<Foot: View>(_ title: String, _ note: String, @ViewBuilder foot: () -> Foot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
            Text(note).font(V3.sans(13)).foregroundStyle(V3.sub).lineLimit(1).frame(height: 20).padding(.top, 2)
            Spacer(minLength: 12)
            foot().frame(height: 20)
        }.padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).frame(height: 120)
            .background(Color(hex: 0xFAF4EB), in: RoundedRectangle(cornerRadius: 10))
    }
}
