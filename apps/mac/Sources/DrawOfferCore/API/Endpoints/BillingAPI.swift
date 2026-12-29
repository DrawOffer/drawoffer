import Foundation

/// 会员、积分与邀请（`/api/billing`）。金额与积分都是后端给的十进制字符串，原样显示，不在客户端换算。
public enum BillingAPI {
    /// 在售的会员档位与积分包，带当前档位、已开通的付款方式。会员没有开放时后端回 404 `BILLING_PLANS_UNAVAILABLE`。
    public static func plans() -> Endpoint<PlanCatalog> { .init("GET", "/api/billing/plans") }

    /// 查一笔订单的付款与到账；付款通知迟到时后端会主动去微信、支付宝查一次。
    public static func order(_ orderNo: String) -> Endpoint<OrderStatus> { .init("GET", "/api/billing/orders/\(orderNo)") }

    public enum Direction: String, Sendable { case use, gain }
    /// `mergeDays`：同一天同一项的扣费合成一行，`count` 是合了几笔。
    public static func ledger(direction: Direction? = nil, cursor: String? = nil, limit: Int = 20, mergeDays: Bool = false) -> Endpoint<CreditLedger> {
        .init("GET", "/api/billing/ledger", query: ["direction": direction?.rawValue, "cursor": cursor, "limit": String(limit), "merge": mergeDays ? "day" : nil])
    }

    public static func inviteCode() -> Endpoint<InviteCode> { .init("GET", "/api/billing/invite-code") }

    public static func inviteRewards(cursor: String? = nil, limit: Int = 20) -> Endpoint<InviteRewardPage> {
        .init("GET", "/api/billing/invite-rewards", query: ["cursor": cursor, "limit": String(limit)])
    }

    /// 会员中心的方案卡；没有可卖的方案时 `card` 为空。
    public static func plansCard() -> Endpoint<PlansCardReply> { .init("GET", "/api/agent/cards/plans") }

    /// 核对好友的邀请码。不能用时抛 `ServerReasonError`，`reason` 是后端写好的中文原因。
    public static func checkInviteCode(_ code: String) -> Endpoint<InviteCheck> {
        .init("POST", "/api/billing/invite-codes/check", body: ["code": .string(code)])
    }

    /// 下单（`action` 是方案卡里的动作 id）。同一账号再下一单时后端会关掉上一单，条件相同的订单会被重用。
    public static func placeOrder(action: String, key: String, inviteCode: String?, channel: PayChannel) -> Endpoint<PlacedOrder> {
        .init("POST", "/api/agent/actions/\(action)", body: ["idempotency_key": .string(key), "invite_code": inviteCode.map(JSONValue.string), "channel": .string(channel.rawValue)])
    }

    public static func ticket(_ id: String) -> Endpoint<PayTicket> { .init("GET", "/api/agent/tickets/\(id)") }

    /// 会员、各类积分和存储空间。
    public static func summary() -> Endpoint<BillingSummary> {
        .init("GET", "/api/billing/summary", decode: { BillingSummary(json: $0) })
    }

    /// 推广者中心；没签约过的账号后端回 404 `BILLING_PROMOTER_NOT_FOUND`。
    public static func promoter() -> Endpoint<Promoter> { .init("GET", "/api/billing/promoter") }
}

/// 带中文原因的业务错误（响应体 `{error, reason}`），界面直接把 `reason` 显示出来。只收会员、邀请码和下单这几类，其他接口仍是 `APIError.server`。
public struct ServerReasonError: Error, Equatable, Sendable {
    public let code: String
    public let reason: String
    public init?(body: JSONValue?) {
        guard let code = body?["error"]?.stringValue, let reason = body?["reason"]?.stringValue, !reason.isEmpty,
              code.hasPrefix("BILLING_INVITE_") || code == "AGENT_ACTION_UNAVAILABLE" else { return nil }
        self.code = code; self.reason = reason
    }
}

public enum PayChannel: String, OpenEnum { case alipay, wechat, unknown }

public struct PlansCardReply: Decodable, Sendable, Equatable { public let card: PlansCard? }

