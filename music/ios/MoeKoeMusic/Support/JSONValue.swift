import Foundation

enum JSONValue {
    static func dictionary(_ any: Any?) -> [String: Any] {
        any as? [String: Any] ?? [:]
    }

    static func array(_ any: Any?) -> [Any] {
        any as? [Any] ?? []
    }

    static func string(_ any: Any?) -> String {
        switch any {
        case let value as String:
            return value
        case let value as NSNumber:
            return value.stringValue
        case let value as Int:
            return String(value)
        default:
            return ""
        }
    }

    static func int(_ any: Any?) -> Int {
        switch any {
        case let value as Int:
            return value
        case let value as NSNumber:
            return value.intValue
        case let value as String:
            return Int(value) ?? 0
        default:
            return 0
        }
    }

    static func double(_ any: Any?) -> Double {
        switch any {
        case let value as Double:
            return value
        case let value as NSNumber:
            return value.doubleValue
        case let value as String:
            return Double(value) ?? 0
        default:
            return 0
        }
    }

    static func firstString(_ dict: [String: Any], keys: [String]) -> String {
        for key in keys {
            let value = string(dict[key])
            if !value.isEmpty { return value }
        }
        return ""
    }
}

enum CoverURL {
    static func make(_ raw: String, size: Int = 480) -> String {
        guard !raw.isEmpty else { return "" }
        return raw
            .replacingOccurrences(of: "{size}", with: String(size))
            .replacingOccurrences(of: "http://", with: "https://")
    }
}
