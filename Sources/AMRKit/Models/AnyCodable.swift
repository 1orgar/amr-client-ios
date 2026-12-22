import CoreFoundation
import Foundation

/// Type-erased `Codable`, `Sendable`, `Equatable` JSON container matching AMRMac payloads.
public enum AnyCodable: Codable, Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case dictionary([String: AnyCodable])
    case array([AnyCodable])
    case null

    public init(_ value: Any?) {
        guard let value, !(value is NSNull) else {
            self = .null
            return
        }
        if let codable = value as? AnyCodable {
            self = codable
        } else if let string = value as? String {
            self = .string(string)
        } else if let num = value as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
            self = .bool(num.boolValue)
        } else if let bool = value as? Bool {
            self = .bool(bool)
        } else if let int = value as? Int {
            self = .int(int)
        } else if let double = value as? Double {
            self = .double(double.isFinite ? double : 0.0)
        } else if let float = value as? Float {
            self = .double(float.isFinite ? Double(float) : 0.0)
        } else if let dict = value as? [String: Any] {
            var converted: [String: AnyCodable] = [:]
            converted.reserveCapacity(dict.count)
            for (k, v) in dict {
                converted[k] = AnyCodable(v)
            }
            self = .dictionary(converted)
        } else if let array = value as? [Any] {
            self = .array(array.map { AnyCodable($0) })
        } else {
            self = .string(String(describing: value))
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double.isFinite ? double : 0.0)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([AnyCodable].self) {
            self = .array(array)
        } else if let dict = try? container.decode([String: AnyCodable].self) {
            self = .dictionary(dict)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "AnyCodable value cannot be decoded"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d.isFinite ? d : 0.0)
        case .bool(let b): try container.encode(b)
        case .dictionary(let d): try container.encode(d)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d):
            guard d.isFinite, d >= Double(Int.min), d < Double(Int.max) else { return nil }
            return Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        default: return nil
        }
    }

    public var dictionaryValue: [String: AnyCodable]? {
        if case .dictionary(let d) = self { return d }
        return nil
    }

    public var arrayValue: [AnyCodable]? {
        if case .array(let a) = self { return a }
        return nil
    }
}
