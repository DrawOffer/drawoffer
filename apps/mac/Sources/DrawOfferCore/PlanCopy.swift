import Foundation

/// 会员中心和付款弹窗的文案（Web `features/assistant/planCopy.ts`）：后端只给数字和代码，这里写成字。
public enum PlanCopy {
    public typealias Item = PlansCard.Item
    public enum Cycle: String, Sendable { case month, quarter }

    public static let pausedTitle = "支付服务正在升级，暂时无法在线付款"
    public static let pausedDetail = "恢复后即可购买，已有的会员和积分照常使用。"
    public static let unavailable = "暂时无法处理，请稍后再试。"

    // MARK: 数字和日期

    public static func number(_ value: String?) -> Double? {
        value.flatMap { Double($0.replacingOccurrences(of: "¥", with: "")) }.flatMap { $0.isFinite ? $0 : nil }
    }

    /// 「19.90」→「19.9」，「50.00」→「50」：最多两位小数，不留末尾的零，不加千分位。
    public static func plain(_ value: Double) -> String {
        let cents = (value * 100).rounded() / 100
        if cents == cents.rounded(), abs(cents) < 1e15 { return String(Int(cents)) }
        var text = String(format: "%.2f", cents)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
    public static func plain(_ value: String?) -> String { number(value).map(plain) ?? value ?? "" }
    public static func yuan(_ value: String?) -> String { "¥" + plain(value) }

    /// 「¥38.94」：返现金额总是带分。
    public static func money(_ value: String?) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2; formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_US")
        return "¥" + (formatter.string(from: NSNumber(value: number(value) ?? 0)) ?? "0.00")
    }

    private static func text(_ value: String?, _ pattern: String) -> String {
        value.flatMap(ISOTime.parse).map { Beijing.text($0, pattern, locale: Beijing.posix) } ?? ""
    }
    /// 「1 月 13 日」
    public static func monthDay(_ value: String?) -> String { text(value, "M 月 d 日") }
    /// 「2027 年 1 月 13 日」
    public static func fullDate(_ value: String?) -> String { text(value, "yyyy 年 M 月 d 日") }
    /// 「10-26」
    public static func shortDate(_ value: String?) -> String { text(value, "MM-dd") }
    /// 「今天 15:30」「10-26 15:30」
    public static func stamp(_ value: String, now: Date = Date()) -> String {
        guard let date = ISOTime.parse(value) else { return "" }
        let time = Beijing.text(date, "HH:mm", locale: Beijing.posix)
        return Beijing.calendar.isDate(date, inSameDayAs: now) ? "今天 " + time : Beijing.text(date, "MM-dd ", locale: Beijing.posix) + time
    }

    // MARK: 方案

    public static func cycle(_ item: Item) -> Cycle { (item.plan?.days ?? 0) > 31 ? .quarter : .month }
    public static func plans(_ card: PlansCard, _ cycle: Cycle) -> [Item] { card.items.filter { $0.group == "membership" && self.cycle($0) == cycle } }
    public static func packs(_ card: PlansCard) -> [Item] { card.items.filter { $0.group == "pack" } }

    /// 「约 9 折」：按季比同样几个月按月买便宜多少。
    public static func quarterHint(_ card: PlansCard) -> String? {
        let ratios = plans(card, .quarter).compactMap { item -> Double? in
            guard let price = number(item.plan?.price), let total = number(item.plan?.monthlyTotal), total > 0 else { return nil }
            return price / total
        }
        guard !ratios.isEmpty else { return nil }
        let tenths = (ratios.reduce(0, +) / Double(ratios.count) * 100).rounded() / 10
        return tenths > 0 && tenths < 10 ? "约 \(plain(tenths)) 折" : nil
    }

    public static func planName(_ membership: MembershipView?) -> String { membership?.title ?? "免费版" }

    public static func daysLeft(_ membership: MembershipView) -> String {
        membership.daysLeft > 0 ? "\(membership.title)还有 \(membership.daysLeft) 天到期" : "\(membership.title)今天到期"
    }

