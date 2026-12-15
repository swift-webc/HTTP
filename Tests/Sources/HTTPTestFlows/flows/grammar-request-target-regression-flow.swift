import HTTP
import URI
import TestFlows

extension HTTPFlowSuite {
    static let httpRequestTargetGrammarRegressionFlow = TestFlow(
        "http.grammar.request-target.regression",
        title: "HTTPRequestTarget parses request-target structure without applying HTTP policy",
        tags: [
            "http",
            "grammar",
            "request-target",
            "parsing",
            "regression",
        ]
    ) {
        Step("request-target grammar retains an ordinary path") {
            let output = try HTTPRequestTarget(
                "/auth/session"
            )

            try Expect.equal(
                output.raw,
                "/auth/session",
                "request-target.raw"
            )

            try Expect.equal(
                output.path.raw,
                "/auth/session",
                "request-target.path"
            )

            try Expect.isNil(
                output.query?.raw,
                "request-target.query-absent"
            )
        }

        Step("request-target grammar separates query while preserving raw target") {
            let output = try HTTPRequestTarget(
                "/search?q=dog%20training&page=2"
            )

            try Expect.equal(
                output.raw,
                "/search?q=dog%20training&page=2",
                "request-target.query.raw"
            )

            try Expect.equal(
                output.path.raw,
                "/search",
                "request-target.query.path"
            )

            try Expect.equal(
                output.query?.raw,
                "q=dog%20training&page=2",
                "request-target.query.value"
            )
        }

        Step("request-target grammar splits only the first query separator") {
            let output = try HTTPRequestTarget(
                "/search?first?second"
            )

            try Expect.equal(
                output.path.raw,
                "/search",
                "request-target.first-separator.path"
            )

            try Expect.equal(
                output.query?.raw,
                "first?second",
                "request-target.first-separator.query"
            )
        }

        Step("request-target grammar retains an explicitly empty query") {
            let output = try HTTPRequestTarget(
                "/search?"
            )

            try Expect.equal(
                output.path.raw,
                "/search",
                "request-target.empty-query.path"
            )

            try Expect.equal(
                output.query?.raw,
                "",
                "request-target.empty-query.value"
            )
        }

        Step("request-target grammar does not apply origin-form or ambiguity policy") {
            let asterisk = try HTTPRequestTarget(
                "*"
            )

            let authority = try HTTPRequestTarget(
                "example.com:443"
            )

            let ambiguous = try HTTPRequestTarget(
                "/a//b"
            )

            try Expect.equal(
                asterisk.raw,
                "*",
                "request-target.policy.asterisk"
            )

            try Expect.equal(
                asterisk.path,
                HTTPPath.empty,
                "request-target.asterisk.empty-path"
            )

            try Expect.equal(
                authority.path,
                HTTPPath.empty,
                "request-target.authority.empty-path"
            )

            try Expect.equal(
                authority.raw,
                "example.com:443",
                "request-target.policy.authority"
            )

            try Expect.equal(
                ambiguous.raw,
                "/a//b",
                "request-target.policy.ambiguous"
            )
        }

        Step("request targets refuse fragments, bytes outside visible ASCII and broken authorities") {
            for target in [
                "/a#b",
                "/a b",
                "/caf\u{E9}",
                "",
                "http://exa|mple.com/",
                "exa|mple.com",
            ] {
                try Expect.throwsError(
                    "request-target.rejects \(target.debugDescription)"
                ) {
                    _ = try HTTPRequestTarget(
                        target
                    )
                }
            }

            let bare = try HTTPRequestTarget(
                "example.com"
            )

            try Expect.equal(
                bare.form,
                .authority(try URI.Authority("example.com")),
                "request-target.bare-name-is-authority-form"
            )

            let absolute = try HTTPRequestTarget(
                "HTTP://Example.com:8080?x=1"
            )

            try Expect.equal(
                absolute.path.raw,
                "/",
                "request-target.absolute.empty-path-is-root"
            )

            try Expect.equal(
                absolute.query?.raw,
                "x=1",
                "request-target.absolute.query"
            )

            guard case .absolute(let scheme, let authority) = absolute.form else {
                throw HTTPRequestTargetTestError.notAbsolute
            }

            try Expect.equal(
                scheme,
                .http,
                "request-target.absolute.scheme-lowercased"
            )

            try Expect.equal(
                authority.port?.raw,
                8080,
                "request-target.absolute.port"
            )
        }

        Step("route paths encode text into a valid path") {
            try Expect.equal(
                HTTPPath(encoding: "/health").raw,
                "/health",
                "path.encoding.plain"
            )

            try Expect.equal(
                HTTPPath(encoding: "//health").raw,
                "/health",
                "path.encoding.leading-slashes"
            )

            try Expect.equal(
                HTTPPath(encoding: "docs/").raw,
                "/docs/",
                "path.encoding.trailing-slash"
            )

            try Expect.equal(
                HTTPPath(encoding: "/caf\u{E9} a?b#c%zz%41").raw,
                "/caf%C3%A9%20a%3Fb%23c%25zz%41",
                "path.encoding.escapes"
            )

            try Expect.equal(
                HTTPPath(components: []).raw,
                "/",
                "path.components.empty-is-root"
            )

            try Expect.equal(
                HTTPPath(components: ["auth", "login"]).raw,
                "/auth/login",
                "path.components.joined"
            )

            try Expect.equal(
                try HTTPPath("/v1").appending(try HTTPPath("/items")).raw,
                "/v1/items",
                "path.appending"
            )

            try Expect.equal(
                try HTTPPath("/v1").appending(.root).raw,
                "/v1",
                "path.appending.root"
            )
        }

        Step("standalone request-target grammar requires exactly one complete token") {
            try Expect.isNil(
                HTTPGrammar.RequestTarget.parse(
                    ""
                ),
                "request-target.empty"
            )

            try Expect.isNil(
                HTTPGrammar.RequestTarget.parse(
                    "/first second"
                ),
                "request-target.space"
            )

            try Expect.isNil(
                HTTPGrammar.RequestTarget.parse(
                    "/first\tsecond"
                ),
                "request-target.tab"
            )
        }
    }
}

private enum HTTPRequestTargetTestError: Error {
    case notAbsolute
}
