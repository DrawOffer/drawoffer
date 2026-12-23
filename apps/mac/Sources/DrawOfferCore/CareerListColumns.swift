import Foundation

/// 岗位看板「列表」各列的宽度。宽窗口照 Web `.career-application-table` 等分；窗口窄时分类、进度和两个日期只留够用的宽度，
/// 省出来的先给「公司 / 岗位」，再给「最近安排」。
public enum CareerListColumns {
    /// 依次是：公司 / 岗位、求职分类（分组时没有）、当前进度、最近安排、投递日期、更新时间
    public static func widths(total: CGFloat, showCategory: Bool) -> [CGFloat] {
        let share = total / (showCategory ? 6 : 5)
        func small(_ need: CGFloat) -> CGFloat { min(share, need + max(0, share - 132) * 1.65) }
        let category = showCategory ? [small(84)] : []
        let progress = small(108), day = small(84)
        let rest = total - category.reduce(0, +) - progress - day * 2
        let arrangement = max(share, rest * 0.4)
        return [rest - arrangement] + category + [progress, arrangement, day, day]
    }
}
