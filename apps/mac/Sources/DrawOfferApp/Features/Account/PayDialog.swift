import DrawOfferCore
import SwiftUI
import WebKit

/// 支付宝、微信支付的标志（Web `PayDialog.tsx`，20 画板）。
struct PayMark: View {
    let channel: PayChannel
    var size: CGFloat = 16
    private static let alipay = "M16.4125 12.5575C19.2675 13.5225 19.915 13.5742 19.915 13.5742V3.20417C19.915 1.43417 18.4942 0 16.74 0H3.26169C1.50669 0 0.085022 1.43417 0.085022 3.20417V16.7958C0.085022 18.565 1.50669 20 3.26252 20H16.74C18.4942 20 19.915 18.565 19.915 16.7958V16.665C19.915 16.665 14.7567 14.4967 12.1525 13.2325C10.4059 15.4008 8.15252 16.7167 5.81336 16.7167C1.85502 16.7167 0.512522 13.225 2.38669 10.9258C2.79502 10.4242 3.49002 9.94667 4.56752 9.67833C6.25502 9.26 8.94002 9.93917 11.4559 10.7758C11.9249 9.90083 12.2995 8.97842 12.5734 8.02417H4.81752V7.23083H8.81669V5.81167H3.97502V5.0175H8.81669V2.99167C8.81669 2.99167 8.81669 2.65083 9.15919 2.65083H11.115V5.0175H15.9017V5.81H11.115V7.23H15.0234C14.6713 8.70593 14.1142 10.1253 13.3684 11.4467C14.555 11.88 15.6192 12.2892 16.4125 12.5575ZM4.90502 10.8642C4.40836 10.9142 3.48002 11.135 2.97086 11.5883C1.44586 12.9283 2.35836 15.38 5.44419 15.38C7.23669 15.38 9.02836 14.2233 10.4359 12.3717C8.43336 11.3867 6.73752 10.6817 4.90502 10.8642Z"
    private static let wechat = "M7.72585 12.2237C7.59849 12.2891 7.45062 12.3023 7.31368 12.2605C7.17674 12.2186 7.06152 12.125 6.99252 11.9995L6.95669 11.9203L5.44169 8.58868C5.43573 8.54834 5.43573 8.50735 5.44169 8.46701C5.44168 8.43066 5.44894 8.39467 5.46305 8.36117C5.47716 8.32766 5.49783 8.29732 5.52384 8.27193C5.54986 8.24653 5.58069 8.2266 5.61452 8.21331C5.64836 8.20001 5.68451 8.19362 5.72085 8.19451C5.7801 8.1929 5.83798 8.2124 5.88419 8.24951L7.70085 9.52201C7.83577 9.61163 7.99389 9.65999 8.15585 9.66118C8.25353 9.66158 8.35034 9.64289 8.44085 9.60618L16.8134 5.85618C15.9547 4.90778 14.9024 4.15471 13.7278 3.6478C12.5531 3.1409 11.2833 2.89198 10.0042 2.91784C5.39919 2.91784 1.66669 6.02618 1.66669 9.89118C1.69367 10.9324 1.9695 11.9519 2.47111 12.8647C2.97273 13.7775 3.68556 14.5569 4.55002 15.1378C4.6422 15.2055 4.71099 15.3002 4.74684 15.4088C4.78268 15.5174 4.7838 15.6344 4.75002 15.7437L4.37502 17.1612C4.3527 17.2258 4.33842 17.293 4.33252 17.3612C4.33172 17.3979 4.33838 17.4345 4.35209 17.4686C4.36579 17.5028 4.38626 17.5338 4.41227 17.5598C4.43828 17.5858 4.46928 17.6062 4.50341 17.6199C4.53753 17.6337 4.57408 17.6403 4.61085 17.6395C4.66686 17.637 4.72131 17.6203 4.76919 17.5912L6.58585 16.537C6.71919 16.4553 6.87169 16.4112 7.02752 16.4103C7.11085 16.4103 7.19197 16.4223 7.27085 16.4462C8.15585 16.6962 9.07085 16.8228 9.99085 16.8212C14.595 16.8212 18.3334 13.7137 18.3334 9.87951C18.3416 8.73592 18.0243 7.61359 17.4184 6.64368L7.79252 12.187L7.72585 12.2237Z"
    var body: some View {
        SVGFillShape(paths: [channel == .wechat ? Self.wechat : Self.alipay], box: 20).frame(width: size, height: size)
            .foregroundStyle(Color(hex: channel == .wechat ? 0x07C160 : 0x1677FF)).accessibilityHidden(true)
    }
}

