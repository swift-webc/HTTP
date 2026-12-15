import URI

public struct HTTPPath:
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

public extension HTTPPath {
    /// The path as RFC 3986 grammar reads it. Requests keep the wire text, which
    /// may hold characters browsers send unencoded (`|`, `[`, `{`); those throw here.
    var uri: URI.Path {
        get throws(URIError) {
            try URI.Path(
                raw
            )
        }
    }
}
