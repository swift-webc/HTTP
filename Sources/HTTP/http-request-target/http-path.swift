import Path
import Primitives
import URI

/// The path of a request target as received.
///
/// Empty for asterisk- and authority-form targets, whose target URI has no path
/// (RFC 9112 §3.3); otherwise `/` followed by visible ASCII (`%x21-7E`) without
/// `?` or `#`. Tolerant of characters browsers send unencoded (`| ^ [ ] { }`);
/// `uri` reads the path by RFC 3986 grammar and throws on those.
public struct HTTPPath:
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
        guard Self.conforms(
            raw
        ) else {
            throw .invalidRequestTarget(
                raw
            )
        }

        self.raw = raw
    }

    init(
        unchecked raw: String
    ) {
        self.raw = raw
    }

    public static let empty = Self(
        unchecked: ""
    )

    public static let root = Self(
        unchecked: "/"
    )

    public var isEmpty: Bool {
        raw.isEmpty
    }

    public var description: String {
        raw
    }

    static func conforms(
        _ raw: String
    ) -> Bool {
        guard let first = raw.utf8.first else {
            return true
        }

        return first == UInt8(ascii: "/")
            && raw.utf8.allSatisfy(
                isPathByte
            )
    }

    static func isPathByte(
        _ byte: UInt8
    ) -> Bool {
        (0x21...0x7E).contains(byte)
            && byte != UInt8(ascii: "?")
            && byte != UInt8(ascii: "#")
    }
}

public extension HTTPPath {
    /// A path from text, as routes are declared: a leading `/` is added when
    /// missing, a run of leading slashes becomes one, and every byte the path
    /// may not hold (space, non-ASCII, `?`, `#`, a `%` not starting `%XX`) is
    /// percent-encoded. Valid text, `%XX` triplets and trailing slashes stay.
    init(
        encoding text: String
    ) {
        let bytes = Array(
            text.utf8.drop {
                $0 == UInt8(ascii: "/")
            }
        )

        var encoded = "/"

        for (index, byte) in bytes.enumerated() {
            if byte == UInt8(ascii: "%"),
               Self.startsTriplet(
                   bytes,
                   at: index
               ) {
                encoded.append("%")
                continue
            }

            if byte != UInt8(ascii: "%"),
               Self.isPathByte(
                   byte
               ) {
                encoded.unicodeScalars.append(
                    Unicode.Scalar(byte)
                )
                continue
            }

            encoded += Self.percentEncoded(
                byte
            )
        }

        self.init(
            unchecked: encoded
        )
    }

    /// Path components joined by `/` (`["auth", "login"]` is `/auth/login`);
    /// no components is the root. Each component is text as in `init(encoding:)`.
    init(
        components: [String]
    ) {
        self.init(
            encoding: components.joined(
                separator: "/"
            )
        )
    }

    /// A standard path rendered from the root, with its file type.
    init(
        path: StandardPath
    ) {
        self.init(
            encoding: path.render(
                as: .root,
                filetype: true
            )
        )
    }

    /// `child` under this path: `/a` + `/b` is `/a/b`; the root or an empty
    /// child leaves this path, and under the root the child stands alone.
    func appending(
        _ child: HTTPPath
    ) -> HTTPPath {
        if child.raw == "/" || child.isEmpty {
            return self
        }

        if raw == "/" || isEmpty {
            return child
        }

        if raw.hasSuffix("/") {
            return HTTPPath(
                unchecked: String(raw.dropLast()) + child.raw
            )
        }

        return HTTPPath(
            unchecked: raw + child.raw
        )
    }

    /// The path as RFC 3986 grammar reads it; throws on characters the wire
    /// form tolerates (`|`, `[`, `{`).
    var uri: URI.Path {
        get throws(URIError) {
            try URI.Path(
                raw
            )
        }
    }
}

extension HTTPPath {
    static func startsTriplet(
        _ bytes: [UInt8],
        at index: Int
    ) -> Bool {
        guard index + 2 < bytes.count else {
            return false
        }

        return isHex(bytes[index + 1])
            && isHex(bytes[index + 2])
    }

    static func isHex(
        _ byte: UInt8
    ) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
            || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(byte)
    }

    static func percentEncoded(
        _ byte: UInt8
    ) -> String {
        let digits = Array("0123456789ABCDEF".utf8)

        return String(
            decoding: [
                UInt8(ascii: "%"),
                digits[Int(byte >> 4)],
                digits[Int(byte & 0x0F)],
            ],
            as: UTF8.self
        )
    }
}