/// 一次扫码付款：打开就下单，换付款方式或邀请码重新下单，然后每 3 秒查一次，直到付款有结果。
@MainActor @Observable
final class PaySession {
    private(set) var order: PlacedOrder?
    private(set) var orderChannel: PayChannel = .alipay
    private(set) var final: PayTicket?
    private(set) var error: String?
    /// 二维码失效的本机时刻，按后端给的剩余秒数算，本机时间不准也不影响。
    private(set) var deadline: Date?
    @ObservationIgnored private var generation = 0

    var summary: OrderSummary? { final?.order ?? order?.order }

    /// 返回 false 表示在线付款已经关了（方案卡是关之前读的）。
    func place(action: String, inviteCode: String?, channel: PayChannel, api: any APIClient) async -> Bool {
        generation += 1
        let mine = generation
        order = nil; final = nil; error = nil; deadline = nil
        do {
            let key = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let placed = try await api.send(BillingAPI.placeOrder(action: action, key: key, inviteCode: inviteCode, channel: channel))
            guard mine == generation else { return true }
            order = placed; orderChannel = channel; deadline = Self.deadline(placed.order)
        } catch {
            guard mine == generation, !Task.isCancelled else { return true }
            if case APIError.server(_, "AGENT_ACTION_NOT_FOUND") = error { return false }
            self.error = (error as? ServerReasonError)?.reason ?? PlanCopy.unavailable
        }
        return true
    }

    /// 查一次；有结果了返回 true。网络一时不通照常再查。
    func check(api: any APIClient) async -> Bool {
        guard final == nil, let ticket = order?.ticket else { return true }
        let mine = generation
        guard let next = try? await api.send(BillingAPI.ticket(ticket)) else { return false }
        guard mine == generation, final == nil else { return true }
        if next.state == .pending || next.state == .unknown {
            if let order = next.order { deadline = Self.deadline(order) }
            return false
        }
        final = next
        return true
    }

    private static func deadline(_ order: OrderSummary?) -> Date? {
        if let left = order?.secondsLeft { return Date().addingTimeInterval(left) }
        return order?.expireTime.flatMap(ISOTime.parse)
    }
}

/// 付款弹窗（Figma 01 页 417:6195 等；Web `PayDialog.tsx`）：左边订单，右边扫码，付款成功后右边换成收据。
struct PayDialog: View {
    @Environment(SessionStore.self) private var session
    let item: PlansCard.Item
    /// 和方案页共用的邀请码；这件商品不能用邀请码时为空。
    let invite: InviteCodeModel?
    let placeholder: String
    let channels: [PayChannel]
    let close: () -> Void
    let done: () -> Void
    let settled: () -> Void
    let paused: () -> Void

    @State private var pay = PaySession()
    @State private var channel: PayChannel?
    @State private var attempt = 0
    @State private var support = false

