import DrawOfferCore
import SwiftUI

/// 会员方案：免费版和在售方案并排，下面是邀请码、权益对比和常见问题（Web `MembershipTab`）。
struct MemberPlansTab: View {
    let card: PlansCard
    @Binding var cycle: PlanCopy.Cycle
    let invite: InviteCodeModel?
    let paused: Bool
    let width: CGFloat
    let buy: (PlansCard.Item) -> Void

    var body: some View {
        let cycles = [PlanCopy.Cycle.month, .quarter].filter { !PlanCopy.plans(card, $0).isEmpty }
        let items = PlanCopy.plans(card, cycles.contains(cycle) ? cycle : cycles.first ?? .month)
        let buttons = PlanCopy.buttons(items), member = PlanCopy.onCurrentPlan(card)
        VStack(spacing: 0) {
            MemberHead(title: "选择适合你的会员方案", status: PlanCopy.status(card)) {
                if cycles.count > 1 {
                    MemberSegmented(options: [.init(value: PlanCopy.Cycle.month, label: "按月"), .init(value: .quarter, label: "按季", hint: PlanCopy.quarterHint(card))],
                                    selection: cycle, change: { cycle = $0 }).padding(.top, 12)
                }
            }
            if paused { MemberPausedNotice() }
            MemberCardGrid(columns: width > 1000 ? 4 : width > 640 ? 2 : 1, cards: [AnyView(
                PlanCard(title: "免费版", sub: "先试试，看合不合适", price: "¥0", note: "不用付费，注册即可使用",
                         button: .init(label: card.account?.membership == nil ? "当前方案" : "已包含")) {
                    BenefitList(benefits: card.free?.benefits, withInvite: false)
                })] + items.map { item in AnyView(
                    PlanCard(title: item.title, sub: item.subline, badge: !member && item.featured == true ? "推荐" : nil,
                             price: PlanCopy.yuan(item.plan?.price ?? item.price), struck: item.plan?.monthlyTotal.map { PlanCopy.yuan($0) }, note: PlanCopy.priceNote(item),
                             button: buttons[item.id] ?? .init(label: "已包含"), highlight: member ? item.current == true : item.featured == true, buy: { buy(item) }) {
                        BenefitList(benefits: item.benefits, withInvite: invite != nil)
                    })
                })
            HStack(alignment: .top, spacing: 24) {
                if let invite { InviteCodeField(invite: invite, placeholder: PlanCopy.invitePlaceholder(card)).frame(maxWidth: 420, alignment: .leading) }
                Spacer(minLength: 0)
                Text(PlanCopy.payNote(card)).font(V3.sans(13)).foregroundStyle(V3.fnt).fixedSize().frame(minHeight: 44)
            }.padding(.top, 20).padding(.bottom, 40)
            if let compare = card.compare { CompareTable(compare: compare, plans: items, width: width) }
            MemberFaq(rows: PlanCopy.faq(card)).padding(.top, 56)
        }.frame(width: width)
    }
}

/// 积分充值：同样的卡片，写明这些积分全用在一项上大约够用多少。
struct MemberPacksTab: View {
    let card: PlansCard
    let reason: String?
    let paused: Bool
    let width: CGFloat
    let buy: (PlansCard.Item) -> Void

    var body: some View {
        let items = PlanCopy.packs(card), buttons = PlanCopy.buttons(items)
        VStack(spacing: 0) {
            MemberHead(title: "单独充值积分", status: PlanCopy.status(card, reason: reason)) {
                Text("积分包只补充积分，不包含会员的全部 AI 模型、简历份数和存储空间").font(V3.sans(13)).foregroundStyle(V3.fnt).multilineTextAlignment(.center)
                    .frame(minHeight: 44).padding(.top, 12)
            }
            if paused { MemberPausedNotice() }
            MemberCardGrid(columns: width > 640 ? 3 : 1, cards: items.map { item in
                let name = "\(PlanCopy.plain(item.plan?.points)) 积分"
                return AnyView(PlanCard(title: name, sub: item.title == name ? item.subline : item.title, badge: item.featured == true ? "推荐" : nil,
                                        price: PlanCopy.yuan(item.plan?.price ?? item.price), note: PlanCopy.priceNote(item),
                                        button: buttons[item.id] ?? .init(label: "暂不可用"), highlight: item.featured == true, buy: { buy(item) }) {
                    if let uses = item.benefits?.uses, !uses.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("全部用于其中一项时，约可使用").font(V3.sans(12)).foregroundStyle(V3.fnt)
                            ForEach(uses, id: \.label) { use in
                                HStack { Text(use.label).foregroundStyle(V3.sub); Spacer(minLength: 8); Text(use.value).foregroundStyle(V3.txt) }.font(V3.sans(14))
                            }
                        }
                    }
                })
            })
            Text(PlanCopy.payNote(card)).font(V3.sans(13)).foregroundStyle(V3.fnt).padding(.top, 20)
        }.frame(width: width)
    }
}

// MARK: - 零件

