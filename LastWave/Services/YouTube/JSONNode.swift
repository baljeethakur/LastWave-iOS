import Foundation

/// Read-only walk over an untyped answer. Missing pieces give empty nodes instead of errors.
/// Unchecked, since the compiler can't see that parsed JSON never changes.
struct JSONNode: @unchecked Sendable {
    private let raw: Any?

    init(_ data: Data) { raw = try? JSONSerialization.jsonObject(with: data) }
    private init(raw: Any?) { self.raw = raw }

    subscript(_ path: String...) -> JSONNode {
        path.reduce(self) { JSONNode(raw: ($0.raw as? NSDictionary)?[$1]) }
    }

    var exists: Bool { raw != nil && !(raw is NSNull) }
    var array: [JSONNode] { (raw as? NSArray)?.map { JSONNode(raw: $0) } ?? [] }
    var string: String? { raw as? String ?? (raw as? NSNumber)?.stringValue }
    var double: Double? { (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap(Double.init) }
    var int: Int? { double.flatMap { Int(exactly: $0) } }
    var bool: Bool { (raw as? NSNumber)?.boolValue ?? false }

    /// The object's own text values.
    var strings: [String: String] {
        guard let object = raw as? NSDictionary else { return [:] }
        return object.reduce(into: [:]) { result, entry in
            if let name = entry.key as? String, let value = entry.value as? String { result[name] = value }
        }
    }

    /// YouTube answered as if nobody were signed in: an auth error, or `logged_in` tracking saying 0.
    var isLoggedOut: Bool {
        let code = self["error", "code"].int, status = self["error", "status"].string ?? ""
        if code == 401 || code == 403 || ["UNAUTHENTICATED", "PERMISSION_DENIED"].contains(status.uppercased()) { return true }
        let marks = self["responseContext", "serviceTrackingParams"].all("params").flatMap(\.array)
        return marks.contains { $0["key"].string == "logged_in" && $0["value"].string == "0" }
    }

    /// Every value stored under `key`, at any depth. Only values that share a list keep their order.
    func all(_ key: String) -> [JSONNode] {
        if let list = raw as? NSArray { return list.flatMap { JSONNode(raw: $0).all(key) } }
        guard let object = raw as? NSDictionary else { return [] }
        return object.flatMap { name, value in
            let node = JSONNode(raw: value)
            return (name as? String == key ? [node] : []) + node.all(key)
        }
    }
}