    private struct Request: Hashable { let channel: PayChannel; let code: String?; let attempt: Int }
    private var picked: PayChannel { channel ?? channels.first ?? .alipay }
    private var succeeded: Bool { pay.final?.state == .done }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            orderSide.frame(width: 376).frame(maxHeight: .infinity, alignment: .top).background(Color(hex: 0xFAF9F5))
            paySide.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(minWidth: 720, idealWidth: 840, maxWidth: 840).frame(minHeight: 544).fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .topTrailing) { SheetCloseButton(action: succeeded ? done : close).disabled(support) }
        .task(id: Request(channel: picked, code: invite?.applied?.code, attempt: attempt)) { await run() }
        .centeredSheet(isPresented: $support) {
            SupportQRSheet(hint: "付款遇到问题，用微信扫码添加客服", note: "发送订单截图，客服会尽快处理") { support = false }
        }
    }

    private func run() async {
        guard let action = item.action?.id else { return }
        guard await pay.place(action: action, inviteCode: invite?.applied?.code, channel: picked, api: session.api) else { paused(); return }
        guard pay.order != nil else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            if await pay.check(api: session.api) { finish(); return }
        }
    }

    private func finish() { if pay.final != nil { settled() } }

    // MARK: 左：订单

    private var orderSide: some View {
        let order = PlanCopy.order(item, summary: pay.summary, bonus: invite?.applied?.bonuses[item.id])
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if succeeded { Text("订单").font(V3.sans(13)).foregroundStyle(V3.fnt) }
                else {
                    Button(action: close) {
                        HStack(spacing: 4) { Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)); Text(order.pack ? "更换积分包" : "更换方案") }
                    }.buttonStyle(MemberLinkStyle())
                }
            }.frame(height: 20)
            Text(order.title).font(V3.serif(28)).foregroundStyle(V3.txt).frame(height: 36).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 24)
            Text(order.validity).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).padding(.top, 6)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(order.lines.enumerated()), id: \.offset) { index, line in CheckLine(text: line.text, notes: line.note.map { [$0] } ?? [], strong: index == 0) }
            }.padding(.top, 24)
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 16) {
                if !order.rows.isEmpty || order.bonus != nil || invite?.applied != nil {
                    VStack(spacing: 8) {
                        ForEach(Array(order.rows.enumerated()), id: \.offset) { _, row in payRow(row.label) { Text(row.value) } }
                        if let bonus = order.bonus { payRow("邀请码赠送") { Text("+\(PlanCopy.plain(bonus)) 积分"); removeInvite } }
                        else if let code = invite?.applied?.code { payRow("邀请码") { Text(code); removeInvite } }
                    }
                }
                if !succeeded, let invite, invite.applied == nil { InviteCodeField(invite: invite, placeholder: placeholder, height: 40) }
                VStack(spacing: 16) {
                    Rectangle().fill(V3.cl).frame(height: 1)
                    HStack(alignment: .firstTextBaseline) {
                        Text(succeeded ? "实付" : "应付").font(V3.sans(14)).foregroundStyle(V3.txt)
                        Spacer()
                        Text(order.amount.map { PlanCopy.yuan($0) } ?? " ").font(V3.number(32, weight: .medium)).foregroundStyle(V3.txt)
                    }.frame(height: 40)
                }
            }
        }.padding(.horizontal, 32).padding(.vertical, 28)
    }

    @ViewBuilder private var removeInvite: some View {
        if !succeeded, let invite, invite.applied != nil { Button("移除") { invite.clear() }.buttonStyle(MemberLinkStyle(size: 12)) }
    }

    private func payRow<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 8) { Text(label).foregroundStyle(V3.fnt); Spacer(minLength: 12); value().foregroundStyle(V3.txt) }.font(V3.sans(13)).monospacedDigit().frame(minHeight: 20)
    }

    // MARK: 右：扫码

    private var paySide: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(succeeded ? "付款成功" : "扫码付款").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).frame(height: 24).accessibilityAddTraits(.isHeader)
            if succeeded, let summary = pay.summary { receipt(summary) }
            else {
                TimelineView(.periodic(from: .now, by: 1)) { context in scan(now: context.date) }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 2) {
                    Text(item.action?.type == "renew" ? "付款后有效期立即延长，遇到问题可" : "付款后积分立即到账，遇到问题可").foregroundStyle(V3.fnt)
                    Button("联系客服") { support = true }.buttonStyle(.plain).foregroundStyle(V3.txt).underline().pointingHandCursor()
                }.font(V3.sans(13)).frame(maxWidth: .infinity)
            }
        }.padding(.horizontal, 32).padding(.vertical, 28)
    }

    private func scan(now: Date) -> some View {
        let left = pay.deadline.map { $0.timeIntervalSince(now) }
        // 过了时间二维码就算失效，不等后端关单；迟到的付款照样会到账
        let expired = pay.final?.state == .closed || (pay.final == nil && (left ?? 1) <= 0)
        let blocked: String? = pay.final.flatMap { $0.state == .closed || $0.state == .done ? nil : $0.text ?? PlanCopy.unavailable }
        return VStack(spacing: 0) {
            if channels.count > 1 {
                MemberSegmented(options: channels.map { .init(value: $0, label: $0 == .wechat ? "微信支付" : "支付宝") }, selection: picked, segment: 128,
                                change: { channel = $0 }, mark: { PayMark(channel: $0) })
            }
            code(expired: expired, blocked: blocked).padding(.top, 24).padding(.bottom, 20)
            VStack(spacing: 2) {
                if pay.error == nil, blocked == nil {
                    Text(expired ? "超时未付款，订单已关闭" : picked == .wechat ? "打开微信，扫一扫付款" : "打开支付宝，扫一扫付款").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                    Text(expired ? "刷新后会生成新的二维码" : left.map { "二维码 \(Self.clock($0)) 后失效" } ?? "正在生成二维码…").font(V3.sans(13)).monospacedDigit().foregroundStyle(V3.quiet).frame(height: 20)
                }
            }.frame(height: 44)
        }.padding(.vertical, 20)
    }

    private func code(expired: Bool, blocked: String?) -> some View {
        ZStack {
            Group {
                if let order = pay.order {
                    if pay.orderChannel == .alipay, let url = order.qrUrl.flatMap(URL.init(string:)), url.scheme == "https" {
                        AlipayCodeView(url: url) { Task { if await pay.check(api: session.api) { finish() } } }.frame(width: 200, height: 200).id(url)
                    } else if pay.orderChannel == .wechat, let link = order.codeUrl { WechatCodeView(link: link).id(link) }
                }
            }.opacity(expired || blocked != nil ? 0.07 : 1).allowsHitTesting(false)
            if let error = pay.error { over(error, button: "重试") }
            else if let blocked { over(blocked) }
            else if expired { over("二维码已失效", button: "刷新二维码") }
            else if pay.order == nil { ProgressView().controlSize(.small).accessibilityLabel("正在生成二维码") }
        }
        .frame(width: 232, height: 232).background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xE8E8E5)))
    }

    private func over(_ text: String, button: String? = nil) -> some View {
        VStack(spacing: 14) {
            Text(text).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).multilineTextAlignment(.center)
            if let button { Button(button) { attempt += 1 }.buttonStyle(MemberButtonStyle(dark: true, height: 32)) }
        }.padding(.horizontal, 20)
    }

    private static func clock(_ left: TimeInterval) -> String {
        let total = max(0, Int(left.rounded(.up)))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    private func receipt(_ summary: OrderSummary) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "checkmark").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white).frame(width: 56, height: 56).background(V3.green, in: Circle())
            Text(PlanCopy.successTitle(summary)).font(V3.serif(24)).foregroundStyle(V3.txt).frame(height: 32).padding(.top, 20)
            Text(PlanCopy.successNote(summary)).font(V3.sans(14)).foregroundStyle(V3.sub).padding(.top, 8)
            VStack(spacing: 12) {
                receiptRow("付款方式", pay.orderChannel == .wechat ? "微信支付" : "支付宝")
                if summary.kind == "pack" { receiptRow("有效期", "长期有效") }
                else if summary.endTime != nil { receiptRow("有效期至", PlanCopy.fullDate(summary.endTime)) }
                receiptRow("订单号", summary.orderNo)
            }.padding(.vertical, 32)
            Spacer(minLength: 0)
            Button("完成", action: done).buttonStyle(MemberButtonStyle(dark: true, height: 44, fill: true)).keyboardShortcut(.defaultAction)
        }.padding(.top, 40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func receiptRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 16) { Text(label).foregroundStyle(V3.fnt); Spacer(minLength: 0); Text(value).foregroundStyle(V3.txt).textSelection(.enabled) }.font(V3.sans(14))
    }
}

/// 支付宝的二维码是它自己的网页，付完会跳到本站的 `/pay-return.html`，跳到就马上查一次。
private struct AlipayCodeView: NSViewRepresentable {
    let url: URL
    let returned: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(returned: returned) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.returned = returned }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var returned: () -> Void
        init(returned: @escaping () -> Void) { self.returned = returned }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if url.path == "/pay-return.html" { returned(); return .cancel }
            return url.scheme == "https" || url.scheme == "about" ? .allow : .cancel
        }
    }
}

/// 微信的 `weixin://` 链接画成二维码（纠错 H，中间盖标志不影响识别）。
private struct WechatCodeView: View {
    let link: String
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).interpolation(.none).resizable().frame(width: 200, height: 200)
                RoundedRectangle(cornerRadius: 8).fill(.white).frame(width: 44, height: 44)
                PayMark(channel: .wechat, size: 32)
            }
        }.onAppear { image = CommunityQRCode.render(link) }.accessibilityElement().accessibilityLabel("微信付款二维码")
    }
}
