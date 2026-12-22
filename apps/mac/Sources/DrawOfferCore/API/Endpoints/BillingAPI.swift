import Foundation

/// 会员、积分与邀请（`/api/billing`）。金额与积分都是后端给的十进制字符串，原样显示，不在客户端换算。
public enum BillingAPI {
    /// 在售的会员档位与积分包，带当前档位、已开通的付款方式。会员没有开放时后端回 404 `BILLING_PLANS_UNAVAILABLE`。
    public static func plans() -> Endpoint<PlanCatalog> { .init("GET", "/api/billing/plans") }

    /// 查一笔订单的付款与到账；付款通知迟到时后端会主动去微信、支付宝查一次。
    public static func order(_ orderNo: String) -> Endpoint<OrderStatus> { .init("GET", "/api/billing/orders/\(orderNo)") }

    public enum Direction: String, Sendable { case use, gain }
    public static func ledger(direction: Direction? = nil, cursor: String? = nil, limit: Int = 20) -> Endpoint<CreditLedger> {
        .init("GET", "/api/billing/ledger", query: ["direction": direction?.rawValue, "cursor": cursor, "limit": String(limit)])
    }

    public static func inviteCode() -> Endpoint<InviteCode> { .init("GET", "/api/billing/invite-code") }

    public static func inviteRewards(cursor: String? = nil, limit: Int = 20) -> Endpoint<InviteRewardPage> {
        .init("GET", "/api/billing/invite-rewards", query: ["cursor": cursor, "limit": String(limit)])
    }

    /// 推广者中心；没签约过的账号后端回 404 `BILLING_PROMOTER_NOT_FOUND`。
    public static func promoter() -> Endpoint<Promoter> { .init("GET", "/api/billing/promoter") }
}

public enum PayChannel: String, OpenEnum { case alipay, wechat, unknown }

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
    }
    public struct Month: Decodable, Sendable, Equatable { public let used: String; public let gained: String }
    public let items: [Item]
    public let nextCursor: String?
    /// 本月合计，只有第一页带。
    public let month: Month?
}

public struct InviteCode: Decodable, Sendable, Equatable {
    public struct Reward: Decodable, Sendable, Equatable {
        public let planCode: String
        public let title: String
        public let price: String
        public let discount: String
        public let reward: String
    }
    public let code: String
    public let discountAmount: String
    public let isEnabled: Bool
    public let redeemEnabled: Bool
    public let rewards: [Reward]
    public let pendingAmount: String
    public let paidAmount: String
    public let invitedCount: Int
    public let registeredCount: Int?
    /// 签约推广者：`code` 是推广码，明细在推广者中心。
    public let promoter: Bool?
}

public struct InviteRewardPage: Decodable, Sendable, Equatable {
    public struct Item: Decodable, Sendable, Equatable, Identifiable {
        public enum Status: String, OpenEnum { case pending, paid, void, unknown }
        public let id: String
        public let amount: String
        public let status: Status
        public let planTitle: String
        public let buyerLabel: String
        public let createTime: String
        public let settleTime: String?
        /// 好友这笔订单实付多少。
        public let paidAmount: String?
        /// 一笔奖励拆开提现时：正在提现的部分，以及已经到账的部分。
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
