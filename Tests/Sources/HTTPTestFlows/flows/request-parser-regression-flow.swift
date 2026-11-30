import Foundation
import HTTP
import TestFlows

extension HTTPFlowSuite {
    static let httpRequestParserRegressionFlow = TestFlow(
        "http.request-parser.regression",
        title: "HTTPRequestParser preserves ordinary request parsing behavior",
        tags: [
            "http",
            "request",
            "parser",
            "parser-regression",
            "regression"
        ]
    ) {
        Step("parse simple GET request with headers and empty body") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /health HTTP/1.1",
                    "Host: localhost",
                    "User-Agent: HTTPFlow/1.0"
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.method,
                .get,
                "request-parser.simple.method"
            )

            try Expect.equal(
                request.path.raw,
                "/health",
                "request-parser.simple.path"
            )

            try Expect.equal(
                request.header("Host"),
                "localhost",
                "request-parser.simple.host"
            )

            try Expect.equal(
                request.header("User-Agent"),
                "HTTPFlow/1.0",
                "request-parser.simple.user-agent"
            )

            try Expect.equal(
                request.body,
                "",
                "request-parser.simple.body"
            )
        }

        Step("request model preserves target while separating path and query") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /search?q=dog%20training&page=2 HTTP/1.1",
                    "Host: localhost"
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.method,
                .get,
                "request-parser.query.method"
            )

            try Expect.equal(
                request.target,
                "/search?q=dog%20training&page=2",
                "request-parser.query.target"
            )

            try Expect.equal(
                request.path.raw,
                "/search",
                "request-parser.query.path"
            )

            try Expect.equal(
                request.query?.raw,
                "q=dog%20training&page=2",
                "request-parser.query.query"
            )
        }

        Step("parse POST request with JSON body unchanged") {
            let body = #"{"name":"Levi","count":3}"#

            let raw = httpRawMessage(
                headLines: [
                    "POST /api/items HTTP/1.1",
                    "Host: localhost",
                    "Content-Type: application/json",
                    "Content-Length: \(body.utf8.count)"
                ],
                body: body
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.method,
                .post,
                "request-parser.post.method"
            )

            try Expect.equal(
                request.path.raw,
                "/api/items",
                "request-parser.post.path"
            )

            try Expect.equal(
                request.header("Content-Type"),
                "application/json",
                "request-parser.post.content-type"
            )

            try Expect.equal(
                request.header("Content-Length"),
                "\(body.utf8.count)",
                "request-parser.post.content-length"
            )

            try Expect.equal(
                request.body,
                body,
                "request-parser.post.body"
            )
        }

        Step("parse header value containing colon") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /callback HTTP/1.1",
                    "Host: localhost",
                    "X-Callback: https://example.test/a:b?token=c:d"
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.header("X-Callback"),
                "https://example.test/a:b?token=c:d",
                "request-parser.header-value-colon"
            )
        }

        Step("trim ordinary whitespace around header values") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /trim HTTP/1.1",
                    "Host:   localhost   ",
                    "X-Trace-ID:   abc-123   "
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.header("Host"),
                "localhost",
                "request-parser.trim.host"
            )

            try Expect.equal(
                request.header("X-Trace-ID"),
                "abc-123",
                "request-parser.trim.trace-id"
            )
        }

        Step("reject whitespace between header name and colon") {
            try Expect.throwsError(
                "request-parser.name-whitespace"
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "POST /len HTTP/1.1",
                            "Host: localhost",
                            "Content-Length : 5"
                        ]
                    ) + "hello"
                )
            }
        }

        Step("reject a missing Host on HTTP/1.1") {
            try Expect.throwsError(
                "request-parser.missing-host"
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "GET / HTTP/1.1"
                        ]
                    )
                )
            }
        }

        Step("keep a binary body as bytes") {
            var raw = Data(
                "POST /upload HTTP/1.1\r\nHost: localhost\r\nContent-Length: 4\r\n\r\n".utf8
            )
            raw.append(
                contentsOf: [0xFF, 0xFE, 0x00, 0x01]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.bodyData,
                Data([0xFF, 0xFE, 0x00, 0x01]),
                "request-parser.binary-body"
            )
        }

        Step("request target policy rejects dot segments and encoded separators only") {
            let policy = HTTPRequestTargetPolicy.default

            for target in ["/a/../b", "/a/./b", "/a/%2e%2E/b", "/a%2fb", "/a%5Cb", "/a\\b"] {
                try Expect.throwsError(
                    "request-parser.target.rejects \(target)"
                ) {
                    try policy.validate(
                        target
                    )
                }
            }

            for target in ["/file%2Ejson", "/a/b.c", "/a/...", "/"] {
                try policy.validate(
                    target
                )
            }
        }

        Step("lookup request headers case-insensitively") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /headers HTTP/1.1",
                    "Host: localhost",
                    "X-Trace-ID: abc-123"
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.header("host"),
                "localhost",
                "request-parser.header-lookup.host-lowercase"
            )

            try Expect.equal(
                request.header("x-trace-id"),
                "abc-123",
                "request-parser.header-lookup.trace-lowercase"
            )

            try Expect.equal(
                request.header("X-TRACE-ID"),
                "abc-123",
                "request-parser.header-lookup.trace-uppercase"
            )
        }

        Step("extract bearer token from parsed Authorization header") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /auth HTTP/1.1",
                    "Host: localhost",
                    "Authorization: Bearer test-token-123"
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.bearerToken(),
                "test-token-123",
                "request-parser.bearer-token"
            )

            try Expect.equal(
                request.authorizationHeader(),
                "Bearer test-token-123",
                "request-parser.authorization-header"
            )
        }

        Step("decode JSON request body into Decodable payload") {
            let body = #"{"name":"Levi","count":3}"#

            let raw = httpRawMessage(
                headLines: [
                    "POST /decode HTTP/1.1",
                    "Host: localhost",
                    "Content-Type: application/json",
                    "Content-Length: \(body.utf8.count)"
                ],
                body: body
            )

            let request = try HTTPRequest(
                parsing: raw
            )
            let payload = try request.decode(
                HTTPParserRegressionPayload.self
            )

            try Expect.equal(
                payload,
                HTTPParserRegressionPayload(
                    name: "Levi",
                    count: 3
                ),
                "request-parser.decode-json"
            )
        }

        Step("request head declares Content-Length framing case-insensitively") {
            for name in ["Content-Length", "content-length"] {
                let head = try HTTPRequest.Validator().validateHead(
                    try HTTPRequest.Parser().parse(
                        httpRawMessage(
                            headLines: [
                                "POST / HTTP/1.1",
                                "Host: localhost",
                                "\(name): 27",
                            ]
                        )
                    )
                )

                try Expect.equal(
                    head.framing,
                    .contentLength(
                        27
                    ),
                    "request-parser.content-length.\(name)"
                )
            }
        }

        Step("request head without Content-Length has no content") {
            let head = try HTTPRequest.Validator().validateHead(
                try HTTPRequest.Parser().parse(
                    httpRawMessage(
                        headLines: [
                            "GET / HTTP/1.1",
                            "Host: localhost",
                        ]
                    )
                )
            )

            try Expect.equal(
                head.framing,
                .none,
                "request-parser.content-length.missing"
            )
        }

        Step("unknown method throws") {
            let raw = httpRawMessage(
                headLines: [
                    "BREW /coffee HTTP/1.1",
                    "Host: localhost"
                ]
            )

            try Expect.throwsError(
                "request-parser.unknown-method"
            ) {
                _ = try HTTPRequest(
                    parsing: raw
                )
            }
        }

        Step("request line without path throws") {
            let raw = httpRawMessage(
                headLines: [
                    "GET",
                    "Host: localhost"
                ]
            )

            try Expect.throwsError(
                "request-parser.missing-path"
            ) {
                _ = try HTTPRequest(
                    parsing: raw
                )
            }
        }

        Step("malformed request header throws") {
            let raw = httpRawMessage(
                headLines: [
                    "GET /bad HTTP/1.1",
                    "Host localhost"
                ]
            )

            try Expect.throwsError(
                "request-parser.malformed-header"
            ) {
                _ = try HTTPRequest(
                    parsing: raw
                )
            }
        }
    }
}
