import Foundation
import URI

public extension HTTPRequest {
    /// A validated request head: everything a server needs before reading content.
    ///
    /// `framing` says how the content that follows is delimited; the request itself is
    /// built with `HTTPRequest(head:bodyData:)` once that content has been read
    /// (or decoded, for `chunked`).
    struct Head: Sendable, Equatable {
        public let method: HTTPMethod
        public let requestTarget: HTTPRequestTarget
        public let version: String
        public let headers: HTTPHeaders
        public let framing: HTTPFraming.RequestBody

        /// The client sent `Expect: 100-continue` over HTTP/1.1 and waits for
        /// `100 Continue` before the content. Never true for HTTP/1.0, which must not
        /// receive a 1xx (RFC 9110 §10.1.1).
        public let expectsContinue: Bool

        public init(
            method: HTTPMethod,
            requestTarget: HTTPRequestTarget,
            version: String,
            headers: HTTPHeaders,
            framing: HTTPFraming.RequestBody,
            expectsContinue: Bool
        ) {
            self.method = method
            self.requestTarget = requestTarget
            self.version = version
            self.headers = headers
            self.framing = framing
            self.expectsContinue = expectsContinue
        }
    }

    /// The request for `head` carrying `bodyData`, the content as framed by
    /// `head.framing` (decoded, for `chunked`). After chunked decoding the request
    /// carries one framing: `Transfer-Encoding` is removed and `Content-Length` set.
    init(
        head: Head,
        bodyData: Data
    ) {
        var headers = head.headers

        if head.framing == .chunked {
            headers.remove(
                HTTPConstants.transferEncodingHeader
            )
            headers.set(
                HTTPConstants.contentLengthHeader,
                String(
                    bodyData.count
                )
            )
        }

        self.init(
            method: head.method,
            requestTarget: head.requestTarget,
            headers: headers,
            bodyData: bodyData,
            version: head.version
        )
    }

    struct Validator: Sendable {
        public let policies: HTTPRequestPolicies

        public init(
            policies: HTTPRequestPolicies = HTTPPolicies.request.default
        ) {
            self.policies = policies
        }

        /// Validates a complete request: the head, then content framed exactly as the
        /// head declares. Bytes beyond the framed content are an error, not a body.
        public func validate(
            _ parsed: Parsed
        ) throws -> HTTPRequest {
            let head = try validateHead(
                parsed
            )

            let received = parsed.bodyData

            let bodyData: Data

            switch head.framing {
            case .none:
                guard received.isEmpty else {
                    throw HTTPParsingError.unexpectedContent(
                        bytes: received.count
                    )
                }

                bodyData = Data()

            case .contentLength(let length):
                guard received.count >= length else {
                    throw HTTPParsingError.incompleteRequest
                }

                guard received.count == length else {
                    throw HTTPParsingError.unexpectedContent(
                        bytes: received.count - length
                    )
                }

                bodyData = received

            case .chunked:
                var decoder = HTTPChunkedBody.Decoder(
                    maximumDecodedBytes: policies.content.maximumBytes,
                    trailerPolicy: policies.headers
                )

                guard case .complete(let output) = try decoder.receive(
                    received
                ) else {
                    throw HTTPParsingError.incompleteChunkedBody
                }

                guard output.remainder.isEmpty else {
                    throw HTTPParsingError.unexpectedContent(
                        bytes: output.remainder.count
                    )
                }

                bodyData = output.body
            }

            guard bodyData.count <= policies.content.maximumBytes else {
                throw HTTPValidationError.contentTooLarge(
                    actualBytes: bodyData.count,
                    maximumBytes: policies.content.maximumBytes
                )
            }

            return HTTPRequest(
                head: head,
                bodyData: bodyData
            )
        }

