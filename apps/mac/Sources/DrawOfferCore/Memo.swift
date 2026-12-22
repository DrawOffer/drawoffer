import Foundation

/// 按文字记住算好的结果：同一段内容在界面反复重画时只算一次。内存紧张时系统会自动清掉。
public final class Memo<Value>: @unchecked Sendable {
    private final class Box { let value: Value; init(_ value: Value) { self.value = value } }
    private let cache = NSCache<NSString, Box>()

    public init(limit: Int) { cache.countLimit = limit }

    public func callAsFunction(_ key: String, _ make: () -> Value) -> Value {
        if let hit = cache.object(forKey: key as NSString) { return hit.value }
        let value = make()
        cache.setObject(Box(value), forKey: key as NSString)
        return value
    }
}
