import Foundation

/// Swift 6 Sendable JSON value representation for JSON-RPC 2.0 payloads.
public enum JSONValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int64.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let b):
            try container.encode(b)
        case .int(let i):
            try container.encode(i)
        case .double(let d):
            try container.encode(d)
        case .string(let s):
            try container.encode(s)
        case .array(let arr):
            try container.encode(arr)
        case .object(let obj):
            try container.encode(obj)
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var int64Value: Int64? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int64(d)
        case .string(let s): return Int64(s)
        default: return nil
        }
    }

    public var intValue: Int? {
        int64Value.map(Int.init)
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s):
            switch s.lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        default: return nil
        }
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let arr) = self { return arr }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let obj) = self { return obj }
        return nil
    }

    public subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }

    /// High-speed zero-throw conversion from `JSONSerialization` Foundation objects,
    /// avoiding repeated `DecodingError` throws in `JSONValue.init(from:)`.
    public static func fromFoundation(_ raw: Any) -> JSONValue {
        switch raw {
        case is NSNull:
            return .null
        case let s as String:
            return .string(s)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return .bool(n.boolValue)
            }
            let objCType = n.objCType.pointee
            if objCType == 0x64 || objCType == 0x66 { // 'd' or 'f'
                return .double(n.doubleValue)
            }
            return .int(n.int64Value)
        case let arr as [Any]:
            return .array(arr.map(fromFoundation))
        case let dict as [String: Any]:
            var out: [String: JSONValue] = Dictionary(minimumCapacity: dict.count)
            for (k, v) in dict {
                out[k] = fromFoundation(v)
            }
            return .object(out)
        default:
            return .null
        }
    }

    public func toFoundation() -> Any {
        switch self {
        case .null:
            return NSNull()
        case .bool(let b):
            return b
        case .int(let i):
            return NSNumber(value: i)
        case .double(let d):
            return NSNumber(value: d)
        case .string(let s):
            return s
        case .array(let arr):
            return arr.map { $0.toFoundation() }
        case .object(let obj):
            var out: [String: Any] = Dictionary(minimumCapacity: obj.count)
            for (k, v) in obj {
                out[k] = v.toFoundation()
            }
            return out
        }
    }
}
