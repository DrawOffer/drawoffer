import Foundation

/// 投递详情标题里的时间（Web `progress/spokenTime.ts`）：按说话的方式写——后天下午两点、明晚八点、下周二上午十点半。
public enum SpokenTime {
    private static let digits = Array("零一二三四五六七八九").map(String.init)

    static func numeral(_ value: Int) -> String {
        if value < 10 { return digits[value] }
        let tens = value / 10
        return (tens > 1 ? digits[tens] : "") + "十" + (value % 10 > 0 ? digits[value % 10] : "")
    }

    static func hourWords(_ hours: Int, _ minutes: Int) -> String {
        let hour = hours % 12 == 0 ? 12 : hours % 12
        let name = hour == 2 ? "两" : numeral(hour)
        if minutes == 0 { return name + "点" }
        if minutes == 30 { return name + "点半" }
        return name + (minutes < 10 ? "点零" : "点") + numeral(minutes) + "分"
    }

    static func period(_ hours: Int) -> String {
        switch hours {
        case ..<6: "凌晨"
        case ..<9: "早上"
        case ..<12: "上午"
        case ..<13: "中午"
        case ..<18: "下午"
        default: "晚上"
        }
    }

    private static func parts(_ value: Date) -> DateComponents { Beijing.calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: value) }
    /// 周一是 0。
    private static func weekday(_ value: Date) -> Int { ((parts(value).weekday ?? 1) + 5) % 7 }

    public static func dayDistance(_ value: Date, _ now: Date) -> Int { CareerFormat.days(from: now, to: value, calendar: Beijing.calendar) }

    /// 12 月 25 日；`year` 时前面写年份。
    public static func dateText(_ value: Date, year: Bool = false) -> String {
        let p = parts(value)
        return (year ? "\(p.year ?? 0) 年 " : "") + "\(p.month ?? 0) 月 \(p.day ?? 0) 日"
    }

    /// 今天、明天、后天、周五、下周二；一周以外写日期。
    static func dayWords(_ value: Date, _ now: Date) -> String {
        let distance = dayDistance(value, now)
        switch distance {
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        default: break
        }
        let name = ["一", "二", "三", "四", "五", "六", "日"][weekday(value)]
        if distance > 2 && weekday(now) + distance < 7 { return "周" + name }
        if distance > 2 && distance < 7 { return "下周" + name }
        return dateText(value)
    }

    public static func time(_ value: Date, now: Date) -> String {
        let p = parts(value), day = dayWords(value, now), part = period(p.hour ?? 0), when = hourWords(p.hour ?? 0, p.minute ?? 0)
        if part == "晚上" && day == "今天" { return "今晚" + when }
        if part == "晚上" && day == "明天" { return "明晚" + when }
        return day + part + when
    }

    /// 截止时间：零点整和 23:59 都说成当天晚上十二点。
    public static func deadline(_ value: Date, now: Date) -> String {
        let clock = CareerDeckFormat.clock(value), midnight = clock == "00:00"
        guard midnight || clock == "23:59" else { return time(value, now: now) }
        let words = dayWords(midnight ? value.addingTimeInterval(-1) : value, now)
        if words == "今天" { return "今晚十二点" }
        if words == "明天" { return "明晚十二点" }
        return words + "晚上十二点"
    }

    /// 12 月 25 日 周五
    public static func dateWithWeekday(_ value: Date) -> String { dateText(value) + " " + CareerDeckFormat.weekday(value) }

    /// 副行里的起止时间：同一天只写一次日期。
    public static func range(_ start: Date, _ end: Date, openWindow: Bool) -> String {
        let midnight = CareerDeckFormat.clock(end) == "00:00"
        let day = midnight ? end.addingTimeInterval(-1) : end, time = midnight ? "24:00" : CareerDeckFormat.clock(end)
        if !openWindow, Beijing.calendar.isDate(start, inSameDayAs: day) { return "\(dateWithWeekday(start)) \(CareerDeckFormat.clock(start)) – \(time)" }
        return "\(dateText(start)) \(CareerDeckFormat.clock(start)) – \(dateText(day)) \(time)"
    }
}