/// 会员中心的方案卡（Web `AgentCard`）：后端给数字和代码，文案由 `PlanCopy` 写。
public struct PlansCard: Decodable, Sendable, Equatable {
    public struct Account: Decodable, Sendable, Equatable {
        public let available: String
        public let membership: MembershipView?
    }
    public struct Free: Decodable, Sendable, Equatable { public let benefits: Benefits }
    public struct Benefits: Decodable, Sendable, Equatable {
        public struct Item: Decodable, Sendable, Equatable {
            public let text: String
            public let estimates: [String]?
            /// 只给还能用邀请码的人看
            public let invite: Bool?
        }
        public struct Use: Decodable, Sendable, Equatable { public let label: String; public let value: String }
        public let lead: String?
        public let items: [Item]?
        /// 积分包：全部用于某一项时大约能用多少
        public let uses: [Use]?
    }
    public struct Compare: Decodable, Sendable, Equatable {
        public struct Row: Decodable, Sendable, Equatable {
            public let label: String
            public let note: String?
            public let values: [String]?
            public let included: Bool?
        }
        public struct Group: Decodable, Sendable, Equatable { public let title: String; public let rows: [Row] }
        public let tiers: [String]
        public let groups: [Group]
    }
    public struct Invite: Decodable, Sendable, Equatable {
        /// 邀请码能用在哪一组商品上
        public let group: String
        /// 注册时用的邀请码，还能用时才有
        public let prefill: String?
        public let bonuses: [String: String]?
    }
    public struct Credit: Decodable, Sendable, Equatable { public let title: String; public let days: Int; public let amount: String }
    public struct Item: Decodable, Sendable, Equatable, Identifiable {
        public struct Plan: Decodable, Sendable, Equatable {
            public let kind: String
            public let tier: String?
            public let days: Int?
            public let points: String
            public let price: String
            public let monthlyTotal: String?
            public let saving: String?
        }
        public struct Action: Decodable, Sendable, Equatable {
            public let id: String
            public let label: String
            /// start / renew / upgrade / pack
            public let type: String?
            public let value: String?
            public let startTime: String?
            public let endTime: String?
            public let currentEndTime: String?
            public let credit: Credit?
        }
        public let id: String
        public let group: String?
        public let title: String
        public let subline: String?
        public let price: String?
        public let featured: Bool?
        public let current: Bool?
        /// 为什么现在不能买：current / lower_tier / credit_exceeds
        public let blocked: String?
        public let lines: [String]?
        public let plan: Plan?
        public let benefits: Benefits?
        public let action: Action?
    }
    public let items: [Item]
    /// 付款暂停时为假：方案照列，点购买只提示。
    public let purchaseOpen: Bool?
    public let payChannels: [PayChannel]?
    public let account: Account?
    public let free: Free?
    public let compare: Compare?
    public let invite: Invite?
}

/// 会员状态。`endTime` 是全部到期（含已提前买好的下一段），`currentEndTime` 是眼下这一段；`legacy` 是现行方案之前卖的档位。
public struct MembershipView: Decodable, Sendable, Equatable {
    public struct Next: Decodable, Sendable, Equatable { public let tier: String; public let title: String; public let startTime: String; public let endTime: String }
    public let tier: String
    public let title: String
    public let legacy: Bool
    public let currentEndTime: String
    public let endTime: String
    public let daysLeft: Int
    /// 到期前几天才能续费
    public let renewable: Bool
    public let next: Next?
}

/// 核对过的邀请码，以及它给每个方案多送多少积分。
public struct InviteCheck: Decodable, Sendable, Equatable {
    public let code: String
    public let bonuses: [String: String]
}

public struct OrderSummary: Decodable, Sendable, Equatable {
    public let orderNo: String
    public let title: String
    public let kind: String
    public let action: String
    public let days: Int?
    public let points: String
    public let amount: String
    public let price: String?
    public let bonus: String?
    public let credit: PlansCard.Credit?
    /// 提前买的下一段：积分到那天才发
    public let scheduled: Bool?
    public let startTime: String?
    public let currentEndTime: String?
    public let endTime: String?
    public let expireTime: String?
    /// 按服务器时钟算的剩余秒数，本机时间不准也不影响二维码何时失效。
    public let secondsLeft: Double?
}

public struct PlacedOrder: Decodable, Sendable, Equatable {
    public let ticket: String
    /// 支付宝：嵌进页面的二维码网页
    public let qrUrl: String?
    /// 微信：要自己画成二维码的 `weixin://` 链接
    public let codeUrl: String?
    public let order: OrderSummary?
}

public struct PayTicket: Decodable, Sendable, Equatable {
    public enum State: String, OpenEnum { case pending, done, closed, review, refunded, unknown }
    public let state: State
    public let text: String?
    public let order: OrderSummary?
}

public struct PlanCatalog: Decodable, Sendable, Equatable {
    public struct Group: Decodable, Sendable, Equatable, Identifiable { public let id: String; public let label: String; public let notes: [String]? }
    public struct Account: Decodable, Sendable, Equatable {
        public let tier: String
        public let tierTitle: String?
        public let endTime: String?
        public let available: String
    }
    /// 付款暂停时为假：方案照列，点付款只提示。
    public let purchaseOpen: Bool
    public let payChannels: [PayChannel]
    public let groups: [Group]
    public let items: [Plan]
    public let account: Account?
}

