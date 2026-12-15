import Foundation
import HTTP
import TestFlows

extension HTTPFlowSuite {
    static let httpProtocolHardeningRegressionFlow = TestFlow(
        "http.protocol-hardening.regression",
        title: "Request framing, chunk lines, target forms and expectations follow RFC 9110/9112",
        tags: [
            "http",
            "framing",
            "chunked",
            "security",
            "regression",
        ]
    ) {
        Step("chunked request content is decoded and the request carries one framing") {
            let request = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "POST /upload HTTP/1.1",
                        "Host: localhost",
                        "Transfer-Encoding: chunked",
                    ],
                    body: "4\r\nWiki\r\n5;note=\"a b\"\r\npedia\r\n0\r\nX-Trailer: t\r\n\r\n"
                )
            )

            try Expect.equal(
                request.body,
                "Wikipedia",
                "hardening.chunked.body"
            )

            try Expect.isNil(
                request.header(
                    "Transfer-Encoding"
                ),
                "hardening.chunked.te-removed"
            )

            try Expect.equal(
                request.header(
                    "Content-Length"
                ),
                "9",
                "hardening.chunked.content-length"
            )
        }

        Step("request framing rejects ambiguous and unsupported transfer codings") {
            func framingError(
                _ headLines: [String]
            ) throws -> HTTPParsingError {
                try Expect.throwsError(
                    HTTPParsingError.self
                ) {
                    _ = try HTTPRequest.Validator().validateHead(
                        try HTTPRequest.Parser().parse(
                            httpRawMessage(
                                headLines: headLines
                            )
                        )
                    )
                }
            }

            try Expect.equal(
                try framingError(
                    [
                        "POST / HTTP/1.1",
                        "Host: localhost",
                        "Transfer-Encoding: chunked",
                        "Content-Length: 5",
                    ]
                ),
                .ambiguousMessageFraming,
                "hardening.framing.te-cl"
            )

            try Expect.equal(
                try framingError(
                    [
                        "POST / HTTP/1.1",
                        "Host: localhost",
                        "Transfer-Encoding: gzip, chunked",
                    ]
                ),
                .unsupportedTransferCoding(
                    "gzip, chunked"
                ),
                "hardening.framing.gzip-chunked"
            )

            try Expect.equal(
                try framingError(
                    [
                        "POST / HTTP/1.1",
                        "Host: localhost",
                        "Transfer-Encoding: chunked, gzip",
                    ]
                ),
                .invalidTransferEncoding(
                    "chunked, gzip"
                ),
                "hardening.framing.chunked-not-last"
            )

            try Expect.equal(
                try framingError(
                    [
                        "POST / HTTP/1.0",
                        "Transfer-Encoding: chunked",
                    ]
                ),
                .invalidTransferEncoding(
                    "chunked"
                ),
                "hardening.framing.http10-te"
            )
        }

        Step("a complete request may not carry bytes beyond its framed content") {
            let unframed = try Expect.throwsError(
                HTTPParsingError.self
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "GET / HTTP/1.1",
                            "Host: localhost",
                        ],
                        body: "GET /smuggled HTTP/1.1\r\n\r\n"
                    )
                )
            }

            try Expect.equal(
                unframed,
                .unexpectedContent(
                    bytes: 26
                ),
                "hardening.unframed-content"
            )

            try Expect.throwsError(
                "hardening.content-length-overrun"
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "POST / HTTP/1.1",
                            "Host: localhost",
                            "Content-Length: 2",
                        ],
                        body: "abc"
                    )
                )
            }
        }

        Step("chunk-size lines follow 1*HEXDIG [ chunk-ext ] exactly") {
            func decodes(
                _ line: String
            ) -> Bool {
                var decoder = HTTPChunkedBody.Decoder(
                    maximumDecodedBytes: 1.kib
                )

                guard let progress = try? decoder.receive(
                    Data(
                        "\(line)\r\nhello\r\n0\r\n\r\n".utf8
                    )
                ),
                case .complete(let output) = progress
                else {
                    return false
                }

                return output.body == Data(
                    "hello".utf8
                )
            }

            for accepted in [
                "5",
                "0005",
                "5;a",
                "5 ;a=b",
                "5;a=b;c",
                "5; a = \"x \\\" y\"",
            ] {
                try Expect.true(
                    decodes(
                        accepted
                    ),
                    "hardening.chunk-size.accepts \(accepted.debugDescription)"
                )
            }

            for rejected in [
                " 5",
                "5 ",
                "+5",
                "0x5",
                "5;",
                "5;=b",
                "5;a=\"x",
                "5;a=b c",
                "5;a\u{01}",
                "00000000000000005",
                "",
            ] {
                try Expect.true(
                    !decodes(
                        rejected
                    ),
                    "hardening.chunk-size.rejects \(rejected.debugDescription)"
                )
            }
        }

        Step("absolute-form targets route by path and take their authority as Host") {
            let request = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "GET http://api.example.com/v1/items?limit=2 HTTP/1.1",
                        "Host: ignored.example.com",
                    ]
                )
            )

            try Expect.equal(
                request.path.raw,
                "/v1/items",
                "hardening.absolute.path"
            )

            try Expect.equal(
                request.query?.raw,
                "limit=2",
                "hardening.absolute.query"
            )

            try Expect.equal(
                request.header(
                    "Host"
                ),
                "api.example.com",
                "hardening.absolute.host"
            )

            let bare = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "GET https://api.example.com HTTP/1.1",
                        "Host: api.example.com",
                    ]
                )
            )

            try Expect.equal(
                bare.path.raw,
                "/",
                "hardening.absolute.empty-path"
            )

            for target in [
                "ftp://api.example.com/",
                "http://user@api.example.com/",
                "http:///path",
                "http://api.example.com/a/../b",
                "/path#fragment",
                "http://api.example.com:99999/",
                "http://api.exa|mple.com/",
                "http://[::1/",
            ] {
                try Expect.throwsError(
                    "hardening.absolute.rejects \(target)"
                ) {
                    _ = try HTTPRequest(
                        parsing: httpRawMessage(
                            headLines: [
                                "GET \(target) HTTP/1.1",
                                "Host: api.example.com",
                            ]
                        )
                    )
                }
            }

            let literal = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "GET http://[::1]:8080/v1 HTTP/1.1",
                        "Host: ignored.example.com",
                    ]
                )
            )

            try Expect.equal(
                literal.header(
                    "Host"
                ),
                "[::1]:8080",
                "hardening.absolute.ip-literal-host"
            )
        }

        Step("origin-form targets keep characters browsers send unencoded; uri reads them strictly") {
            let request = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "GET /search?ids[]=1&q=a|b HTTP/1.1",
                        "Host: api.example.com",
                    ]
                )
            )

            try Expect.equal(
                request.query?.raw,
                "ids[]=1&q=a|b",
                "hardening.lenient.query"
            )

            try Expect.equal(
                try request.path.uri.raw,
                "/search",
                "hardening.lenient.path-uri"
            )

            try Expect.throwsError(
                "hardening.lenient.query-uri-strict"
            ) {
                _ = try request.query?.uri
            }
        }

        Step("asterisk-form only for OPTIONS; authority-form and CONNECT are refused") {
            let options = try HTTPRequest(
                parsing: httpRawMessage(
                    headLines: [
                        "OPTIONS * HTTP/1.1",
                        "Host: localhost",
                    ]
                )
            )

            try Expect.equal(
                options.target,
                "*",
                "hardening.asterisk.options"
            )

            try Expect.throwsError(
                "hardening.asterisk.get"
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "GET * HTTP/1.1",
                            "Host: localhost",
                        ]
                    )
                )
            }

            let connect = try Expect.throwsError(
                HTTPValidationError.self
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "CONNECT example.com:443 HTTP/1.1",
                            "Host: example.com:443",
                        ]
                    )
                )
            }

            try Expect.equal(
                connect,
                .unsupportedMethod(
                    "CONNECT"
                ),
                "hardening.connect.unsupported"
            )

            try Expect.throwsError(
                "hardening.authority.get"
            ) {
                _ = try HTTPRequest(
                    parsing: httpRawMessage(
                        headLines: [
                            "GET example.com:443 HTTP/1.1",
                            "Host: example.com",
                        ]
                    )
                )
            }
        }

        Step("one empty line before the request line is ignored") {
            let raw = "\r\n" + httpRawMessage(
                headLines: [
                    "GET /after-crlf HTTP/1.1",
                    "Host: localhost",
                ]
            )

            let request = try HTTPRequest(
                parsing: raw
            )

            try Expect.equal(
                request.path.raw,
                "/after-crlf",
                "hardening.leading-crlf"
            )

            try Expect.throwsError(
                "hardening.leading-crlf.twice"
            ) {
                _ = try HTTPRequest(
                    parsing: "\r\n" + raw
                )
            }
        }

        Step("Expect: only 100-continue, never answered on HTTP/1.0") {
            let continuing = try HTTPRequest.Validator().validateHead(
                try HTTPRequest.Parser().parse(
                    httpRawMessage(
                        headLines: [
                            "POST / HTTP/1.1",
                            "Host: localhost",
                            "Content-Length: 3",
                            "Expect: 100-Continue",
                        ]
                    )
                )
            )

            try Expect.true(
                continuing.expectsContinue,
                "hardening.expect.continue"
            )

            let legacy = try HTTPRequest.Validator().validateHead(
                try HTTPRequest.Parser().parse(
                    httpRawMessage(
                        headLines: [
                            "POST / HTTP/1.0",
                            "Content-Length: 3",
                            "Expect: 100-continue",
                        ]
                    )
                )
            )

            try Expect.true(
                !legacy.expectsContinue,
                "hardening.expect.http10"
            )

            let unsupported = try Expect.throwsError(
                HTTPValidationError.self
            ) {
                _ = try HTTPRequest.Validator().validateHead(
                    try HTTPRequest.Parser().parse(
                        httpRawMessage(
                            headLines: [
                                "POST / HTTP/1.1",
                                "Host: localhost",
                                "Expect: 200-ok",
                            ]
                        )
                    )
                )
            }

            try Expect.equal(
                unsupported,
                .unsupportedExpectation(
                    "200-ok"
                ),
                "hardening.expect.417"
            )
        }

        Step("interim responses are framed apart from final ones") {
            try Expect.equal(
                try HTTPFraming.responseBody(
                    requestMethod: .get,
                    status: HTTPStatus(
                        code: 103,
                        reason: "Early Hints"
                    ),
                    headers: HTTPHeaders()
                ),
                .interim,
                "hardening.response.103"
            )

            try Expect.equal(
                try HTTPFraming.responseBody(
                    requestMethod: .head,
                    status: .continue,
                    headers: HTTPHeaders()
                ),
                .interim,
                "hardening.response.100-head"
            )

            try Expect.equal(
                try HTTPFraming.responseBody(
                    requestMethod: .get,
                    status: .switchingProtocols,
                    headers: HTTPHeaders()
                ),
                .switchingProtocols,
                "hardening.response.101"
            )
        }

        Step("HTTP dates use IMF-fixdate in GMT") {
            try Expect.equal(
                HTTPDate.imfFixdate(
                    Date(
                        timeIntervalSince1970: 784_111_777
                    )
                ),
                "Sun, 06 Nov 1994 08:49:37 GMT",
                "hardening.date.rfc-example"
            )

            try Expect.equal(
                HTTPDate.imfFixdate(
                    Date(
                        timeIntervalSince1970: 1_798_761_600.9
                    )
                ),
                "Fri, 01 Jan 2027 00:00:00 GMT",
                "hardening.date.truncates"
            )
        }

        Step("a hand-built header policy keeps the request protections") {
            let policy = HTTPHeaderPolicy(
                maximumHeaderBytes: 64.kib
            )

            try Expect.true(
                policy.requireHost,
                "hardening.policy.require-host"
            )

            try Expect.true(
                policy.singletonHeaderNames.contains(
                    "transfer-encoding"
                ) && policy.singletonHeaderNames.contains(
                    "content-length"
                ),
                "hardening.policy.singletons"
            )
        }
    }
}
