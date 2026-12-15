import Primitives
import URI

/// The query of a request target as received, without its `?`: visible ASCII
/// (`%x21-7E`) without `#`; may be empty (`/a?`). Tolerant of characters
/// browsers send unencoded (`| ^ [ ] { }`); `uri` reads it by RFC 3986 grammar.
public struct HTTPQuery:
    CodableInvariant,
    Sendable,
    Hashable,
    CustomStringConvertible
{
    public typealias Raw = String

    public let raw: String

    public init(
        _ raw: String
    ) throws(HTTPValidationError) {
        guard raw.utf8.allSatisfy(
            Self.isQueryByte
        ) else {
            throw .invalidRequestTarget(
                "?" + raw
            )
        }

        self.raw = raw
    }

    init(
        unchecked raw: String
    ) {
        self.raw = raw
    }

    public var description: String {
        raw
    }

    static func isQueryByte(
        _ byte: UInt8
    ) -> Bool {
        (0x21...0x7E).contains(byte)
            && byte != UInt8(ascii: "#")
    }
}

public extension HTTPQuery {
    /// The query as RFC 3986 grammar reads it; throws on characters the wire
    /// form tolerates (`|`, `[`, `{`).
    var uri: URI.Query {
        get throws(URIError) {
            try URI.Query(
                raw
            )
        }
    }
}