public struct Plan: Decodable, Sendable, Equatable, Identifiable {
    public struct Numbers: Decodable, Sendable, Equatable {
        public let kind: String
        public let tier: String?
        public let days: Int?
        public let points: String
        public let price: String
        public let original: String?
    }
    public struct Action: Decodable, Sendable, Equatable {
        public let id: String
        public let label: String
        /// 这个用户现在要付的金额（升级时是差价），带 `¥`。
        public let amount: String
        public let caption: String?
        public let type: String
        public let value: String
    }
    public let id: String
    public let group: String
    public let title: String
    public let price: String
    public let period: String
    public let headline: String
    public let lines: [String]
    public let plan: Numbers
    public let subline: String?
    public let image: String?
    public let badge: String?
    public let featured: Bool?
    public let current: Bool?
    /// 不能买时的说明；能买时 `action` 有值。
    public let note: String?
    public let action: Action?
}

public struct OrderStatus: Decodable, Sendable, Equatable {
    public enum State: String, OpenEnum { case pending, done, closed, review, refunded, unknown }
    public struct Order: Decodable, Sendable, Equatable {
        public let orderNo: String
        public let channel: PayChannel?
        public let title: String
        public let kind: String
        public let action: String
        public let days: Int?
        public let points: String
        public let amount: String
        public let discount: String?
        /// 按服务器时钟算的剩余秒数，本机时间不准也不影响二维码何时失效。
        public let secondsLeft: Int
        public let endTime: String?
    }
    public let ticket: String
    public let status: State
    public let text: String
    public let order: Order?
}

public struct CreditLedger: Decodable, Sendable, Equatable {
    public struct Item: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let occurTime: String
        public let title: String
        public let bucketType: String
        public let entryType: String
        public let points: String
        public let count: Int?
    }
    public struct Month: Decodable, Sendable, Equatable { public let used: String; public let gained: String }
    public let items: [Item]
    public let nextCursor: String?
    /// 本月合计，只有第一页带。
    public let month: Month?
}

/// 我的邀请码（签约推广者返回的是推广码）、能得多少返现和累计。
public struct InviteCode: Decodable, Sendable, Equatable {
    public struct Reward: Decodable, Sendable, Equatable {
        public let planCode: String
        public let title: String
        public let tier: String?
        public let days: Int?
        public let price: String
        public let reward: String
    }
    public let code: String
    public let isEnabled: Bool
    /// 全站开关：后台暂停兑换时为假。
    public let redeemEnabled: Bool
    /// 好友用这个码最少、最多多得多少积分。
    public let bonusMinPoints: String
    public let bonusMaxPoints: String
    /// 返现占好友实付的百分比；按每单固定金额结算的推广者为空，看 `rule`。
    public let rewardPercent: String?
    public let rule: Promoter.Rule?
    public let rewards: [Reward]
    public let pendingAmount: String
    public let paidAmount: String
    public let invitedCount: Int
    public let registeredCount: Int?
    public let promoter: Bool?
}

public struct InviteRewardPage: Decodable, Sendable, Equatable {
    public struct Item: Decodable, Sendable, Equatable, Identifiable {
        public enum Status: String, OpenEnum { case pending, paid, void, unknown }
        public let id: String
        public let amount: String
        public let status: Status
        public let planTitle: String
        /// start / renew / upgrade / pack
        public let orderAction: String?
        public let planDays: Int?
        public let buyerLabel: String
        public let createTime: String
        /// 正在提现，以及一笔奖励拆开提现时：正在提现的部分、已经到账的部分。
        public let inPayout: Bool?
        public let inPayoutAmount: String?
        public let settledAmount: String?
    }
    public let items: [Item]
    public let nextCursor: String?
}

public struct Promoter: Decodable, Sendable, Equatable {
    public enum Status: String, OpenEnum { case active, ended, unknown }
    public struct Rule: Decodable, Sendable, Equatable {
        /// rate 按实付金额的百分比，fixed 每单固定金额。
        public let commissionMode: String
        public let commissionPercent: String?
        public let commissionAmount: String?
        /// first 只算每个用户的首单，all 算 `scopeMonths` 个月内的每一单（为空则不限）。
        public let orderScope: String
        public let scopeMonths: Int?
    }
    public struct Stats: Decodable, Sendable, Equatable {
        public let registered: Int
        public let payingUsers: Int
        public let paidAmount: String
        public let rewardOrders: Int
        public let pendingReward: String
        public let paidReward: String
    }
    public let code: String
    public let codeEnabled: Bool
    public let status: Status
    public let signTime: String
    public let endTime: String?
    public let rule: Rule
    public let discountEnabled: Bool
    public let discountAmount: String
    public let stats: Stats
}
