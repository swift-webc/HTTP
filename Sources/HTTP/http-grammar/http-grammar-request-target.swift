import Parsing

public extension HTTPGrammar {
    /// The request-target token of a request line: everything up to the next
    /// whitespace. `HTTPRequestTarget` parses the token into its form and parts.
    struct RequestTarget: Parser {
        public typealias Output = String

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
                    raw,
                    next
                )
            }
        }

        public static func parse(
            _ input: String
        ) -> String? {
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
