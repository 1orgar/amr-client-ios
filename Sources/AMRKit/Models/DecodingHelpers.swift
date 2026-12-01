import Foundation

extension KeyedDecodingContainer {
    /// Decodes a JSON String, numeric value (Int/Double timestamp), or Bool into a String if present and non-null.
    func decodeFlexibleStringIfPresent(forKey key: Key) -> String? {
        if let stringVal = try? decodeIfPresent(String.self, forKey: key) {
            return stringVal
        }
        if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
            return String(intVal)
        }
        if let doubleVal = try? decodeIfPresent(Double.self, forKey: key), doubleVal.isFinite {
            return String(doubleVal)
        }
        if let boolVal = try? decodeIfPresent(Bool.self, forKey: key) {
            return boolVal ? "true" : "false"
        }
        return nil
    }

    /// Decodes a JSON Bool, 0/1 Int, or `"true"`/`"false"` String if present and non-null.
    func decodeFlexibleBoolIfPresent(forKey key: Key) -> Bool? {
        if let boolVal = try? decodeIfPresent(Bool.self, forKey: key) {
            return boolVal
        }
        if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
            return intVal != 0
        }
        if let stringVal = try? decodeIfPresent(String.self, forKey: key) {
            switch stringVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes":
                return true
            case "false", "0", "no":
                return false
            default:
                return nil
            }
        }
        return nil
    }

    /// Decodes a JSON Int, rounded finite Double, or numeric String if present and non-null.
    func decodeFlexibleIntIfPresent(forKey key: Key) -> Int? {
        if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
            return intVal
        }
        if let doubleVal = try? decodeIfPresent(Double.self, forKey: key), doubleVal.isFinite {
            return Int(doubleVal.rounded())
        }
        if let stringVal = try? decodeIfPresent(String.self, forKey: key) {
            let trimmed = stringVal.trimmingCharacters(in: .whitespacesAndNewlines)
            if let exact = Int(trimmed) {
                return exact
            }
            if let parsedDouble = Double(trimmed), parsedDouble.isFinite {
                return Int(parsedDouble.rounded())
            }
        }
        return nil
    }

    /// Decodes a JSON Double, Int, or numeric String into a finite Double if present and non-null.
    func decodeFlexibleDoubleIfPresent(forKey key: Key) -> Double? {
        if let doubleVal = try? decodeIfPresent(Double.self, forKey: key) {
            return doubleVal.isFinite ? doubleVal : nil
        }
        if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
            return Double(intVal)
        }
        if let stringVal = try? decodeIfPresent(String.self, forKey: key),
           let parsed = Double(stringVal.trimmingCharacters(in: .whitespacesAndNewlines)),
           parsed.isFinite {
            return parsed
        }
        return nil
    }

    /// Decodes either a 0...255 byte integer or a normalized 0.0...1.0 float (as sent by AMRMac WLED).
    func decodeByteLevelIfPresent(forKey key: Key) -> Int? {
        if let intVal = try? decodeIfPresent(Int.self, forKey: key) {
            return min(255, max(0, intVal))
        }
        if let doubleVal = try? decodeIfPresent(Double.self, forKey: key), doubleVal.isFinite {
            let scaled = (0.0...1.0).contains(doubleVal) ? doubleVal * 255.0 : doubleVal
            return min(255, max(0, Int(scaled.rounded())))
        }
        if let stringVal = try? decodeIfPresent(String.self, forKey: key),
           let parsed = Double(stringVal.trimmingCharacters(in: .whitespacesAndNewlines)),
           parsed.isFinite {
            let scaled = (0.0...1.0).contains(parsed) ? parsed * 255.0 : parsed
            return min(255, max(0, Int(scaled.rounded())))
        }
        return nil
    }
}
