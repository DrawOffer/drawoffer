import AppKit
import DrawOfferCore
import SwiftUI

/// 邀请好友（Web `InvitePanel.tsx`）：邀请券、返现金额和邀请记录。
/// 提现接口还没有对桌面端开放，这里只显示待结算和已到账，提现到网页版会员中心办。
struct MemberInviteTab: View {
    @Environment(SessionStore.self) private var session
    let width: CGFloat
    @Binding var support: Bool
    @State private var mine: InviteCode?
    @State private var records: [InviteRewardPage.Item] = []
    @State private var cursor: String?
    @State private var loadingMore = false
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let mine {
                VStack(alignment: .leading, spacing: 32) {
                    InviteTicket(mine: mine, width: width)
                    if records.isEmpty, (PlanCopy.number(mine.pendingAmount) ?? 0) == 0, (PlanCopy.number(mine.paidAmount) ?? 0) == 0 {
                        VStack(spacing: 8) {
                            Text("还没有邀请记录").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                            Text("好友开通会员后，返现金额和到账进度会显示在这里。").font(V3.sans(14)).foregroundStyle(V3.fnt)
                        }.frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else {
                        money(mine)
                        list(mine)
                    }
                }
            } else if failed { MemberMessage(text: "暂时无法读取邀请信息，请重试。") { attempt += 1 } }
            else {
                VStack(alignment: .leading, spacing: 32) {
                    V3Skeleton(height: 224 * min(1, width / 904), radius: 8)
                    // 稿 466:4661：三项金额的名称和「邀请记录」照常，数值与记录画占位
                    HStack(alignment: .top, spacing: 56) {
                        ForEach(["可提现", "等待期", "已到账"], id: \.self) { name in
                            VStack(alignment: .leading, spacing: 8) { Text(name).font(V3.sans(12)).foregroundStyle(V3.fnt); V3Skeleton(width: 46, height: 12) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("邀请记录").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).padding(.bottom, 14)
                        ForEach(0..<4, id: \.self) { _ in
                            HStack(spacing: 14) {
                                V3Skeleton(width: 20, height: 10); V3Skeleton(width: 92, height: 10)
                                Spacer(minLength: 0)
                                V3Skeleton(width: 70, height: 10); V3Skeleton(width: 28, height: 10)
                            }.frame(height: 45).overlay(alignment: .top) { AccountHairline() }
                        }
                    }
                }.accessibilityElement().accessibilityLabel("正在读取邀请信息…")
            }
        }
        .frame(width: width).padding(.top, 32)
        .task(id: attempt) { await load() }
        .centeredSheet(isPresented: $support) {
            SupportQRSheet(hint: "用微信扫码添加，发送邀请记录截图", note: "核实后用微信或支付宝把返现转给你") { support = false }
        }
    }

