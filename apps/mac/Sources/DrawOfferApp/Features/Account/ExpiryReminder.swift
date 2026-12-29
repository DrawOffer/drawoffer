import DrawOfferCore
import SwiftUI

/// 会员快到期、已经能续费时提醒一次（Web `ExpiryReminder.tsx`），每个账号每天（北京时间）最多一次。「续费」只打开会员方案，不直接付款。
struct ExpiryReminder: View {
    let membership: MembershipView
    let close: () -> Void
    let renew: () -> Void

    var body: some View {
        let until = ISOTime.parse(membership.endTime).map { Beijing.text($0.addingTimeInterval(30 * 86_400), "M 月 d 日", locale: Beijing.posix) } ?? ""
        VStack(alignment: .leading, spacing: 0) {
            Text(PlanCopy.daysLeft(membership)).font(V3.serif(20)).foregroundStyle(V3.txt).frame(height: 28)
            Text("\(PlanCopy.monthDay(membership.endTime))到期后，会员积分清零，AI 模型恢复为基础模型。已有简历仍可查看和修改，超过 5 份时不能新建。现在按月续费，有效期会延长到 \(until)。")
                .font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("稍后再说", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).keyboardShortcut(.cancelAction)
                Button("续费\(membership.title)", action: renew).buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).keyboardShortcut(.defaultAction)
            }.padding(.top, 24)
        }
        .padding(24).frame(width: 400)
    }

    /// 这个账号今天第一次提醒时为真，并记下今天。
    static func firstToday(account: String) -> Bool {
        let key = "expiry-reminder:\(account)", day = Beijing.text(Date(), "yyyy-MM-dd", locale: Beijing.posix)
        guard UserDefaults.standard.string(forKey: key) != day else { return false }
        UserDefaults.standard.set(day, forKey: key)
        return true
    }
}