        /// Validates the request line and fields and determines content framing.
        /// `parsed.bodyData` is ignored.
        public func validateHead(
            _ parsed: Parsed
        ) throws -> Head {
            let requestLine = parsed.requestLine
            let methodString = requestLine.method
            let version = requestLine.version

            guard let method = HTTPMethod(
                rawValue: methodString
            ),
            method != .connect
            else {
                // CONNECT asks for a tunnel; this server is not a proxy (RFC 9110 §9.3.6).
                throw HTTPValidationError.unsupportedMethod(
                    methodString
                )
            }

            guard version == HTTPConstants.httpVersion
                || version == HTTPConstants.httpVersion10
            else {
                throw HTTPValidationError.unsupportedHTTPVersion(
                    version
                )
            }

            let requestTarget = try validateTarget(
                requestLine.target,
                method: method
            )

            var headers = HTTPHeaders()
            var seenSingletonHeaders = Set<String>()

            for headerField in parsed.headerFields {
                // The name is validated as received: RFC 9112 §5.1 requires rejecting
                // whitespace between the field name and the colon, never trimming it.
                let name = headerField.name

                let value = headerField.value.trimmingCharacters(
                    in: .whitespaces
                )

                let lowercasedName = name.lowercased()

                do {
                    try HTTPWireValidation.validateHeader(
                        name: name,
                        value: value
                    )
                } catch HTTPWireValidationError.invalidHeaderName(let name) {
                    throw HTTPValidationError.invalidHeaderName(
                        name
                    )
                } catch HTTPWireValidationError.invalidHeaderValue(let name, let value) {
                    throw HTTPValidationError.invalidHeaderValue(
                        name: name,
                        value: value
                    )
                }

                if policies.headers.singletonHeaderNames.contains(
                    lowercasedName
                ) {
                    guard !seenSingletonHeaders.contains(
                        lowercasedName
                    ) else {
                        throw HTTPValidationError.duplicateHeader(
                            name
                        )
                    }

                    seenSingletonHeaders.insert(
                        lowercasedName
                    )
                }

                headers.append(
                    name,
                    value
                )
            }

            if version == HTTPConstants.httpVersion,
               policies.headers.requireHost,
               headers.get(
                   HTTPConstants.hostHeader
               ) == nil {
                throw HTTPValidationError.missingHost
            }

            // RFC 9112 §3.2.2: with an absolute-form target the authority comes from
            // the target and the received Host is replaced.
            if case .absolute(_, let authority) = requestTarget.form {
                headers.set(
                    HTTPConstants.hostHeader,
                    authority.raw
                )
            }

            let expectsContinue = try validateExpectation(
                headers,
                version: version
            )

            if method == .query {
                let contentType = headers.contentType?.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

                guard let contentType,
                      !contentType.isEmpty
                else {
                    throw HTTPValidationError.missingContentType(
                        method: method
                    )
                }
            }

            let framing: HTTPFraming.RequestBody

            do {
                framing = try HTTPFraming.requestBody(
                    headers: headers,
                    version: version,
                    policy: policies.content
                )
            } catch HTTPParsingError.invalidContentLength(let value) {
                throw HTTPValidationError.invalidContentLength(
                    value
                )
            } catch HTTPParsingError.contentLengthTooLarge(
                let value,
                let maximumBytes
            ) {
                throw HTTPValidationError.contentLengthTooLarge(
                    value: value,
                    maximumBytes: maximumBytes
                )
            }

            return Head(
                method: method,
                requestTarget: requestTarget,
                version: version,
                headers: headers,
                framing: framing,
                expectsContinue: expectsContinue && framing != .none
            )
        }

        /// Parses the target and checks its form against the method (RFC 9112 §3.2).
        private func validateTarget(
            _ raw: String,
            method: HTTPMethod
        ) throws -> HTTPRequestTarget {
            let target = try HTTPRequestTarget(
                raw
            )

            switch target.form {
            case .origin:
                break

            case .absolute(let scheme, let authority):
                // userinfo is deprecated in http(s) URIs (RFC 9110 §4.2.4).
                guard scheme == .http || scheme == .https,
                      authority.userInfo == nil,
                      !authority.host.isEmpty
                else {
                    throw HTTPValidationError.invalidRequestTarget(
                        raw
                    )
                }

            case .asterisk:
                guard method == .options else {
                    throw HTTPValidationError.invalidRequestTarget(
                        raw
                    )
                }

            case .authority:
                throw HTTPValidationError.invalidRequestTarget(
                    raw
                )
            }

            try policies.target.validate(
                target
            )

            return target
        }

        /// RFC 9110 §10.1.1: `100-continue` is the only expectation; any other gets 417.
        private func validateExpectation(
            _ headers: HTTPHeaders,
            version: String
        ) throws -> Bool {
            let values = headers.values(
                for: "Expect"
            )
            .flatMap {
                $0.split(
                    separator: ","
                )
            }
            .map {
                $0.trimmingCharacters(
                    in: .whitespaces
                )
                .lowercased()
            }
            .filter {
                !$0.isEmpty
            }

            for value in values where value != "100-continue" {
                throw HTTPValidationError.unsupportedExpectation(
                    value
                )
            }

            return !values.isEmpty
                && version == HTTPConstants.httpVersion
        }
    }
}
