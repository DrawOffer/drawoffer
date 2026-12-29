import DrawOfferCore
import SwiftUI

/// 对话里积分不足或需要会员的提示（Figma 01 页 417:5839，Web `CreditNotice.tsx`）：标题、说明，按当前方案给「开通会员 / 升级会员」和「购买积分」，
/// 点了打开会员中心对应的标签。
struct AccountCreditsShortCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(BillingStore.self) private var billing: BillingStore?
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    /// 真：积分不够；假：免费版不含这项功能。
    let exhausted: Bool
    /// 「把消息放回输入框」：客户端把没发出去的消息从对话里撤下来了，用它取回。
    var restore: (() -> Void)? = nil

    var body: some View {
        let summary = billing?.summary, member = summary?.membership
        // 旧版会员开新方案要等旧的到期，高级会员上面没有更高的档，这两种只有买积分有用
        let plansHelp = member.map { !$0.legacy && $0.tier != "premium" } ?? true
        let title = exhausted ? "积分不足，这次回复没有生成" : "这项功能需要开通会员"
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
            Text((exhausted ? summary.map { "当前剩余 \($0.availableText) 积分。" } ?? "" : "")
                 + (exhausted ? "你的消息已保留，补充积分后可以直接重新发送。" : "你的消息已保留，开通会员后可以直接重新发送。"))
                .font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            HStack(spacing: 10) {
                if plansHelp || !exhausted {
                    Button(member == nil ? "开通会员" : "升级会员") { router?.jump(.plans) }.buttonStyle(MemberButtonStyle(dark: true))
                }
                if exhausted { Button("购买积分") { router?.jump(.packs) }.buttonStyle(MemberButtonStyle(dark: !plansHelp)) }
                if let restore { Button("把消息放回输入框", action: restore).buttonStyle(MemberLinkStyle()).padding(.leading, 6) }
            }.padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.cl))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
        .task { await billing?.load(api: session.api) }
    }
}