    /// 标题下面一行：现在是哪个方案、到什么时候、还剩多少。`reason` 是被什么挡下来才打开的。
    public static func status(_ card: PlansCard, reason: String? = nil) -> String {
        let lead = ["exhausted": "积分不足，刚才的操作没有完成。", "model": "这个模型需要开通会员后使用。", "feature": "这项功能需要开通会员后使用。"][reason ?? ""] ?? ""
        guard let account = card.account else { return lead }
        let points = plain(account.available)
        guard let member = account.membership else { return lead + "当前为免费版，本月还可用 \(points) 积分" }
        if let next = member.next { return lead + "当前为\(member.title)，\(monthDay(member.currentEndTime))到期后接\(next.title)，还可用 \(points) 积分" }
        if member.legacy { return lead + "当前为\(member.title)，\(monthDay(member.currentEndTime))到期。现在开通，新方案从到期日开始" }
        if member.renewable { return lead + "\(daysLeft(member))，还可用 \(points) 积分，现在可以续费" }
        return lead + "当前为\(member.title)，\(monthDay(member.endTime))到期，还可用 \(points) 积分"
    }

    /// 已经在现行方案上；旧版会员看到的方案和免费用户一样。
    public static func onCurrentPlan(_ card: PlansCard) -> Bool { card.account?.membership.map { !$0.legacy } ?? false }

    public struct Button: Equatable, Sendable {
        public let label: String
        public var buyable = false
        public var dark = false
        public init(label: String, buyable: Bool = false, dark: Bool = false) { self.label = label; self.buyable = buyable; self.dark = dark }
    }

    /// 每个方案一个按钮，最多一个黑的：先给续费，再给推荐，再给第一个能买的。
    public static func buttons(_ items: [Item]) -> [String: Button] {
        let buyable = items.filter { $0.action != nil }
        let dark = buyable.first { $0.action?.type == "renew" } ?? buyable.first { $0.featured == true } ?? buyable.first
        return Dictionary(items.map { ($0.id, button($0, dark: $0.id == dark?.id)) }, uniquingKeysWith: { first, _ in first })
    }

    private static func button(_ item: Item, dark: Bool) -> Button {
        if let action = item.action {
            let label = switch action.type {
            case "renew": "续费"
            case "upgrade": "升级"
            case "pack": "购买 \(plain(item.plan?.points)) 积分"
            case "start": "开通\(item.title)"
            default: action.label
            }
            return Button(label: label, buyable: true, dark: dark)
        }
        if item.current == true { return Button(label: "当前方案") }
        return Button(label: item.blocked == "credit_exceeds" ? "升级" : "已包含")
    }

    public static func priceNote(_ item: Item) -> String {
        guard let plan = item.plan, plan.kind != "pack" else { return "长期有效，不随会员到期清零" }
        if item.blocked == "credit_exceeds" { return "抵扣已超出价格，请选择按季升级" }
        let days = plan.days.map(String.init) ?? ""
        return plan.saving.map { "\(days) 天有效，比按月省 \(yuan($0))" } ?? "\(days) 天有效，到期不自动续费"
    }

    public static func payNote(_ card: PlansCard) -> String {
        card.payChannels?.contains(.wechat) == true ? "支持支付宝和微信支付" : "支持支付宝付款"
    }

    public static func invitePlaceholder(_ card: PlansCard, plan: String? = nil) -> String {
        let bonuses = card.invite?.bonuses ?? [:]
        if let plan { return bonuses[plan].map { "填邀请码，多送 \(plain($0)) 积分" } ?? "填邀请码" }
        let top = bonuses.values.compactMap(number).max() ?? 0
        return top > 0 ? "填邀请码，最多多送 \(plain(top)) 积分" : "填邀请码"
    }

