import URI

public struct HTTPQuery:
    Sendable,
    Equatable,
    Hashable,
    CustomStringConvertible
{
    public let raw: String

    public init(
        raw: String
    ) {
        self.raw = raw
    }

    public var description: String {
        raw
    }
}

public extension HTTPQuery {
    /// The query as RFC 3986 grammar reads it. Requests keep the wire text, which
    /// may hold characters browsers send unencoded (`|`, `[`, `{`); those throw here.
    var uri: URI.Query {
        get throws(URIError) {
            try URI.Query(
                raw
            )
        }
    }
}
