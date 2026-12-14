import Foundation
// import Structures
import Primitives
// import plate

/// Pkl source text for values that come from data: a string literal that cannot be
/// closed, extended or interpolated, and keys that are either plain identifiers or
/// quoted entry keys.
public enum PKLText {
    private static let keywords: Set<String> = [
        "abstract", "amends", "as", "case", "class", "const", "delete", "else", "extends",
        "external", "false", "fixed", "for", "function", "hidden", "if", "import", "import*",
        "in", "is", "let", "local", "module", "new", "nothing", "null", "open", "out",
        "outer", "override", "protected", "read", "read?", "read*", "record", "super",
        "switch", "this", "throw", "trace", "true", "typealias", "unknown", "vararg",
        "when",
    ]

    /// `s` as a Pkl string literal. Backslash is escaped first, so `\(` can never open an
    /// interpolation; quotes, line breaks and every other control or separator
    /// character are escaped, so the literal stays on one line.
    public static func quoted(
        _ s: String
    ) -> String {
        var out = "\""
        out.reserveCapacity(s.utf8.count + 2)

        for scalar in s.unicodeScalars {
            switch scalar {
            case "\\":
                out += "\\\\"
            case "\"":
                out += "\\\""
            case "\n":
                out += "\\n"
            case "\r":
                out += "\\r"
            case "\t":
                out += "\\t"
            default:
                let v = scalar.value
                if v < 0x20 || (0x7F...0x9F).contains(v) || v == 0x2028 || v == 0x2029 {
                    out += "\\u{\(String(v, radix: 16, uppercase: true))}"
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }

        out += "\""
        return out
    }

    /// `key` as written before ` = `: bare when it is a plain ASCII identifier and not
    /// a keyword, otherwise the entry form `["key"]`.
    public static func key(
        _ key: String
    ) -> String {
        isIdentifier(key) ? key : "[\(quoted(key))]"
    }

    public static func isIdentifier(
        _ key: String
    ) -> Bool {
        guard let first = key.utf8.first, !keywords.contains(key) else {
            return false
        }

        func letter(_ b: UInt8) -> Bool {
            (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F || b == 0x24
        }

        return letter(first) && key.utf8.allSatisfy { letter($0) || ($0 >= 0x30 && $0 <= 0x39) }
    }
}

internal func renderJSONValueAsPKL(_ value: JSONValue, indent: Int = 0, indent_size: Int = 4) -> String {
    let indentStr = String(repeating: " ", count: indent * indent_size)
    
    switch value {
    case .null:
        return "null"
    case .bool(let b):
        return b ? "true" : "false"
    case .int(let i):
        return String(i)
    case .double(let d):
        if d.isNaN {
            return "NaN"
        }
        if d.isInfinite {
            return d < 0 ? "-Infinity" : "Infinity"
        }
        return String(d)
    case .string(let s):
        return PKLText.quoted(s)
    case .array(let arr):
        if arr.isEmpty {
            return "[]"
        }
        let childIndent = indent + 1
        let childIndentStr = String(repeating: " ", count: childIndent * indent_size)
        let items = arr.map { childIndentStr + renderJSONValueAsPKL($0, indent: childIndent) }
            .joined(separator: "\n")
        return "[\n\(items)\n\(indentStr)]"
    case .object(let obj):
        if obj.isEmpty {
            return "{}"
        }
        let childIndent = indent + 1
        let childIndentStr = String(repeating: " ", count: childIndent * indent_size)
        let items = obj.sorted { $0.key < $1.key }
            .map { key, val in
                let renderedVal = renderJSONValueAsPKL(val, indent: childIndent)
                return "\(childIndentStr)\(PKLText.key(key)) = \(renderedVal)"
            }
            .joined(separator: "\n")
        return "{\n\(items)\n\(indentStr)}"
    }
}

public extension HTTPResponse {
    /// Create a PKL response from a string
    static func pkl(
        _ content: String,
        status: HTTPStatus = .ok,
        headers: [String: String] = [:]
    ) -> HTTPResponse {
        var h = HTTPHeaders(
            headers
        )

        h.contentType = "text/pkl; charset=utf-8"
        return HTTPResponse(status: status, headers: h, body: content)
    }
    
    /// Create a PKL response from a JSONValue (render as PKL structure)
    static func pkl(
        _ value: JSONValue,
        status: HTTPStatus = .ok,
        headers: [String: String] = [:]
    ) throws -> HTTPResponse {
        let pklString = renderJSONValueAsPKL(value)
        var h = HTTPHeaders(
            headers
        )

        h.contentType = "text/pkl; charset=utf-8"
        return HTTPResponse(status: status, headers: h, body: pklString)
    }
    
    /// Create a PKL response from a dictionary structure
    static func pkl(
        _ object: [String: JSONValue],
        status: HTTPStatus = .ok,
        headers: [String: String] = [:]
    ) throws -> HTTPResponse {
        let pklString = renderJSONValueAsPKL(.object(object))
        var h = HTTPHeaders(
            headers
        )

        h.contentType = "text/pkl; charset=utf-8"
        return HTTPResponse(status: status, headers: h, body: pklString)
    }
    
    /// Create a PKL response from an array of JSONValue
    static func pkl(
        _ array: [JSONValue],
        status: HTTPStatus = .ok,
        headers: [String: String] = [:]
    ) throws -> HTTPResponse {
        let pklString = renderJSONValueAsPKL(.array(array))
        var h = HTTPHeaders(
            headers
        )

        h.contentType = "text/pkl; charset=utf-8"
        return HTTPResponse(status: status, headers: h, body: pklString)
    }
}