    /// 「已填邀请码 X，开通时多送 A 至 B 积分」
    public static func applied(_ check: InviteCheck) -> String {
        let values = check.bonuses.values.compactMap(number)
        guard let top = values.max(), let least = values.min(), top > 0 else { return "已填邀请码 \(check.code)" }
        return "已填邀请码 \(check.code)，开通时多送 " + (least < top ? "\(plain(least)) 至 \(plain(top)) 积分" : "\(plain(top)) 积分")
    }

    public static func faq(_ card: PlansCard) -> [(question: String, answer: String)] {
        let cheapest = packs(card).compactMap { number($0.plan?.price) }.min()
        var rows: [(question: String, answer: String)] = [
            ("积分如何扣除？", "模拟面试、面试复盘、录音转文字和网申填写等功能按固定单价扣除，AI 对话和改简历按实际用量扣除。每一笔都可以在积分明细中查看。"),
            ("优先扣除哪种积分？", "优先扣除最先到期的积分，长期有效的积分包最后扣除。"),
            ("生成失败会扣积分吗？", "按固定单价扣除的功能，没有成功完成不扣积分。模拟面试在准备完成时按题数一次扣除，之后提前结束不退还。"),
            ("积分会过期吗？", "免费积分每月 1 日重置，会员积分每 30 天发放一次，未用完的都不累计。按季购买的会员积分分三次发放。单独购买的积分包长期有效。"),
        ]
        if let cheapest { rows.append(("积分用完后，可以单独购买吗？", "可以在「积分充值」中购买积分包，\(plain(cheapest)) 元起，不开会员也能购买。积分包只补充积分，不包含会员的全部模型、简历份数和存储空间。")) }
        return rows + [
            ("开通会员后，免费积分还在吗？", "开通会员时，当月剩余的免费积分作废，会员期间改为发放会员积分。会员到期后，从下个月 1 日起恢复每月 100 积分。"),
            ("会员到期后会自动续费吗？", "不会。会员为一次性付款，到期后恢复为免费版，需要时可以再次开通。"),
            ("会员到期后，简历和文件还在吗？", "都会保留。简历可以继续查看和编辑，文件可以继续查看和下载；超出免费版的份数或容量时，暂时不能新增简历或上传文件。"),
            ("会员有效期内可以升级档位吗？", "可以补差价升级到更高档位，已付金额按剩余天数和剩余会员积分中较低的比例抵扣。升级后有效期重新计算，会员积分换为新档位的积分。同一档位在到期前 3 天可以续费，更换为更低档位需要等当前会员到期。"),
        ]
    }

    // MARK: 付款

    public struct Line: Equatable, Sendable { public let text: String; public var note: String? }

    /// 付款弹窗左栏：订单里有什么。订单建好后以订单的数字为准，建好前用方案卡上的。
    public struct Order: Sendable {
        public let title: String, validity: String
        public let lines: [Line]
        /// 到期日、抵扣这些「名称 — 值」
        public let rows: [(label: String, value: String)]
        public let amount: String?
        public let bonus: String?
        public let pack: Bool
    }

    public static func order(_ item: Item, summary: OrderSummary?, bonus: String?) -> Order {
        let action = item.action, plan = item.plan
        let pack = (summary?.kind ?? plan?.kind) == "pack"
        let days = (summary?.days ?? plan?.days).map(String.init) ?? ""
        let points = plain(summary?.points ?? plan?.points)
        let start = summary?.startTime ?? action?.startTime, end = summary?.endTime ?? action?.endTime
        let currentEnd = summary?.currentEndTime ?? action?.currentEndTime
        let renewing = action?.type == "renew", upgrading = action?.type == "upgrade"
        // 续费，或旧会员没到期就开新方案：从原来的到期日开始
        let later = !pack && !upgrading && currentEnd?.isEmpty == false
        let validity = pack ? "长期有效，不随会员到期清零"
            : renewing ? "续费 \(days) 天，到期不自动续费"
            : upgrading ? "升级后重新计算 \(days) 天"
            : later ? "\(monthDay(start))开始，\(days) 天有效"
            : "\(days) 天有效，到期不自动续费"
        var rows: [(label: String, value: String)] = []
        if later { rows += [("当前到期日", monthDay(currentEnd)), (renewing ? "续费后到期日" : "新方案到期日", monthDay(end))] }
        if let credit = summary?.credit ?? action?.credit, let price = summary?.price ?? plan?.price {
            rows += [(item.title, yuan(price)), ("\(credit.title)剩余 \(credit.days) 天抵扣", "−" + yuan(credit.amount))]
        }
        return Order(title: pack ? "\(points) 积分" : summary?.title ?? item.title, validity: validity,
                     lines: lines(item, points: points, later: later, start: start), rows: rows,
                     amount: summary?.amount ?? action?.value ?? plan?.price, bonus: summary?.bonus ?? bonus, pack: pack)
    }

