import Foundation

/// 一个带类型的接口：方法、路径、参数和返回的模型写在一处，界面里只写 `try await session.api.send(JobPoolAPI.summary())`。
/// 新接口一律在 `API/Endpoints/` 下按模块加一个静态方法，不在界面里拼路径、按字符串取字段。
public struct Endpoint<Response: Sendable>: Sendable {
    public let method: String
    public let path: String
    public let query: [String: String]
    public let body: JSONValue?
    let decode: @Sendable (JSONValue) throws -> Response

    init(_ method: String, _ path: String, query: [String: String?] = [:], body: [String: JSONValue?]? = nil, idempotencyKey: String? = nil,
         decode: @escaping @Sendable (JSONValue) throws -> Response) {
        self.method = method; self.path = path
        self.query = query.compactMapValues { $0?.isEmpty == true ? nil : $0 }
        var fields = body?.compactMapValues { $0 }
        if let idempotencyKey { fields = (fields ?? [:]).merging([Self.idempotencyField: .string(idempotencyKey)]) { $1 } }
        self.body = fields.map(JSONValue.object)
        self.decode = decode
    }

    /// 请求体里的这个字段由传输层取出来放进 `Idempotency-Key` 请求头，不会发给后端。
    static var idempotencyField: String { "__idempotency_key" }
}

extension Endpoint where Response: Decodable {
    init(_ method: String, _ path: String, query: [String: String?] = [:], body: [String: JSONValue?]? = nil, idempotencyKey: String? = nil) {
        self.init(method, path, query: query, body: body, idempotencyKey: idempotencyKey) { try $0.decoded(Response.self) }
    }
}

extension Endpoint where Response == Void {
    init(_ method: String, _ path: String, query: [String: String?] = [:], body: [String: JSONValue?]? = nil) {
        self.init(method, path, query: query, body: body) { _ in }
    }
}

extension APIClient {
    /// 发一个带类型的接口。缓存、续期、401 处理与 `careerRequest` 相同；返回的内容对不上模型时抛 `invalidResponse`。
    public func send<Response>(_ endpoint: Endpoint<Response>) async throws -> Response {
        let value = try await careerRequest(path: endpoint.path, method: endpoint.method, query: endpoint.query, body: endpoint.body)
        do { return try endpoint.decode(value) } catch { throw APIError.invalidResponse }
    }
}

extension JSONValue {
    /// 按模型解码，字段名从 `snake_case` 转成 `camelCase`；后端多出来的字段忽略。
    public func decoded<T: Decodable>(_ type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: JSONEncoder().encode(self))
    }
}

/// 后端的枚举字段：后端以后加了新取值时落到 `unknown`，不会让整个响应解码失败。
public protocol OpenEnum: RawRepresentable, Decodable, Sendable, Equatable where RawValue == String {
    static var unknown: Self { get }
}

extension OpenEnum {
    public init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

/// 查询参数：真值才带上，假值与后端默认一致就省掉。
func flag(_ value: Bool) -> String? { value ? "true" : nil }
