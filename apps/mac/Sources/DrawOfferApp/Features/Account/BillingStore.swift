import DrawOfferCore
import Observation

/// 会员与积分摘要，全窗口共用一份（Web `billingStore`）：侧栏档位、个人菜单、账号设置、积分明细和到期提醒都读它，付款后刷新一次就都更新。
@MainActor @Observable
final class BillingStore {
    private(set) var summary: BillingSummary?
    @ObservationIgnored private var account = ""

    func reset(account next: String) {
        guard next != account else { return }
        account = next; summary = nil
    }

    /// 读不到时保留上一次的数，返回 nil。
    @discardableResult
    func load(api: any APIClient) async -> BillingSummary? {
        let owner = account
        guard !owner.isEmpty, let next = try? await api.send(BillingAPI.summary()), owner == account else { return nil }
        summary = next
        return next
    }
}