    private static func lines(_ item: Item, points: String, later: Bool, start: String?) -> [Line] {
        if item.plan?.kind == "pack" {
            let counted = (item.benefits?.uses ?? []).filter { $0.value.hasSuffix("场") || $0.value.hasSuffix("次") }
            let others = counted.dropFirst().map { ($0.value.hasPrefix("约 ") ? String($0.value.dropFirst(2)) : $0.value) + $0.label }
            let first = counted.first.map { Line(text: $0.value + $0.label, note: others.isEmpty ? nil : "或 " + others.joined(separator: "、")) }
            return (first.map { [$0] } ?? []) + [Line(text: "先扣快到期的积分，再扣积分包"), Line(text: "只补充积分，不包含会员权益")]
        }
        let items = item.benefits?.items ?? []
        guard !items.isEmpty else { return (item.lines ?? []).map { Line(text: $0) } }
        let note: String? = later ? "\(monthDay(start))到账，原有会员积分当天到期"
            : item.action?.type == "upgrade" ? "原有会员积分已折算抵扣，不再保留" : items[0].estimates?.first
        return [Line(text: cycle(item) == .quarter ? "每月 \(points) 积分" : "\(points) 积分", note: note)]
            + items.dropFirst().filter { $0.invite != true }.map { Line(text: $0.text) }
    }

    public static func successTitle(_ order: OrderSummary) -> String {
        if order.kind == "pack" { return "\(plain(order.points)) 积分已到账" }
        return switch order.action {
        case "renew": "\(order.title)已续费"
        case "upgrade": "已升级为\(order.title)"
        default: "\(order.title)已开通"
        }
    }

    public static func successNote(_ order: OrderSummary) -> String {
        if order.kind == "pack" { return "长期有效，现在就可以使用" }
        let earned = plain((number(order.points) ?? 0) + (number(order.bonus) ?? 0))
        return order.scheduled == true ? "\(earned) 积分将在 \(monthDay(order.startTime))到账" : "\(earned) 积分已到账，现在就可以使用"
    }

    // MARK: 积分

