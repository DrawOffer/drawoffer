import Foundation

/// 只练指定的几处（首页、复盘里开的专项练习，`practice_focus.mode == "single"`）的那一场：不出整场结论，复盘走专项练习的版式。
public enum MockPracticeResult {
    public static func isPractice(_ detail: JSONValue) -> Bool { detail["practice_focus"]?["mode"]?.stringValue == "single" }

    /// 标题下面一行：练这 3 处 · 11-20 · 3 题 · 14 分钟
    public static func meta(count: Int, day: String, minutes: Int?) -> String {
        [count == 1 ? "练这一处" : "练这 \(count) 处", day, "\(count) 题", minutes.map { "\($0) 分钟" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
