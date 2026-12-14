import Foundation
import HTTP
import TestFlows

// Security scan 2026-12-12: F17/F35 (chunked decoding quadratic), F18/F28 (request
// target bytes, dot segments behind combining marks), log-injection (raw wire text in
// error descriptions), F14 (PKL rendering escapes only `"`). plans/code/depaix/libraries/issues/security/2026-12-12-*.md

private func chunkedBody(
    chunks: Int
) -> Data {
    var text = String()
    text.reserveCapacity(chunks * 6 + 5)

    for _ in 0..<chunks {
        text += "1\r\nA\r\n"
    }

    text += "0\r\n\r\n"

    return Data(text.utf8)
}

/// Decodes `chunks` one-byte chunks delivered in one segment; the fastest of three runs.
private func decodeTime(
    chunks: Int
) throws -> Duration {
    let wire = chunkedBody(
        chunks: chunks
    )

    let clock = ContinuousClock()
    var best = Duration.seconds(3_600)

    for _ in 0..<3 {
        var decoder = HTTPChunkedBody.Decoder(
            maximumDecodedBytes: chunks + 1
        )

        let started = clock.now

        guard case .complete(let output) = try decoder.receive(wire) else {
            throw HTTPParsingError.incompleteChunkedBody
        }

        best = min(best, started.duration(to: clock.now))

        guard output.body.count == chunks else {
            throw HTTPParsingError.incompleteChunkedBody
        }
    }

    return best
}

private func seconds(
    _ duration: Duration
) -> Double {
    Double(duration.components.seconds)
        + Double(duration.components.attoseconds) / 1e18
}

extension HTTPFlowSuite {
    static let httpSecurityScanRegressionFlow = TestFlow(
        "http.security-scan.regression",
        title: "Chunked decoding is linear; request targets are visible ASCII; errors do not carry raw wire text",
        tags: [
            "http",
            "chunked",
            "security",
            "regression",
            "stress",
        ]
    ) {
        Step("many one-byte chunks in one segment decode in linear time") {
            let small = try decodeTime(chunks: 20_000)
            let large = try decodeTime(chunks: 80_000)

            // Four times the chunks: about four times the time when linear, sixteen
            // when every chunk moves the rest of the buffer.
            let ratio = seconds(large) / max(seconds(small), 1e-6)

            try Expect.true(
                ratio < 8,
                "chunked.linear: 20k \(small), 80k \(large), ratio \(ratio)"
            )
        }

        Step("chunks fed a few bytes at a time decode to the same body and remainder") {
            let wire = chunkedBody(chunks: 2_000) + Data("GET /next HTTP/1.1\r\n".utf8)

            var decoder = HTTPChunkedBody.Decoder(
                maximumDecodedBytes: 4_096
            )

            var result: HTTPChunkedBody.Output?
            var offset = wire.startIndex

            while offset < wire.endIndex, result == nil {
                let end = min(offset + 5, wire.endIndex)

                if case .complete(let output) = try decoder.receive(wire[offset..<end]) {
                    result = output
                }

                offset = end
            }

            let output = try Expect.notNil(result, "chunked.segmented.complete")

            try Expect.equal(
                output.body,
                Data(repeating: UInt8(ascii: "A"), count: 2_000),
                "chunked.segmented.body"
            )

            // The remainder is what followed the last chunk in the final segment; the
            // rest of the pipelined request had not been fed yet.
            let rest = wire[offset...]
            try Expect.equal(
                String(decoding: output.remainder + rest, as: UTF8.self),
                "GET /next HTTP/1.1\r\n",
                "chunked.segmented.remainder"
            )

            try Expect.equal(
                decoder.retainedByteCount,
                2_000 + output.remainder.count,
                "chunked.segmented.retained"
            )
        }

        Step("request targets with control bytes or raw non-ASCII are refused") {
            for target in [
                "/a\u{1B}[2K",
                "/bell\u{07}",
                "/del\u{7F}",
                "/caf\u{E9}",
                "/a/../\u{301}b",
            ] {
                _ = try Expect.throwsError(
                    "target.refused \(target.debugDescription)"
                ) {
                    try HTTPWireValidation.validateRequestTarget(target)
                }

                _ = try Expect.throwsError(
                    "target.request-refused \(target.debugDescription)"
                ) {
                    _ = try HTTPRequest(
                        parsing: httpRawMessage(
                            headLines: [
                                "GET \(target) HTTP/1.1",
                                "Host: localhost",
                            ]
                        )
                    )
                }
            }

            try Expect.doesNotThrow("target.percent-encoded-accepted") {
                try HTTPWireValidation.validateRequestTarget("/caf%C3%A9?q=%E2%9C%93")
            }
        }

        Step("a dot segment after a combining mark is still a dot segment") {
            let policy = HTTPRequestTargetPolicy()

            for target in [
                "/a/../\u{301}b",
                "/static/..\u{301}/x",
                "/a/%2e%2e/\u{200D}b",
            ] {
                let split = target.utf8.split(
                    separator: UInt8(ascii: "/"),
                    omittingEmptySubsequences: false
                )
                .map { String(decoding: $0, as: UTF8.self).lowercased() }

                let hasByteDotSegment = split.contains { $0 == ".." || $0 == "%2e%2e" }

                guard hasByteDotSegment else {
                    continue
                }

                _ = try Expect.throwsError(
                    "dot-segment.refused \(target.debugDescription)"
                ) {
                    try policy.validate(target)
                }
            }
        }

        Step("parse errors describe raw wire text escaped") {
            let errors: [HTTPParsingError] = [
                .invalidRequestLine("GET / HTTP/1.1\n[2026-12-12T09:00:00Z] [INFO] forged"),
                .invalidChunkSize("1\n[forged]"),
                .invalidContentLength("5\r\nX-Forged: 1"),
                .invalidTransferEncoding("chunked\u{1B}[2K"),
            ]

            for error in errors {
                let description = error.errorDescription ?? ""

                try Expect.false(
                    description.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F },
                    "error.escaped: \(description.debugDescription)"
                )
            }
        }

        Step("PKL rendering keeps data inside its literal (F14)") {
            let response = try HTTPResponse.pkl(
                [
                    "note": .string("x\\\"\nisAdmin = true //"),
                    "expr": .string("\\(1 + 1) and \u{1B}[2K\u{2028}"),
                    "two words": .string("k"),
                    "class": .int(1),
                    "ratio": .double(.nan),
                ]
            )

            let lines = response.body.split(separator: "\n", omittingEmptySubsequences: false)

            try Expect.equal(lines.count, 7, "pkl.one-line-per-entry: \(response.body.debugDescription)")

            try Expect.true(
                response.body.contains(#"note = "x\\\"\nisAdmin = true //""#),
                "pkl.string-escaped: \(response.body.debugDescription)"
            )

            try Expect.true(
                response.body.contains(#"expr = "\\(1 + 1) and \u{1B}[2K\u{2028}""#),
                "pkl.interpolation-escaped: \(response.body.debugDescription)"
            )

            try Expect.true(
                response.body.contains(#"["two words"] = "k""#)
                    && response.body.contains(#"["class"] = 1"#)
                    && response.body.contains("ratio = NaN"),
                "pkl.keys-quoted: \(response.body.debugDescription)"
            )
        }
    }
}
