import AppKit
import DrawOfferCore
import SwiftUI

/// 账号页「API Key」（Figma 01 页 417:549 / 417:818；Web `ApiKeySection.tsx`）：没有 Key 时是一行介绍和「创建 Key」，
/// 有 Key 后逐行列出名称、前缀、权限和最近使用时间。
/// Key 原文只在创建成功的弹窗里显示一次；删除走居中确认。接口：`GET/POST /api/account/api-keys`、`DELETE /api/account/api-keys/{id}`。
struct AccountApiKeySection: View {
    @Environment(SessionStore.self) private var session
    let notify: (AccountToast) -> Void

    @State private var keys: [AccountApiKeyItem]?
    @State private var failed = false
    @State private var reload = UUID()
    @State private var creating = false
    @State private var secret: AccountApiKeySecret?
    @State private var deleting: AccountApiKeyItem?
    @State private var removing = false

    fileprivate static let guideURL = URL(string: "https://github.com/DrawOffer/drawoffer-mcp")
    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var full: Bool { (keys?.count ?? 0) >= AccountApiKeyItem.limit }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Text("API Key").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                Spacer()
                Button("配置方法") { if let url = Self.guideURL { NSWorkspace.shared.open(url) } }.foregroundStyle(V3.blue)
                if keys?.isEmpty == false {
                    Button("创建 Key") { creating = true }.foregroundStyle(full ? V3.fnt2 : V3.blue)
                        .disabled(full).help(full ? "最多 \(AccountApiKeyItem.limit) 个，请先删除不用的 Key" : "创建 Key")
                }
            }.buttonStyle(.plain).font(V3.sans(13)).frame(height: 24).padding(.bottom, 10)
            rows
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(account)|\(reload)") { await load() }
        .centeredSheet(isPresented: $creating) {
            AccountApiKeyCreateSheet(close: { creating = false }) { item, raw in
                keys = [item] + (keys ?? [])
                creating = false
                secret = AccountApiKeySecret(value: raw)
            }
        }
        .centeredSheet(item: $secret) { secret in AccountApiKeySecretSheet(value: secret.value) { self.secret = nil } }
        .centeredConfirmation(deleting.map { "删除「\($0.name)」？" } ?? "删除 API Key？",
                              isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(removing ? "删除中…" : "删除", role: .destructive) { if let key = deleting { Task { await remove(key) } } }.disabled(removing)
            Button("取消", role: .cancel) {}
        } message: { Text("删除后，正在使用这把 Key 的工具会立即无法访问。") }
    }

    @ViewBuilder private var rows: some View {
        if failed {
            HStack(spacing: 6) {
                Text("API Key 读取失败。").foregroundStyle(V3.sub)
                Button("重试") { reload = UUID() }.buttonStyle(.plain).foregroundStyle(V3.link)
                Spacer()
            }.font(V3.sans(13)).frame(height: 52)
        } else if let keys, keys.isEmpty {
            HStack(spacing: 16) {
                HStack(spacing: -8) {
                    ForEach(["claude", "openai", "gemini", "deepseek"], id: \.self) { name in
                        ModelIcon(name: name, size: 18).frame(width: 34, height: 34).background(.white, in: Circle()).overlay(Circle().strokeBorder(V3.line))
                    }
                }.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("让 AI 工具读取你的求职资料").font(V3.sans(14)).foregroundStyle(V3.txt)
                    Text("通过 MCP 读取简历、岗位和投递记录，最多创建 \(AccountApiKeyItem.limit) 个").font(V3.sans(12)).foregroundStyle(V3.sub).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button("创建 Key") { creating = true }.buttonStyle(AccountPillButtonStyle(kind: .ghost))
            }.frame(minHeight: 64)
        } else if let keys {
            ForEach(keys) { key in
                AccountApiKeyRow(key: key) { deleting = key }
                AccountHairline()
            }
            Text("已创建 \(keys.count) 个，最多 \(AccountApiKeyItem.limit) 个。").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18).padding(.top, 10)
        } else {
            HStack { V3Skeleton(width: 140, height: 10); Spacer(); V3Skeleton(width: 76, height: 10) }
                .frame(height: 64).accessibilityElement().accessibilityLabel("正在读取 API Key…")
        }
    }

    private func load() async {
        let owner = account
        guard !owner.isEmpty else { return }
        failed = false
        do {
            let value = try await session.api.careerRequest(path: "/api/account/api-keys", method: "GET", query: [:], body: nil)
            guard owner == account else { return }
            keys = (value["items"]?.items ?? []).compactMap(AccountApiKeyItem.init(json:))
        } catch is CancellationError {
        } catch {
            guard owner == account else { return }
            if keys == nil { failed = true }
        }
    }

    /// 已被删掉（API_KEY_NOT_FOUND）也按删除成功处理，与 Web 一致。
    private func remove(_ key: AccountApiKeyItem) async {
        guard !removing else { return }
        removing = true
        defer { removing = false; deleting = nil }
        do {
            _ = try await session.api.careerRequest(path: "/api/account/api-keys/\(key.id)", method: "DELETE", query: [:], body: nil)
        } catch APIError.server(_, "API_KEY_NOT_FOUND") {
        } catch {
            notify(.init(kind: .error, title: AccountApiKeyItem.errorMessage(error, fallback: "删除失败，请重试。")))
            return
        }
        keys?.removeAll { $0.id == key.id }
        notify(.init(kind: .success, title: "API Key 已删除"))
    }
}