private struct MemberHead<Extra: View>: View {
    let title: String
    let status: String
    @ViewBuilder var extra: () -> Extra
    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(V3.serif(36)).foregroundStyle(V3.txt).frame(height: 46).minimumScaleFactor(0.7).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text(status).font(V3.sans(14)).foregroundStyle(V3.sub).multilineTextAlignment(.center).lineHeight(14, 22).padding(.top, 6)
            extra()
        }.frame(maxWidth: .infinity).padding(.top, 32).padding(.bottom, 24)
    }
}

private struct MemberPausedNotice: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle").font(.system(size: 14)).foregroundStyle(Color(hex: 0xA35F16))
            (Text(PlanCopy.pausedTitle).fontWeight(.medium).foregroundStyle(V3.txt) + Text("  " + PlanCopy.pausedDetail).foregroundStyle(V3.sub)).font(V3.sans(14))
            Spacer(minLength: 0)
        }.padding(.bottom, 20)
    }
}

/// 一行几张卡，同一行等高。
private struct MemberCardGrid: View {
    let columns: Int
    let cards: [AnyView]
    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(stride(from: 0, to: cards.count, by: max(1, columns))), id: \.self) { start in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(start..<start + columns, id: \.self) { index in
                        if index < cards.count { cards[index].frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
                        else { Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PlanCard<Content: View>: View {
    let title: String
    var sub: String?
    var badge: String? = nil
    let price: String
    var struck: String? = nil
    let note: String
    let button: PlanCopy.Button
    var highlight = false
    var buy: () -> Void = {}
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(title).font(V3.serif(28)).foregroundStyle(V3.txt).lineLimit(1).minimumScaleFactor(0.7).frame(height: 36)
                if let badge {
                    Text(badge).font(V3.sans(12)).foregroundStyle(V3.txt).fixedSize().padding(.horizontal, 9).padding(.vertical, 3)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(V3.fnt2))
                }
            }
            Text(sub ?? " ").font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).padding(.top, 4)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(price).font(V3.number(32, weight: .medium)).foregroundStyle(V3.txt)
                if let struck { Text(struck).font(V3.sans(14)).strikethrough().foregroundStyle(V3.quiet) }
            }.lineLimit(1).frame(height: 40).padding(.top, 20)
            Text(note).font(V3.sans(13)).foregroundStyle(V3.quiet).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Group {
                if button.buyable {
                    Button(button.label, action: buy).buttonStyle(MemberButtonStyle(dark: button.dark, height: 44, fill: true)).accessibilityLabel("\(title)：\(button.label)")
                } else {
                    Text(button.label).font(V3.sans(15, weight: .medium)).foregroundStyle(V3.quiet).frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color(hex: 0xF0EEE6), in: RoundedRectangle(cornerRadius: 8))
                }
            }.padding(.top, 24)
            Rectangle().fill(V3.line).frame(height: 1).padding(.top, 24).padding(.bottom, 20)
            content()
            Spacer(minLength: 0)
        }
        .padding(27).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(highlight ? V3.txt : Color(hex: 0xE8E8E5), lineWidth: highlight ? 1.5 : 1))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

struct CheckLine: View {
    let text: String
    var notes: [String] = []
    var strong = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(V3.txt).frame(width: 16, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(text).font(V3.sans(14, weight: strong ? .medium : .regular)).foregroundStyle(V3.txt).lineHeight(14, 22)
                ForEach(notes, id: \.self) { Text($0).font(V3.sans(13)).foregroundStyle(V3.fnt).lineHeight(13, 20) }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BenefitList: View {
    let benefits: PlansCard.Benefits?
    let withInvite: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lead = benefits?.lead { Text(lead).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt) }
            ForEach((benefits?.items ?? []).filter { withInvite || $0.invite != true }, id: \.text) { item in
                CheckLine(text: item.text, notes: item.estimates ?? [], strong: item.estimates?.isEmpty == false)
            }
        }
    }
}

private struct CompareTable: View {
    let compare: PlansCard.Compare
    let plans: [PlansCard.Item]
    let width: CGFloat

    private var heads: [(title: String, price: String)] {
        compare.tiers.map { tier in
            if tier == "none" { return ("免费版", "¥0") }
            guard let item = plans.first(where: { $0.plan?.tier == tier }), let plan = item.plan else { return (tier, "") }
            return (item.title, "\(PlanCopy.yuan(plan.price)) / \(plan.days ?? 0) 天")
        }
    }