    private func money(_ mine: InviteCode) -> some View {
        HStack(alignment: .center, spacing: 56) {
            amount("待结算", mine.pendingAmount, main: true)
            amount("已到账", mine.paidAmount)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button("联系客服") { support = true }.buttonStyle(MemberLinkStyle(size: 14))
                Button("去网页提现") { WebBridge.open("/account?plans=invite", api: session.api) }.buttonStyle(MemberButtonStyle()).help("在浏览器打开会员中心，提现到微信零钱")
            }
        }
    }

    private func amount(_ label: String, _ value: String, main: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(V3.sans(12)).foregroundStyle(V3.fnt)
            Text(PlanCopy.money(value)).font(V3.number(20, weight: .medium)).foregroundStyle(main ? V3.txt : V3.sub)
        }.accessibilityElement(children: .combine)
    }

    private func list(_ mine: InviteCode) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("邀请记录").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).fixedSize().accessibilityAddTraits(.isHeader)
                Text(PlanCopy.recordsNote(mine)).font(V3.sans(12)).foregroundStyle(V3.quiet)
            }.padding(.bottom, 8)
            ForEach(records) { row in
                let void = row.status == .void
                HStack(spacing: 12) {
                    Text(row.buyerLabel).fontWeight(.medium).foregroundStyle(void ? V3.quiet : V3.txt).fixedSize()
                    Text(PlanCopy.recordText(row)).foregroundStyle(void ? V3.quiet : V3.sub).lineLimit(1)
                    Text(PlanCopy.shortDate(row.createTime)).font(V3.sans(12)).foregroundStyle(V3.quiet).monospacedDigit().fixedSize()
                    Spacer(minLength: 0)
                    Text(PlanCopy.recordState(row)).foregroundStyle(void ? V3.quiet : V3.sub).fixedSize()
                    Text(PlanCopy.money(row.amount)).fontWeight(.medium).monospacedDigit().strikethrough(void).foregroundStyle(void ? V3.quiet : V3.txt).frame(width: 80, alignment: .trailing)
                }.font(V3.sans(14)).frame(minHeight: 44).overlay(alignment: .top) { AccountHairline() }.accessibilityElement(children: .combine)
            }
            if cursor != nil {
                Button(loadingMore ? "正在加载…" : "加载更多") { Task { await more() } }.buttonStyle(MemberLinkStyle()).disabled(loadingMore).padding(.top, 12)
            }
        }
    }

    private func load() async {
        failed = false
        do {
            async let code = session.api.send(BillingAPI.inviteCode())
            async let page = session.api.send(BillingAPI.inviteRewards())
            let (next, list) = try await (code, page)
            mine = next; records = list.items; cursor = list.nextCursor
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func more() async {
        guard let from = cursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let page = try? await session.api.send(BillingAPI.inviteRewards(cursor: from)) else { return }
        let known = Set(records.map(\.id))
        records += page.items.filter { !known.contains($0.id) }
        cursor = page.nextCursor
    }
}

/// 904×224 的邀请券：两边齿边，640 处上下各一个缺口；窗口窄时整张等比缩小。
private struct InviteTicket: View {
    @Environment(SessionStore.self) private var session
    let mine: InviteCode
    let width: CGFloat
    @State private var copied: String?

    private struct Tier: Identifiable { let id: String; let title: String; let month: String?; let quarter: String? }
    private var tiers: [Tier] {
        var seen: [String] = []
        for row in mine.rewards where !seen.contains(row.tier ?? "") { seen.append(row.tier ?? "") }
        return seen.map { tier in
            let rows = mine.rewards.filter { ($0.tier ?? "") == tier }
            return Tier(id: tier, title: rows.first?.title ?? "", month: rows.first { ($0.days ?? 0) <= 31 }?.reward, quarter: rows.first { ($0.days ?? 0) > 31 }?.reward)
        }
    }

    var body: some View {
        let k = min(1, width / 904)
        ZStack(alignment: .topLeading) {
            Self.face.fill(Color(hex: 0xFDF7EC))
            Self.face.stroke(Color(hex: 0xEADCC3))
            Self.stub.fill(Color(hex: 0xD4431E))
            ForEach(0..<16, id: \.self) { Circle().fill(.white).frame(width: 4, height: 4).offset(x: 638, y: 20 + CGFloat($0) * 12) }
            front.frame(width: 640, height: 224)
            back.frame(width: 264, height: 224, alignment: .top).offset(x: 640)
        }
        .frame(width: 904, height: 224, alignment: .topLeading)
        .scaleEffect(k, anchor: .topLeading).frame(width: 904 * k, height: 224 * k, alignment: .topLeading)
        .accessibilityElement(children: .contain).accessibilityLabel("职绘会员邀请券")
    }

    private var front: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("职绘会员邀请券").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                Text(mine.code).font(V3.number(40, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled).frame(height: 52).padding(.vertical, 4)
                Text(PlanCopy.ticketNote(mine)).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if mine.redeemEnabled, mine.isEnabled {
                    HStack(spacing: 12) {
                        Button(copied == "text" ? "已复制" : "复制邀请文案") { copy("text") }.buttonStyle(MemberButtonStyle(dark: true, height: 32)).disabled(session.api.origin == nil)
                        Button(copied == "code" ? "已复制" : "复制邀请码") { copy("code") }.buttonStyle(MemberButtonStyle(height: 32))
                    }.padding(.top, 16)
                }
            }
            Spacer(minLength: 0)
            if let mark = BundledImage.named("mark", in: "Branding") { Image(nsImage: mark).resizable().interpolation(.high).scaledToFit().frame(width: 152, height: 152).accessibilityHidden(true) }
        }.padding(.leading, 40).padding(.trailing, 32)
    }

    private var back: some View {
        let quarterly = tiers.contains { $0.quarter != nil }
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("你获得返现").font(V3.sans(14))
                Spacer()
                Text(PlanCopy.share(mine)).font(V3.number(36, weight: .medium))
            }.frame(height: 43)
            row(mine.promoter == true ? "好友购买" : "好友开通", "按月", quarterly ? "按季" : nil).font(V3.sans(12)).frame(height: 26).padding(.top, 8)
            ForEach(tiers) { tier in
                row(tier.title, tier.month ?? "—", quarterly ? tier.quarter ?? "—" : nil).font(V3.sans(14)).monospacedDigit().frame(height: 30)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.28)).frame(height: 1) }
            }
        }.foregroundStyle(.white).padding(.horizontal, 32).padding(.top, 26)
    }

    private func row(_ title: String, _ month: String, _ quarter: String?) -> some View {
        HStack(spacing: 0) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(month).frame(width: 60, alignment: .trailing)
            if let quarter { Text(quarter).frame(width: 60, alignment: .trailing) }
        }.lineLimit(1)
    }

    private func copy(_ kind: String) {
        let text = kind == "code" ? mine.code : session.api.origin.map { PlanCopy.shareText(mine, origin: $0) }
        guard let text else { return }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else { return }
        copied = kind
        Task { try? await Task.sleep(for: .seconds(1.6)); if copied == kind { copied = nil } }
    }

    private static let teeth = (0..<14).map { 8 + CGFloat($0) * 16 }
    private static let face = Path { path in
        path.move(to: .zero); path.addLine(to: CGPoint(x: 630, y: 0))
        path.addArc(center: CGPoint(x: 640, y: 0), radius: 10, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: 640, y: 214))
        path.addArc(center: CGPoint(x: 640, y: 224), radius: 10, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        path.addLine(to: CGPoint(x: 0, y: 224))
        for y in teeth.reversed() { path.addArc(center: CGPoint(x: 0, y: y), radius: 5, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true) }
        path.closeSubpath()
    }
    private static let stub = Path { path in
        path.move(to: CGPoint(x: 650, y: 0)); path.addLine(to: CGPoint(x: 904, y: 0))
        for y in teeth { path.addArc(center: CGPoint(x: 904, y: y), radius: 5, startAngle: .degrees(270), endAngle: .degrees(90), clockwise: true) }
        path.addLine(to: CGPoint(x: 904, y: 224)); path.addLine(to: CGPoint(x: 650, y: 224))
        path.addArc(center: CGPoint(x: 640, y: 224), radius: 10, startAngle: .degrees(0), endAngle: .degrees(-90), clockwise: true)
        path.addLine(to: CGPoint(x: 640, y: 10))
        path.addArc(center: CGPoint(x: 640, y: 0), radius: 10, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.closeSubpath()
    }
}