/// 列表项（`id/name/scope/key_prefix/create_time/last_used_time`）。
struct AccountApiKeyItem: Identifiable, Equatable {
    let id: String
    let name: String
    let scope: String
    let prefix: String
    let lastUsed: String?
    nonisolated static let limit = 5

    init?(json: JSONValue) {
        let id = json.text("id")
        guard !id.isEmpty else { return nil }
        self.id = id; name = json.text("name"); scope = json.text("scope"); prefix = json.text("key_prefix"); lastUsed = json.text("last_used_time").nonEmptyValue
    }

    var detail: String {
        "\(prefix)… · \(scopeLabel) · " + (lastUsed.map { "最近使用 \(PlanCopy.monthDay($0))" } ?? "从未使用")
    }

    var scopeLabel: String { scope == "read_write" ? "读写" : "只读" }

    static func errorMessage(_ error: Error, fallback: String) -> String {
        if case APIError.server(_, let code) = error {
            if code == "API_KEY_LIMIT_REACHED" { return "最多只能保留 \(limit) 个 Key，请先删除不用的 Key。" }
            if code == "API_KEY_NOT_FOUND" { return "这把 Key 已经删除。" }
        }
        return AccountRequest.errorMessage(error, fallback: fallback)
    }
}

/// 创建成功后只显示一次的明文 Key。
struct AccountApiKeySecret: Identifiable {
    let id = UUID()
    let value: String
}

/// 一把 Key 一行：名称，下面是前缀、权限和最近使用；右边垃圾桶。
private struct AccountApiKeyRow: View {
    let key: AccountApiKeyItem
    let delete: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key.name).font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.tail)
                Text(key.detail).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(action: delete) {
                Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(hover ? V3.red : V3.fnt)
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help("删除").accessibilityLabel("删除 \(key.name)")
        }
        .frame(height: 60)
    }
}

// MARK: - 创建 API Key（446 宽，Figma 417:1355）

private struct AccountApiKeyCreateSheet: View {
    @Environment(SessionStore.self) private var session
    let close: () -> Void
    let created: (AccountApiKeyItem, String) -> Void