    var body: some View {
        let heads = heads, first = (width * 0.28).rounded(), column = (width - first) / CGFloat(max(1, heads.count))
        VStack(spacing: 0) {
            Text("权益对比").font(V3.serif(24)).foregroundStyle(V3.txt).frame(height: 32).accessibilityAddTraits(.isHeader)
            Text("可用量按每月积分全部用于该项估算，各项可以搭配使用").font(V3.sans(14)).foregroundStyle(V3.fnt).padding(.top, 6).padding(.bottom, 20)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: first, height: 1)
                    ForEach(Array(heads.enumerated()), id: \.offset) { _, head in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(head.title).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                            Text(head.price).font(V3.sans(12)).foregroundStyle(V3.fnt)
                        }.lineLimit(1).padding(.leading, 24).frame(width: column, alignment: .leading)
                    }
                }.frame(height: 74)
                ForEach(compare.groups, id: \.title) { group in
                    Text(group.title).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.sub).padding(.leading, 24)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 42).background(V3.field)
                    ForEach(group.rows, id: \.label) { row in
                        HStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.label).font(V3.sans(14)).foregroundStyle(V3.txt)
                                if let note = row.note { Text(note).font(V3.sans(12)).foregroundStyle(V3.fnt) }
                            }.padding(.leading, 24).padding(.trailing, 8).frame(width: first, alignment: .leading)
                            ForEach(heads.indices, id: \.self) { index in
                                Group {
                                    if row.included == true { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).accessibilityLabel("包含") }
                                    else { Text(row.values.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? "—").font(V3.sans(14)) }
                                }.foregroundStyle(V3.txt).padding(.leading, 24).padding(.trailing, 8).frame(width: column, alignment: .leading)
                            }
                        }.padding(.vertical, 8).frame(minHeight: 52).overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0xE8E8E5)))
            Text("AI 对话的轮数按平均消耗估算，对话越长、引用内容越多，消耗越多。每个模型的平均消耗可以在对话的模型列表中查看")
                .font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
        }
    }
}

private struct MemberFaq: View {
    let rows: [(question: String, answer: String)]
    @State private var open: Set<String> = ["积分如何扣除？"]
    var body: some View {
        VStack(spacing: 0) {
            Text("常见问题").font(V3.serif(24)).foregroundStyle(V3.txt).frame(height: 32).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.question) { row in
                let shown = open.contains(row.question)
                VStack(alignment: .leading, spacing: 0) {
                    Button { withAnimation(.easeOut(duration: 0.15)) { if shown { open.remove(row.question) } else { open.insert(row.question) } } } label: {
                        HStack {
                            Text(row.question).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                            Spacer(minLength: 12)
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).rotationEffect(.degrees(shown ? 180 : 0))
                        }.padding(.vertical, 16).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityValue(shown ? "已展开" : "已收起")
                    if shown {
                        Text(row.answer).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).padding(.bottom, 16)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
            }
        }.frame(maxWidth: 760)
    }
}

/// 读取方案期间（稿 466:3454）：标题、周期切换和会员档名照常显示，价格、按钮和权益画占位。
struct MemberPlansSkeleton: View {
    let packs: Bool
    let width: CGFloat
    private static let names = ["免费版", "初级会员", "中级会员", "高级会员"]
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(packs ? "单独充值积分" : "选择适合你的会员方案").font(V3.serif(36)).foregroundStyle(V3.txt).frame(height: 46).minimumScaleFactor(0.7).lineLimit(1)
                V3Skeleton(width: 186, height: 10).frame(height: 22).padding(.top, 6)
                if !packs {
                    MemberSegmented(options: [.init(value: PlanCopy.Cycle.month, label: "按月"), .init(value: .quarter, label: "按季")],
                                    selection: .month, change: { _ in }).padding(.top, 12).allowsHitTesting(false)
                }
            }.padding(.top, 32).padding(.bottom, 24)
            MemberCardGrid(columns: packs ? (width > 640 ? 3 : 1) : width > 1000 ? 4 : width > 640 ? 2 : 1,
                           cards: (0..<(packs ? 3 : 4)).map { AnyView(card($0)) })
        }.frame(width: packs ? min(896, width) : width).accessibilityElement(children: .ignore).accessibilityLabel("正在加载方案…")
    }

    private func card(_ index: Int) -> some View {
        let featured = !packs && index == 2
        return VStack(alignment: .leading, spacing: 0) {
            if packs { V3Skeleton(width: 110, height: 24, radius: 6) }
            else {
                HStack(spacing: 8) {
                    Text(Self.names[index]).font(V3.serif(24)).foregroundStyle(V3.txt)
                    if featured {
                        Text("推荐").font(V3.sans(11)).foregroundStyle(V3.sub).padding(.horizontal, 7).padding(.vertical, 2)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(V3.cl))
                    }
                }.frame(height: 30)
            }
            V3Skeleton(width: 108, height: 10).padding(.top, 14)
            V3Skeleton(width: index == 0 ? 32 : 70, height: 20).padding(.top, 32)
            V3Skeleton(width: 122, height: 10).padding(.top, 19)
            V3Skeleton(height: 44, radius: 22).padding(.top, 29)
            Rectangle().fill(V3.line).frame(height: 1).padding(.top, 24).padding(.bottom, 26)
            VStack(alignment: .leading, spacing: 23) {
                ForEach(Array(([72, 100, 66, 46, 160, 142, 142] as [CGFloat]).enumerated()), id: \.offset) { _, line in V3Skeleton(width: line, height: 10) }
            }.padding(.leading, 26)
        }
        .padding(27).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(featured ? V3.txt : Color(hex: 0xE8E8E5)))
    }
}
