import DrawOfferCore
import SwiftUI

/// 会员中心（Figma 01 页会员方案 417:1403；Web `CardDialog.tsx`）：会员方案、积分充值、积分明细、邀请好友四个标签，
/// 铺满侧栏右边的内容区，右上角 × 回到原来的页面。付款是居中弹窗（`PayDialog`）。
struct MemberCenterView: View {
    enum Tab: String { case membership, pack, credits, invite }

    @Environment(SessionStore.self) private var session
    @Environment(BillingStore.self) private var billing: BillingStore?
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    /// 上面压着公告详情或到期提醒时，Esc 归它们。
    var covered = false
    let close: () -> Void

    @State private var tab: Tab = .membership
    @State private var cycle: PlanCopy.Cycle = .month
    @State private var card: PlansCard?
    @State private var status = Status.loading
    @State private var attempt = 0
    @State private var paused = false
    @State private var buying: PlansCard.Item?
    @State private var invite = InviteCodeModel()
    @State private var support = false

    private enum Status { case loading, ready, failed }
    private var hasPacks: Bool { card.map { !PlanCopy.packs($0).isEmpty } ?? false }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            GeometryReader { area in
                ScrollView {
                    content(width: max(0, area.size.width - 80))
                        .padding(.horizontal, 40).padding(.bottom, 56).frame(maxWidth: .infinity)
                }.id(tab) // 换标签回到顶部
            }
        }
        .background(Color.white)
        .onAppear { open(router?.plansTab) }
        .onChange(of: router?.plansOpened) { open(router?.plansTab) }
        .task(id: attempt) { await load() }
        .centeredSheet(item: $buying) { item in
            PayDialog(item: item, invite: item.group == card?.invite?.group ? invite : nil,
                      placeholder: card.map { PlanCopy.invitePlaceholder($0, plan: item.id) } ?? "填邀请码",
                      channels: card?.payChannels?.filter { $0 != .unknown }.nonEmpty ?? [.alipay],
                      close: { buying = nil }, done: { buying = nil; close() },
                      settled: { Task { await billing?.load(api: session.api) } },
                      paused: { buying = nil; paused = true })
        }
    }

    private var tabs: some View {
        HStack(spacing: 12) {
            ForEach([(Tab.membership, "会员方案"), (.pack, "积分充值"), (.credits, "积分明细"), (.invite, "邀请好友")], id: \.0) { value, label in
                // 没有积分包在卖时不显示「积分充值」
                if value != .pack || status != .ready || hasPacks {
                    let active = value == tab
                    Button { tab = value } label: {
                        Text(label).font(V3.sans(14, weight: .medium)).foregroundStyle(active ? V3.txt : V3.fnt).fixedSize()
                            .frame(width: 96, height: 56)
                            .overlay(alignment: .bottom) { if active { Rectangle().fill(V3.txt).frame(height: 2) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).titleRowControl().accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 32, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction).titleRowControl()
                // 上面还有弹窗时，Esc 只关弹窗
                .disabled(buying != nil || support || covered).help("关闭").accessibilityLabel("关闭会员中心")
        }
        .titleRowHeader(leading: 40).padding(.trailing, 20).frame(height: 56)
        .background(.white).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
        .titleRowAbove()
    }

    @ViewBuilder private func content(width: CGFloat) -> some View {
        switch tab {
        case .credits: MemberCreditsTab()
        case .invite: MemberInviteTab(width: min(904, width), support: $support)
        case .membership, .pack:
            if status == .loading, card == nil { MemberPlansSkeleton(packs: tab == .pack, width: min(1200, width)) }
            else if status == .failed, card == nil { MemberMessage(text: "暂时无法读取方案，请重试。") { attempt += 1 } }
            else if let card, tab == .membership || hasPacks {
                if tab == .pack { MemberPacksTab(card: card, reason: nil, paused: paused, width: min(896, width), buy: buy) }
                else { MemberPlansTab(card: card, cycle: $cycle, invite: card.invite == nil ? nil : invite, paused: paused, width: min(1200, width), buy: buy) }
            } else { MemberMessage(text: "在线购买暂未开放，已有的会员和积分照常使用。") }
        }
    }

    private func open(_ name: String?) { tab = name.flatMap(Tab.init) ?? .membership }

    private func buy(_ item: PlansCard.Item) {
        if card?.purchaseOpen == false { paused = true } else { buying = item }
    }

    private func load() async {
        status = .loading
        do {
            card = try await session.api.send(BillingAPI.plansCard()).card
            status = .ready
            if let code = card?.invite?.prefill { await invite.prefill(code, api: session.api) }
        } catch is CancellationError {
        } catch { status = .failed }
    }
}

private extension Array { var nonEmpty: Self? { isEmpty ? nil : self } }

// MARK: - 共用零件

/// 好友的邀请码，方案页和付款弹窗共用一份，只填一次（Web `useInviteCode`）。
@MainActor @Observable
final class InviteCodeModel {
    private(set) var applied: InviteCheck?
    private(set) var error: String?
    private(set) var checking = false
    var text = "" {
        didSet {
            let next = String(text.uppercased().prefix(32))
            if next != text { text = next }
            if text != oldValue { error = nil }
        }
    }

    /// 注册时用的邀请码自动填好；已经不能用的就留空，不提示。
    func prefill(_ code: String, api: any APIClient) async {
        guard applied == nil, text.isEmpty, let checked = try? await api.send(BillingAPI.checkInviteCode(code)), applied == nil, text.isEmpty else { return }
        applied = checked
    }

    func apply(api: any APIClient) async {
        let code = text.trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty, !checking else { return }
        checking = true; error = nil
        defer { checking = false }
        do { applied = try await api.send(BillingAPI.checkInviteCode(code)) }
        catch is CancellationError {}
        catch { self.error = (error as? ServerReasonError)?.reason ?? PlanCopy.unavailable }
    }

    func clear() { applied = nil; text = ""; error = nil }
}

/// 邀请码输入框：输入和「使用」在一个框里，用上后换成一行说明。
struct InviteCodeField: View {
    @Environment(SessionStore.self) private var session
    @Bindable var invite: InviteCodeModel
    let placeholder: String
    var height: CGFloat = 44
    @FocusState private var focused: Bool

    var body: some View {
        if let applied = invite.applied {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(V3.green)
                Text(PlanCopy.applied(applied)).font(V3.sans(13)).foregroundStyle(V3.txt).fixedSize(horizontal: false, vertical: true)
                Button("移除") { invite.clear() }.buttonStyle(MemberLinkStyle())
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField("", text: $invite.text, prompt: Text(placeholder).foregroundStyle(V3.quiet)).textFieldStyle(.plain)
                        .font(V3.sans(13)).foregroundStyle(V3.txt).focused($focused).autocorrectionDisabled().accessibilityLabel("邀请码")
                        .onSubmit { Task { await invite.apply(api: session.api) } }
                    let empty = invite.text.trimmingCharacters(in: .whitespaces).isEmpty
                    Button { Task { await invite.apply(api: session.api) } } label: {
                        Text(invite.checking ? "正在核对…" : "使用").font(V3.sans(13, weight: .medium)).foregroundStyle(empty ? V3.quiet : V3.txt)
                            .padding(.horizontal, 14).frame(height: height - 12).background(V3.field, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(empty || invite.checking)
                }
                .padding(.leading, 13).padding(.trailing, 5).frame(height: height).background(.white, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(invite.error != nil ? V3.red : focused ? V3.txt : V3.cl))
                if let error = invite.error { Text(error).font(V3.sans(12)).foregroundStyle(V3.red).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}

/// 会员中心的按钮：圆角 8，44 高 15 号（卡片）/ 36 高 14 号 / 32 高 13 号；`fill` 撑满。
struct MemberButtonStyle: ButtonStyle {
    var dark = false
    var danger = false
    var height: CGFloat = 36
    var fill = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(height >= 44 ? 15 : height >= 36 ? 14 : 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(dark || danger ? Color.white : V3.txt)
            .padding(.horizontal, height >= 36 ? 16 : 12).frame(maxWidth: fill ? .infinity : nil).frame(height: height)
            .glass(danger ? .danger : dark ? .dark : .light, pressed: configuration.isPressed).opacity(enabled ? 1 : 0.38)
    }
}

/// 灰色文字链，悬停变墨色。
struct MemberLinkStyle: ButtonStyle {
    var size: CGFloat = 13
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(size)).foregroundStyle(hover ? V3.txt : V3.fnt).underline(hover).contentShape(Rectangle())
            .onHover { hover = $0 }.pointingHandCursor()
    }
}

/// 胶囊段控（Web `Segmented pill`）：浅米色底，选中一段白底。
struct MemberSegmented<Value: Hashable, Mark: View>: View {
    struct Option { let value: Value; let label: String; var hint: String? = nil }
    let options: [Option]
    let selection: Value
    var height: CGFloat = 44
    var segment: CGFloat = 120
    let change: (Value) -> Void
    @ViewBuilder var mark: (Value) -> Mark

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let active = option.value == selection
                Button { if !active { change(option.value) } } label: {
                    HStack(spacing: 6) {
                        mark(option.value)
                        Text(option.label).font(V3.sans(height >= 44 ? 15 : 13, weight: active ? .medium : .regular)).foregroundStyle(active ? V3.txt : V3.sub)
                        if let hint = option.hint { Text(hint).font(V3.sans(12)).foregroundStyle(V3.fnt) }
                    }.lineLimit(1).fixedSize().frame(width: segment, height: height - 8)
                        .background { if active { Capsule().fill(.white).shadow(color: .black.opacity(0.08), radius: 1.5, y: 1) } }
                        .contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(4).background(Color(hex: 0xF0EEE6), in: Capsule())
    }
}

extension MemberSegmented where Mark == EmptyView {
    init(options: [Option], selection: Value, height: CGFloat = 44, segment: CGFloat = 120, change: @escaping (Value) -> Void) {
        self.init(options: options, selection: selection, height: height, segment: segment, change: change, mark: { _ in EmptyView() })
    }
}

/// 整页一句话，读取失败时带「重试」（Web `.member-state`，不放图）。
struct MemberMessage: View {
    let text: String
    var retry: (() -> Void)? = nil
    var body: some View {
        Group {
            if let retry { LineFailed(text: text, size: 14, spacing: 16, retry: retry) }
            else { Text(text).font(V3.sans(14)).foregroundStyle(V3.sub).frame(maxWidth: .infinity) }
        }.padding(.top, 160)
    }
}

/// 「添加客服微信」：图片是网页站点上的公开文件。
struct SupportQRSheet: View {
    @Environment(SessionStore.self) private var session
    let hint: String
    let note: String
    let close: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Text("添加客服微信").font(V3.serif(20)).foregroundStyle(V3.txt)
            Text(hint).font(V3.sans(14)).foregroundStyle(V3.fnt)
            AsyncImage(url: session.api.origin.flatMap { URL(string: "/support-wechat-qr.png", relativeTo: $0) }) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else if phase.error != nil { Text("二维码暂时无法显示，请稍后再试").font(V3.sans(13)).foregroundStyle(V3.fnt).padding(24) }
                else { ProgressView().controlSize(.small) }
            }.frame(width: 280, height: 280).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.line)).padding(.vertical, 6)
            Text(note).font(V3.sans(13)).foregroundStyle(V3.fnt)
        }
        .padding(24).frame(width: 400)
        .overlay(alignment: .topTrailing) { SheetCloseButton(action: close) }
    }
}

/// 弹窗右上角的 ×，Esc 也走它。
struct SheetCloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭").padding(18)
    }
}