    public struct MeterPart: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable { case period, gift, pack, used }
        public let kind: Kind
        public let points: Double
        public let text: String
        public var id: Kind { kind }
    }

    /// 积分明细顶上的一条：按来源分段，最后是已用的。
    public static func meter(_ summary: BillingSummary) -> [MeterPart] {
        guard let balances = summary.balances else { return [] }
        let member = summary.tier != "none"
        let left = number(member ? balances.membership.remaining : balances.freeMonthly.remaining) ?? 0
        let total = number(member ? balances.membership.total ?? balances.membership.remaining : balances.freeMonthly.total) ?? 0
        let gift = number(balances.gift.remaining) ?? 0, pack = number(balances.pack?.remaining) ?? 0, used = max(0, total - left)
        let period = member
            ? "会员积分 \(plain(left))" + (balances.membership.expireTime.map { "，\(monthDay($0))清零" } ?? "")
            : "本月免费积分 \(plain(left))，\(monthDay(balances.freeMonthly.resetTime))重置为 \(plain(balances.freeMonthly.total))"
        var parts = [MeterPart(kind: .period, points: left, text: period)]
        if gift > 0 { parts.append(.init(kind: .gift, points: gift, text: "赠送积分 \(plain(gift))" + (balances.gift.nearestExpireTime.map { "，\(monthDay($0))起到期" } ?? ""))) }
        if pack > 0 { parts.append(.init(kind: .pack, points: pack, text: "积分包 \(plain(pack))，长期有效")) }
        if used > 0 { parts.append(.init(kind: .used, points: used, text: "已用 \(plain(used))")) }
        return parts
    }

    public static func signed(_ points: String) -> String {
        let value = number(points) ?? 0
        return value > 0 ? "+" + plain(value) : plain(value).replacingOccurrences(of: "-", with: "−")
    }

    // MARK: 邀请

    /// 「10%」，或推广者每单固定的金额。
    public static func share(_ mine: InviteCode) -> String {
        if let percent = mine.rewardPercent { return plain(percent) + "%" }
        return mine.rule?.commissionAmount.map(yuan) ?? ""
    }

    public static func ticketNote(_ mine: InviteCode) -> String {
        if !mine.redeemEnabled { return "邀请码兑换已暂停，已有的返现照常结算" }
        if !mine.isEnabled { return "这个邀请码已停用，已有的返现照常结算" }
        let least = plain(mine.bonusMinPoints), most = plain(mine.bonusMaxPoints)
        if (number(most) ?? 0) <= 0 { return "好友用这个码注册或开通会员，就记在你名下" }
        return "好友填写后开通会员，可多得 \(least == most ? most : "\(least) 至 \(most)") 积分，每人限用一次"
    }

    public static func shareText(_ mine: InviteCode, origin: URL) -> String {
        var link = URLComponents(url: origin, resolvingAgainstBaseURL: false) ?? URLComponents()
        link.path = "/"; link.queryItems = [URLQueryItem(name: "ref", value: mine.code)]
        let address = link.url?.absoluteString ?? origin.absoluteString
        return (number(mine.bonusMaxPoints) ?? 0) > 0
            ? "我在用职绘准备求职。用这个链接注册，开通会员时会自动填好我的邀请码 \(mine.code)，最多多送 \(plain(mine.bonusMaxPoints)) 积分：\(address)"
            : "我在用职绘准备求职，推荐你也试试：\(address)"
    }

    public static func recordsNote(_ mine: InviteCode) -> String {
        let counts = "已注册 \(mine.registeredCount ?? 0) 人，已开通 \(mine.invitedCount) 人"
        guard mine.promoter == true, let rule = mine.rule, rule.orderScope == "all" else { return counts }
        return counts + (rule.scopeMonths.map { "。好友注册后 \($0) 个月内续费、升级、买积分包，同样按 \(share(mine)) 返现" }
            ?? "。好友以后续费、升级、买积分包，同样按 \(share(mine)) 返现")
    }

    public static func recordText(_ row: InviteRewardPage.Item) -> String {
        if row.orderAction == "pack" { return "购买 \(row.planTitle)" }
        let verb = row.orderAction == "renew" ? "续费" : row.orderAction == "upgrade" ? "升级为" : "开通"
        return verb + row.planTitle + (row.planDays.map { $0 > 31 ? "，按季" : "，按月" } ?? "")
    }

    /// 桌面端读不到提现进度的总开关，没有提现标记的一律写「待结算」。
    public static func recordState(_ row: InviteRewardPage.Item) -> String {
        if row.status == .paid { return "已到账" }
        if row.status == .void { return "已退款" }
        func part(_ value: String?) -> Bool { (number(value) ?? 0) > 0 && (number(value) ?? 0) < (number(row.amount) ?? 0) }
        if part(row.inPayoutAmount) { return "其中 \(money(row.inPayoutAmount)) 提现中" }
        if row.inPayout == true { return "提现中" }
        if part(row.settledAmount) { return "其中 \(money(row.settledAmount)) 已到账" }
        return "待结算"
    }
}