    @State private var name = ""
    @State private var scope = "read"
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { !trimmed.isEmpty && trimmed.count <= 64 }
    private let scopes = [("read", "只读", "只能读取，推荐"), ("read_write", "读写", "还能新增岗位和投递记录")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("创建 API Key").font(V3.serif(20)).foregroundStyle(V3.txt).frame(height: 28)
            Text("持有 Key 的工具可以读取你的简历、岗位和投递记录，请只填进你信任的工具。")
                .font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Text("名称").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.sub).frame(height: 17).padding(.top, 19)
            TextField("", text: $name).textFieldStyle(.plain).font(V3.sans(14)).foregroundStyle(V3.txt)
                .focused($focused).disabled(saving)
                .padding(.horizontal, 14).frame(height: 39)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? V3.txt : V3.cl))
                .onChange(of: name) { if name.count > 64 { name = String(name.prefix(64)) } }
                .onSubmit { Task { await save() } }
                .accessibilityLabel("名称")
                .padding(.top, 10)
            Text("用来区分用途，以后在列表里认出它").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 14).padding(.top, 10)
            Text("权限").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 17).padding(.top, 25)
            // 单选两行（44 高）：圆点 15 + 名称 + 灰字说明
            VStack(spacing: 0) {
                ForEach(scopes, id: \.0) { option in
                    let selected = scope == option.0
                    Button { scope = option.0 } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().stroke(selected ? V3.txt : V3.fnt2, lineWidth: 1.5)
                                if selected { Circle().fill(V3.txt).padding(3.5) }
                            }.frame(width: 15, height: 15).padding(.leading, 0.5).padding(.trailing, 0)
                            Text(option.1).font(V3.sans(14, weight: selected ? .medium : .regular)).foregroundStyle(V3.txt)
                                .frame(width: 40, alignment: .leading)
                            Text(option.2).font(V3.sans(12)).foregroundStyle(Color(hex: 0x96968F))
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 44)
                        .overlay(alignment: .bottom) { if option.0 == scopes[0].0 { AccountHairline() } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(saving)
                    .accessibilityLabel("\(option.1)：\(option.2)").accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.top, 10)
            HStack(spacing: 8) {
                Text(error ?? "").font(V3.sans(12)).foregroundStyle(V3.red).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Button("取消", action: close).buttonStyle(AccountPillButtonStyle(kind: .ghost, width: 80, height: 36)).disabled(saving)
                Button(saving ? "创建中…" : "创建") { Task { await save() } }.buttonStyle(AccountPillButtonStyle(kind: .dark, width: 100, height: 36))
                    .disabled(!valid || saving).keyboardShortcut(.defaultAction)
            }.padding(.top, 24)
        }
        .padding(24).frame(width: 520, alignment: .leading)
        .background { Button("", action: close).keyboardShortcut(.cancelAction).disabled(saving).opacity(0).accessibilityHidden(true) }
        .onAppear { focused = true }
    }

    private func save() async {
        guard !saving, valid else { return }
        saving = true; error = nil
        defer { saving = false }
        do {
            let value = try await session.api.careerRequest(path: "/api/account/api-keys", method: "POST", query: [:],
                                                            body: .object(["name": .string(trimmed), "scope": .string(scope)]))
            let raw = value.text("key")
            guard let item = AccountApiKeyItem(json: value), !raw.isEmpty else { throw APIError.invalidResponse }
            created(item, raw)
        } catch { self.error = AccountApiKeyItem.errorMessage(error, fallback: "创建失败，请重试。") }
    }
}

// MARK: - API Key 已创建（520 宽，Figma 412:6519，明文只显示这一次）

private struct AccountApiKeySecretSheet: View {
    let value: String
    let close: () -> Void
    @State private var copied: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("API Key 已创建").font(V3.serif(20)).foregroundStyle(V3.txt).frame(height: 28)
            Text("请现在复制并保存。关闭后无法再次查看完整的 Key，丢失只能删除后重新创建。")
                .font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            // 49 高浅灰圆角 10 条：锁 + 完整 Key（13 常规字，可选中）+ 右侧「复制」
            HStack(spacing: 9) {
                Image(systemName: "lock").font(.system(size: 13)).foregroundStyle(V3.fnt).frame(width: 16)
                Text(value).font(.system(size: 13)).foregroundStyle(V3.txt)
                    .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("API Key")
                Button(action: copy) {
                    HStack(spacing: 4) {
                        Image(systemName: copied == true ? "checkmark" : "doc.on.doc").font(.system(size: 12))
                        Text(copied == true ? "已复制" : "复制").font(V3.sans(13))
                    }.foregroundStyle(V3.txt).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, 13).padding(.trailing, 7).frame(height: 49)
            .background(V3.field, in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 20)
            if copied == false {
                Text("无法自动复制，请手动选中后复制。").font(V3.sans(12)).foregroundStyle(V3.red).padding(.top, 8)
            }
            Text("下一步：填进 AI 工具").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).frame(height: 16).padding(.top, 22)
            Text("在 Claude Code、Cursor 的 MCP 设置里添加 DrawOffer，把这把 Key 填进去。具体步骤见使用说明。")
                .font(V3.sans(12.5)).foregroundStyle(V3.fnt).lineHeight(12.5, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 11)
            HStack {
                Spacer()
                Button("完成", action: close).buttonStyle(AccountPillButtonStyle(kind: .dark, width: 100, height: 36)).keyboardShortcut(.defaultAction)
            }.padding(.top, 24)
        }
        .padding(24).frame(width: 520, alignment: .leading)
        .overlay(alignment: .topTrailing) { SheetCloseButton(action: close) }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(value, forType: .string)
    }
}
