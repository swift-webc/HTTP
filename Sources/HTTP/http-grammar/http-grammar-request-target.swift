import Parsing

public extension HTTPGrammar {
    struct RequestTarget: Parser {
        /// The four request-target forms of RFC 9112 §3.2, recognized syntactically.
        /// Which form a method may use is policy, applied by `HTTPRequest.Validator`.
        public enum Form:
            Sendable,
            Equatable
        {
            /// `/path?query`
            case origin

            /// `scheme://authority/path?query`; `path` and `query` come from after the authority.
            case absolute(
                scheme: String,
                authority: String
            )

            /// `host:port`, used only by `CONNECT`.
            case authority

            /// `*`, used only by server-wide `OPTIONS`.
            case asterisk
        }

        public struct Output:
            Sendable,
            Equatable
        {
            public let raw: String
            public let form: Form
            public let path: HTTPPath
            public let query: HTTPQuery?

            public init(
                raw: String
            ) {
                self.raw = raw

                let form = Self.form(
                    of: raw
                )

                self.form = form

                let pathAndQuery: String

                switch form {
                case .origin:
                    pathAndQuery = raw

                case .absolute(let scheme, let authority):
                    let rest = raw.dropFirst(
                        scheme.count + 3 + authority.count
                    )

                    pathAndQuery = rest.isEmpty || rest.first == "?"
                        ? "/" + rest
                        : String(
                            rest
                        )

                case .authority,
                     .asterisk:
                    self.path = HTTPPath(
                        raw: raw
                    )
                    self.query = nil

                    return
                }

                guard let queryIndex =
                    pathAndQuery.firstIndex(
                        of: "?"
                    )
                else {
                    self.path =
                        HTTPPath(
                            raw: String(
                                pathAndQuery
                            )
                        )

                    self.query = nil

                    return
                }

                self.path =
                    HTTPPath(
                        raw:
                            String(
                                pathAndQuery[..<queryIndex]
                            )
                    )

                self.query =
                    HTTPQuery(
                        raw:
                            String(
                                pathAndQuery[
                                    pathAndQuery.index(
                                        after: queryIndex
                                    )...
                                ]
                            )
                    )
            }

            /// The path and query as an origin-form target (`/a?b`), whatever form was received.
            public var originForm: String {
                guard let query else {
                    return path.raw
                }

                return path.raw + "?" + query.raw
            }

            private static func form(
                of raw: String
            ) -> Form {
                if raw == "*" {
                    return .asterisk
                }

                if raw.first == "/" {
                    return .origin
                }

                if let separator = raw.range(
                    of: "://"
                ) {
                    let scheme = raw[..<separator.lowerBound]

                    if isScheme(
                        scheme
                    ) {
                        let afterScheme = raw[separator.upperBound...]

                        let authorityEnd = afterScheme.firstIndex {
                            $0 == "/" || $0 == "?" || $0 == "#"
                        } ?? afterScheme.endIndex

                        return .absolute(
                            scheme: String(
                                scheme
                            ),
                            authority: String(
                                afterScheme[..<authorityEnd]
                            )
                        )
                    }
                }

                return .authority
            }

            /// `scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." )` (RFC 3986 §3.1).
            private static func isScheme(
                _ value: Substring
            ) -> Bool {
                func isLetter(
                    _ scalar: Unicode.Scalar
                ) -> Bool {
                    ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
                }

                guard let first = value.unicodeScalars.first,
                      isLetter(first)
                else {
                    return false
                }

                return value.unicodeScalars.allSatisfy {
                    isLetter($0)
                        || ("0"..."9").contains($0)
                        || $0 == "+"
                        || $0 == "-"
                        || $0 == "."
                }
            }
        }

        public init() {}

        public func parse(
            _ cursor: Cursor
        ) -> ParseResult<Output> {
            let parser =
                TakeWhile(
                    where: {
                        !$0.isWhitespace
                    },
                    minimumCount: 1,
                    expectation:
                        "HTTP request target"
                )

            switch parser.parse(
                cursor
            ) {
            case .failure(
                let diagnostic
            ):
                return .failure(
                    diagnostic
                )

            case .success(
                let raw,
                let next
            ):
                return .success(
                    Output(
                        raw: raw
                    ),
                    next
                )
            }
        }

        public static func parse(
            _ input: String
        ) -> Output? {
            let parser =
                RequestTarget()
                    .skip(
                        EndOfInput()
                    )

            switch parser.parse(
                Cursor(
                    input
                )
            ) {
            case .success(
                let output,
                _
            ):
                return output

            case .failure:
                return nil
            }
        }
    }
}
