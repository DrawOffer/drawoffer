import Foundation

/// 无损承载任意 JSON。用于原生层不需要理解、只需透传的契约字段（简历正文、模板定义、布局方案）。
public enum JSONValue: Codable, Equatable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// 解析一段 JSON 正文。收到的响应都走这里：比 `JSONDecoder` 逐个类型试快一倍以上，结果相同。
    public init(data: Data) throws {
        self.init(foundation: try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed))
    }

    /// 从 `JSONSerialization` 或网页消息的对象转换。
    private init(foundation value: Any) {
        switch value {
        case var text as String:
            text.makeContiguousUTF8()  // 转成 Swift 原生字符串，后面比较、哈希才快
            self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { self = .bool(number.boolValue) }
            // 位数多的小数会给 NSDecimalNumber，它直接转 Double 末位可能差一点，按文字转才与 JSONDecoder 一致。
            else { self = .number(number is NSDecimalNumber ? Double(number.stringValue) ?? number.doubleValue : number.doubleValue) }
        case let items as [Any]: self = .array(items.map(JSONValue.init(foundation:)))
        case let fields as [String: Any]:
            var object: [String: JSONValue] = [:]
            object.reserveCapacity(fields.count)
            for (key, value) in fields { var key = key; key.makeContiguousUTF8(); object[key] = JSONValue(foundation: value) }
            self = .object(object)
        default: self = .null
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let object) = self { return object[key] }
        return nil
    }

    public var numberValue: Double? { if case .number(let value) = self { return value }; return nil }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}
