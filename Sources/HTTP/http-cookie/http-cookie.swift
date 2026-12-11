import Foundation
import Primitives

public enum HTTPCookieError:
    Error,
    LocalizedError,
    Sendable,
    Equatable
{
    case invalid_name(String)
    case invalid_value
    case invalid_path(String)
    case invalid_domain(String)
    /// `__Host-` cookies must be `Secure`, `Path=/` and have no `Domain`;
    /// `__Secure-` cookies must be `Secure` (RFC 6265bis §4.1.3).
    case prefix_rule(String)
    /// `SameSite=None` needs `Secure`.
    case same_site_none_needs_secure

    public var errorDescription: String? {
        switch self {
        case .invalid_name(let name):
            return "Invalid cookie name: \(name)"
        case .invalid_value:
            return "A cookie value may not contain spaces, quotes, commas, semicolons, backslashes or control characters."
        case .invalid_path(let path):
            return "A cookie path starts with / and has no semicolons: \(path)"
        case .invalid_domain(let domain):
            return "Invalid cookie domain: \(domain)"
        case .prefix_rule(let name):
            return "Cookie \(name) breaks its prefix's rules (__Host-: Secure, Path=/, no Domain; __Secure-: Secure)."
        case .same_site_none_needs_secure:
            return "SameSite=None requires Secure."
        }
    }
}

/// A cookie name: an RFC 7230 token (letters, digits and `!#$%&'*+-.^_`|~`).
public struct HTTPCookieName:
    CodableInvariant,
    Sendable,
    Hashable,
    CustomStringConvertible
{
    public let raw: String

    public init(
        _ raw: String
    ) throws(HTTPCookieError) {
        guard !raw.isEmpty, raw.utf8.count <= 128, raw.utf8.allSatisfy(Self.isTokenByte) else {
            throw .invalid_name(raw)
        }
        self.raw = raw
    }

    public var description: String {
        raw
    }

    /// `__Host-`: bound to this exact host, never sent to subdomains.
    public var isHostPrefixed: Bool {
        raw.hasPrefix("__Host-")
    }

    public var isSecurePrefixed: Bool {
        raw.hasPrefix("__Secure-")
    }

    static func isTokenByte(
        _ byte: UInt8
    ) -> Bool {
        switch byte {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
            return true
        case 0x21, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B, 0x2D, 0x2E, 0x5E, 0x5F, 0x60, 0x7C, 0x7E:
            return true
        default:
            return false
        }
    }
}

public enum HTTPCookieSameSite:
    String,
    Sendable,
    Codable,
    Hashable,
    CaseIterable
{
    case strict = "Strict"
    case lax = "Lax"
    case none = "None"
}

/// One `Set-Cookie` header. The initializer enforces the rules browsers
/// would otherwise enforce silently by dropping the cookie: valid name and
/// value, the `__Host-`/`__Secure-` prefix rules, and `Secure` for
/// `SameSite=None`.
public struct HTTPSetCookie:
    Sendable,
    Hashable
{
    public let name: HTTPCookieName
    public let value: String
    public let path: String
    public let domain: String?
    /// Seconds; nil makes a session cookie (gone when the browser closes);
    /// 0 deletes it.
    public let maxAge: Int?
    public let secure: Bool
    public let httpOnly: Bool
    public let sameSite: HTTPCookieSameSite?

    public init(
        name: HTTPCookieName,
        value: String,
        path: String = "/",
        domain: String? = nil,
        maxAge: Int? = nil,
        secure: Bool = true,
        httpOnly: Bool = true,
        sameSite: HTTPCookieSameSite? = .lax
    ) throws(HTTPCookieError) {
        guard value.utf8.count <= 4096, value.utf8.allSatisfy(Self.isValueByte) else {
            throw .invalid_value
        }

        guard path.hasPrefix("/"), !path.contains(";"), path.utf8.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) else {
            throw .invalid_path(path)
        }

        if let domain {
            guard
                !domain.isEmpty,
                domain.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == 0x2D || $0 == 0x2E })
            else {
                throw .invalid_domain(domain)
            }
        }

        if name.isHostPrefixed, !(secure && path == "/" && domain == nil) {
            throw .prefix_rule(name.raw)
        }

        if name.isSecurePrefixed, !secure {
            throw .prefix_rule(name.raw)
        }

        if sameSite == HTTPCookieSameSite.none, !secure {
            throw .same_site_none_needs_secure
        }

        self.name = name
        self.value = value
        self.path = path
        self.domain = domain
        self.maxAge = maxAge
        self.secure = secure
        self.httpOnly = httpOnly
        self.sameSite = sameSite
    }

    /// The same cookie, emptied and expired: how a browser is told to drop
    /// it (name, path and domain must match the original).
    public func expired() -> HTTPSetCookie {
        // The original passed validation; an empty value and Max-Age=0 keep it valid.
        try! HTTPSetCookie(
            name: name,
            value: "",
            path: path,
            domain: domain,
            maxAge: 0,
            secure: secure,
            httpOnly: httpOnly,
            sameSite: sameSite
        )
    }

    /// The header value: `name=value; Path=/; Max-Age=…; Secure; HttpOnly; SameSite=Lax`.
    public var headerValue: String {
        var parts = ["\(name.raw)=\(value)", "Path=\(path)"]

        if let domain {
            parts.append("Domain=\(domain)")
        }

        if let maxAge {
            parts.append("Max-Age=\(max(maxAge, 0))")
        }

        if secure {
            parts.append("Secure")
        }

        if httpOnly {
            parts.append("HttpOnly")
        }

        if let sameSite {
            parts.append("SameSite=\(sameSite.rawValue)")
        }

        return parts.joined(separator: "; ")
    }

    /// RFC 6265 cookie-octet.
    static func isValueByte(
        _ byte: UInt8
    ) -> Bool {
        byte == 0x21 || (0x23...0x2B).contains(byte) || (0x2D...0x3A).contains(byte)
            || (0x3C...0x5B).contains(byte) || (0x5D...0x7E).contains(byte)
    }
}

extension HTTPRequest {
    /// The request's cookies, from every `Cookie` header. A malformed pair
    /// is skipped; for a repeated name the first wins (the most specific
    /// path, as browsers order them).
    public func cookies() -> [HTTPCookieName: String] {
        var result: [HTTPCookieName: String] = [:]

        for header in headerValues("Cookie") {
            for pair in header.split(separator: ";") {
                let trimmed = pair.trimmingCharacters(in: .whitespaces)
                guard let equals = trimmed.firstIndex(of: "=") else {
                    continue
                }

                guard let name = try? HTTPCookieName(String(trimmed[..<equals])) else {
                    continue
                }

                var value = String(trimmed[trimmed.index(after: equals)...])
                if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                    value = String(value.dropFirst().dropLast())
                }

                guard value.utf8.allSatisfy(HTTPSetCookie.isValueByte), result[name] == nil else {
                    continue
                }

                result[name] = value
            }
        }

        return result
    }

    public func cookie(
        _ name: HTTPCookieName
    ) -> String? {
        cookies()[name]
    }
}

extension HTTPResponse {
    /// Adds a `Set-Cookie` header (several may be set; each is its own header).
    public mutating func setCookie(
        _ cookie: HTTPSetCookie
    ) {
        headers.append("Set-Cookie", cookie.headerValue)
    }

    public func settingCookies(
        _ cookies: [HTTPSetCookie]
    ) -> HTTPResponse {
        var response = self
        for cookie in cookies {
            response.setCookie(cookie)
        }
        return response
    }
}
