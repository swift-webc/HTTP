import Primitives
import URI

/// A request target (RFC 9112 §3.2), parsed into its form and parts.
///
/// Parsing is syntactic: which form a method may use, and which schemes or
/// authorities are acceptable, is decided by `HTTPRequest.Validator`;
/// `HTTPRequestTargetPolicy` adds the routing-safety rules (length, dot
/// segments, encoded separators).
public struct HTTPRequestTarget:
    CodableInvariant,
    Sendable,
    Hashable,
    CustomStringConvertible
{
    public typealias Raw = String

    public enum Form:
        Sendable,
        Hashable
    {
        /// `/path?query`
        case origin

        /// `scheme://authority/path?query`; path and query come from after the authority.
        case absolute(
            scheme: URI.Scheme,
            authority: URI.Authority
        )

        /// `host:port`, used only by `CONNECT`.
        case authority(
            URI.Authority
        )

        /// `*`, used only by server-wide `OPTIONS`.
        case asterisk
    }

    public let raw: String
    public let form: Form

    /// Empty for authority- and asterisk-form (RFC 9112 §3.3).
    public let path: HTTPPath
    public let query: HTTPQuery?

    public init(
        _ raw: String
    ) throws(HTTPValidationError) {
        // A fragment is never part of a request target.
        guard !raw.isEmpty,
              !raw.contains("#")
        else {
            throw .invalidRequestTarget(
                raw
            )
        }

        self.raw = raw

        if raw == "*" {
            self.form = .asterisk
            self.path = .empty
            self.query = nil
            return
        }

        if raw.utf8.first == UInt8(ascii: "/") {
            self.form = .origin
            (self.path, self.query) = try Self.pathAndQuery(
                Substring(raw),
                target: raw
            )
            return
        }

        if let separator = raw.range(
            of: "://"
        ),
           let scheme = try? URI.Scheme(
               String(raw[..<separator.lowerBound])
           ) {
            let afterScheme = raw[separator.upperBound...]

            let authorityEnd = afterScheme.firstIndex {
                $0 == "/" || $0 == "?"
            } ?? afterScheme.endIndex

            guard let authority = try? URI.Authority(
                String(afterScheme[..<authorityEnd])
            ) else {
                throw .invalidRequestTarget(
                    raw
                )
            }

            self.form = .absolute(
                scheme: scheme,
                authority: authority
            )

            // An empty path is sent as `/` (RFC 9112 §3.2.1).
            let rest = afterScheme[authorityEnd...]

            (self.path, self.query) = try Self.pathAndQuery(
                rest.first == "/" ? rest : Substring("/" + rest),
                target: raw
            )
            return
        }

        guard let authority = try? URI.Authority(
            raw
        ) else {
            throw .invalidRequestTarget(
                raw
            )
        }

        self.form = .authority(
            authority
        )
        self.path = .empty
        self.query = nil
    }

    /// An origin-form target.
    public init(
        path: HTTPPath,
        query: HTTPQuery? = nil
    ) {
        let path = path.isEmpty ? HTTPPath.root : path

        self.raw = query.map {
            path.raw + "?" + $0.raw
        } ?? path.raw
        self.form = .origin
        self.path = path
        self.query = query
    }

    /// The path and query as an origin-form target (`/a?b`), whatever form was
    /// received; empty for authority- and asterisk-form.
    public var originForm: String {
        guard let query else {
            return path.raw
        }

        return path.raw + "?" + query.raw
    }

    public var description: String {
        raw
    }

    private static func pathAndQuery(
        _ text: Substring,
        target: String
    ) throws(HTTPValidationError) -> (HTTPPath, HTTPQuery?) {
        guard let mark = text.firstIndex(
            of: "?"
        ) else {
            return (
                try path(text, target: target),
                nil
            )
        }

        return (
            try path(text[..<mark], target: target),
            try query(text[text.index(after: mark)...], target: target)
        )
    }

    private static func path(
        _ text: Substring,
        target: String
    ) throws(HTTPValidationError) -> HTTPPath {
        guard let path = try? HTTPPath(
            String(text)
        ) else {
            throw .invalidRequestTarget(
                target
            )
        }

        return path
    }

    private static func query(
        _ text: Substring,
        target: String
    ) throws(HTTPValidationError) -> HTTPQuery {
        guard let query = try? HTTPQuery(
            String(text)
        ) else {
            throw .invalidRequestTarget(
                target
            )
        }

        return query
    }
}
