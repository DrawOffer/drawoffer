import Foundation
import Testing
@testable import DrawOfferCore

/// 手写的时间解析与 JSON 转换要和系统的结果一字不差。
@Suite struct FastParsingTests {
    private static func system(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private static func same(_ left: Date?, _ right: Date?) -> Bool {
        switch (left, right) {
        case (nil, nil): true
        case (let left?, let right?): abs(left.timeIntervalSince(right)) < 0.000_5
        default: false
        }
    }

    @Test func 时间解析与系统一致() {
        var texts = ["", "2026", "2026-11-01", "2026-11-01T02:00:00", "2026-11-01 02:00:00Z", "2026-11-01T02:00Z", "2026-11-01T02:00:00.Z",
                     "2026-11-01T02:00:00Zx", "2026-11-01T24:00:00Z", "2026-02-30T02:00:00Z", "2024-02-29T23:59:59Z", "1900-02-28T00:00:00Z",
                     "2026-11-01T02:00:00+0800", "2026-11-01T02:00:00+08:00", "2026-11-01T02:00:00-03:30", "2026-11-01T02:00:00+08", "二〇二六年十一月一日", "0001-01-01T00:00:00Z"]
        for index in 0..<2_000 {
            let day = Date(timeIntervalSince1970: Double(index) * 2_345_678 - 2_000_000_000)
            let base = String(ISO8601DateFormatter().string(from: day).dropLast())
            texts.append(base + ["Z", ".1Z", ".12Z", ".123Z", ".123456Z", ".999999Z", "+08:00", ".227684+0800", "-05:30"][index % 9])
        }
        for text in texts { #expect(Self.same(ISOTime.parse(text), Self.system(text)), "\(text)") }
    }

    @Test func 不带时区时按指定时区读() {
        for zone in ["Asia/Shanghai", "America/New_York", "UTC", "Asia/Kolkata"].compactMap(TimeZone.init(identifier:)) {
            let reference = DateFormatter()
            reference.calendar = Beijing.calendar; reference.locale = Beijing.posix; reference.timeZone = zone
            for index in 0..<400 {
                let base = String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: 1_760_000_000 + Double(index) * 97_531)).dropLast())
                reference.dateFormat = index % 2 == 0 ? "yyyy-MM-dd'T'HH:mm:ss" : "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
                let text = index % 2 == 0 ? base : base + ".227684"
                #expect(Self.same(ISOTime.parse(text, zoneless: zone), reference.date(from: text)), "\(zone.identifier) \(text)")
            }
            #expect(ISOTime.parse("2026-10-31T06:28:41Z", zoneless: zone) == Self.system("2026-10-31T06:28:41Z"))
            #expect(ISOTime.parse("2026-10-31", zoneless: zone) == nil)
        }
    }

    @Test func 解析JSON与系统解码器一致() throws {
        let texts = [#"{"a":[1,-2,0.1,1.10,3.14159265358979,123456789.123456789,1e21,true,false,null,"",{"b":{}}],"中文":"换\n行 \ud83d\ude00"}"#,
                     "12", "\"x\"", "true", "null", "[]", "[0,1,1.0]", "{\"n\":9007199254740993}"]
        for text in texts {
            let data = Data(text.utf8)
            #expect(try JSONValue(data: data) == JSONDecoder().decode(JSONValue.self, from: data), "\(text)")
        }
        for index in 0..<3_000 {
            let text = String(format: "%.\(index % 12)f", Double(index) * 0.731_234_567 - 900)
            #expect(try JSONValue(data: Data(text.utf8)) == .number(Double(text)!), "\(text)")
        }
        for text in ["", " ", "{", "[1] x", "{'a':1}", "NaN"] { #expect(throws: (any Error).self) { try JSONValue(data: Data(text.utf8)) } }
    }

    @Test func 简历列表直接取值与解码器一致() throws {
        let text = #"[{"id":"1","title":"示例","source_type":"blank","lock_version":3,"created_at":"2026-10-01T00:00:00","updated_at":"2026-10-02T00:00:00","preview":{"data":{"a":1},"style":{},"layout_plan":null}},{"id":"2","title":"","source_type":"upload","lock_version":1,"created_at":"","updated_at":"","preview":null}]"#
        let data = Data(text.utf8)
        #expect(try ResumeSummary.list(JSONValue(data: data)) == JSONDecoder().decode([ResumeSummary].self, from: data))
        #expect(throws: (any Error).self) { try ResumeSummary.list(.array([.object(["id": .string("1")])])) }
        #expect(throws: (any Error).self) { try ResumeSummary.list(nil) }
    }
}
