import Foundation

public struct HTTPHeaderPolicy: Sendable, Hashable, Equatable {
    public let maximumHeaderBytes: Int
    public let maximumHeaderLineBytes: Int
    public let maximumHeaderCount: Int
    public let singletonHeaderNames: Set<String>

    /// Reject HTTP/1.1 requests without a Host header (RFC 9112 §3.2).
    public let requireHost: Bool

    public init(
        maximumHeaderBytes: Int = 32.kib,
        maximumHeaderLineBytes: Int = 8.kib,
        maximumHeaderCount: Int = 100,
        singletonHeaderNames: Set<String> = Self.requestSingletonHeaderNames,
        requireHost: Bool = true
    ) {
        self.maximumHeaderBytes = max(
            0,
            maximumHeaderBytes
        )
        self.maximumHeaderLineBytes = max(
            0,
            maximumHeaderLineBytes
        )
        self.maximumHeaderCount = max(
            0,
            maximumHeaderCount
        )
        self.singletonHeaderNames = Set(
            singletonHeaderNames.map {
                $0.lowercased()
            }
        )
        self.requireHost = requireHost
    }
}

extension HTTPHeaderPolicy {
    /// Request fields that must appear at most once: framing, routing, authority and
    /// client-address fields, where a second value would be read differently by
    /// different hops.
    public static let requestSingletonHeaderNames: Set<String> = [
        "host",
        "authorization",
        "content-length",
        "transfer-encoding",
        "content-type",
        "expect",
        "origin",
        "x-forwarded-for",
        "x-real-ip",
        "forwarded",
        "access-control-request-method",
        "access-control-request-headers",
    ]

    public static var request: RequestAPI {
        .init()
    }

    public static var response: ResponseAPI {
        .init()
    }

    public static let permissive = Self(
        maximumHeaderBytes: 256.kib,
        maximumHeaderLineBytes: 64.kib,
        maximumHeaderCount: 1_000,
        singletonHeaderNames: [],
        requireHost: false
    )

    public static var `default`: Self {
        request.default
    }
}

extension HTTPHeaderPolicy {
    public struct RequestAPI: Sendable {
        public var `default`: HTTPHeaderPolicy {
            HTTPHeaderPolicy(
                maximumHeaderBytes: 32.kib,
                maximumHeaderLineBytes: 8.kib,
                maximumHeaderCount: 100,
                singletonHeaderNames: HTTPHeaderPolicy.requestSingletonHeaderNames,
                requireHost: true
            )
        }
    }

    public struct ResponseAPI: Sendable {
        public var `default`: HTTPHeaderPolicy {
            HTTPHeaderPolicy(
                maximumHeaderBytes: 32.kib,
                maximumHeaderLineBytes: 8.kib,
                maximumHeaderCount: 100,
                singletonHeaderNames: [
                    "content-length",
                ],
                requireHost: false
            )
        }
    }
}
