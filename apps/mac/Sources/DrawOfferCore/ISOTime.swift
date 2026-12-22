import Foundation

/// 后端时间文字（ISO 8601）的统一解析。
///
/// 系统的 `ISO8601DateFormatter` 新建一次约 0.3 毫秒，看板、日程这类页面排序和画卡片时一屏要解析上千次，
/// 所以后端实际会给的写法（`2026-11-01T02:00:00[.小数](Z|±HH:MM|±HHMM)`）直接按位算；
/// 其余写法仍交给系统解析器，结果与原来一致。需要解析时间的地方都用这里，不要自己新建解析器。
public enum ISOTime {
    /// 带时区的时间；不带时区或不是时间时返回 nil。小数部分只取到毫秒，与系统解析器相同。
    public static func parse(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        var copy = text
        if let hit = copy.withUTF8(fast) { return hit.zoned ? hit.date : nil }
        return Formatters.shared.iso(text)
    }

    /// 同上，不带时区时按 `zone` 的当地时间读。
    public static func parse(_ text: String, zoneless zone: TimeZone) -> Date? {
        guard !text.isEmpty else { return nil }
        var copy = text
        if let hit = copy.withUTF8(fast) {
            if hit.zoned { return hit.date }
            let before = zone.secondsFromGMT(for: hit.date.addingTimeInterval(-86_400)), after = zone.secondsFromGMT(for: hit.date.addingTimeInterval(86_400))
            // 前后一天时差不同说明挨着夏令时切换，交给系统判断。
            if before == after { return hit.date.addingTimeInterval(-Double(after)) }
        } else if let date = Formatters.shared.iso(text) { return date }
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss"] {
            if let date = Formatters.shared.date(text, pattern, locale: Beijing.posix, timeZone: zone) { return date }
        }
        return nil
    }

    /// `zoned` 为假时 `date` 是把钟面时间当成 UTC 的结果。
    private static func fast(_ bytes: UnsafeBufferPointer<UInt8>) -> (date: Date, zoned: Bool)? {
        let count = bytes.count
        guard count >= 19 else { return nil }
        func number(_ from: Int, _ length: Int) -> Int? {
            guard from + length <= count else { return nil }
            var value = 0
            for index in from..<from + length {
                let digit = bytes[index] &- 48
                guard digit < 10 else { return nil }
                value = value * 10 + Int(digit)
            }
            return value
        }
        guard bytes[4] == 45, bytes[7] == 45, bytes[10] == 84, bytes[13] == 58, bytes[16] == 58, // - - T : :
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              year >= 1600, (1...12).contains(month), day >= 1, day <= days(in: month, of: year), hour < 24, minute < 60, second < 60 else { return nil }
        var index = 19, milliseconds = 0
        if index < count, bytes[index] == 46 { // .
            index += 1
            var digits = 0
            while index < count, bytes[index] &- 48 < 10 {
                if digits < 3 { milliseconds = milliseconds * 10 + Int(bytes[index] &- 48) }
                digits += 1; index += 1
            }
            guard digits > 0 else { return nil }
            for _ in min(digits, 3)..<3 { milliseconds *= 10 }
        }
        var offset = 0
        if index < count { switch bytes[index] {
        case 90: guard index + 1 == count else { return nil } // Z
        case 43, 45: // + -
            let colon = index + 3 < count && bytes[index + 3] == 58
            guard count == index + (colon ? 6 : 5), let hours = number(index + 1, 2), let minutes = number(index + (colon ? 4 : 3), 2),
                  hours < 24, minutes < 60 else { return nil }
            offset = (hours * 60 + minutes) * (bytes[index] == 43 ? 60 : -60)
        default: return nil
        } }
        let seconds = daysSince1970(year, month, day) * 86_400 + hour * 3600 + minute * 60 + second - offset
        return (Date(timeIntervalSince1970: Double(seconds) + Double(milliseconds) / 1000), index < count)
    }

    private static func days(in month: Int, of year: Int) -> Int {
        if month == 2 { return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28 }
        return [4, 6, 9, 11].contains(month) ? 30 : 31
    }

    /// 公历日期到 1970-01-01 的天数（Howard Hinnant 的 days_from_civil）。
    private static func daysSince1970(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400, yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }
}

/// 复用的日期格式器：新建和设置格式都很慢，按“格式 + 语言 + 时区”各留一个，加锁使用。
final class Formatters: @unchecked Sendable {
    static let shared = Formatters()
    private let lock = NSLock()
    private var cache: [String: DateFormatter] = [:]
    private let fractional: ISO8601DateFormatter
    private let plain = ISO8601DateFormatter()

    private init() {
        fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func iso(_ text: String) -> Date? { lock.withLock { fractional.date(from: text) ?? plain.date(from: text) } }

    func string(_ date: Date, _ pattern: String, locale: Locale, timeZone: TimeZone) -> String {
        lock.withLock { formatter(pattern, locale, timeZone).string(from: date) }
    }

    func date(_ text: String, _ pattern: String, locale: Locale, timeZone: TimeZone) -> Date? {
        lock.withLock { formatter(pattern, locale, timeZone).date(from: text) }
    }

    private func formatter(_ pattern: String, _ locale: Locale, _ timeZone: TimeZone) -> DateFormatter {
        let key = pattern + "|" + locale.identifier + "|" + timeZone.identifier
        if let hit = cache[key] { return hit }
        let made = Beijing.formatter(pattern, locale: locale)
        made.timeZone = timeZone
        cache[key] = made
        return made
    }
}
