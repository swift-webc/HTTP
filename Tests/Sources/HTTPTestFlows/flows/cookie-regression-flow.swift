import Foundation
import HTTP
import TestFlows

extension HTTPFlowSuite {
    static var httpCookieRegressionFlow: TestFlow {
        TestFlow(
            "http-cookies",
            tags: ["http", "cookie"]
        ) {
            Step("Set-Cookie renders every attribute") {
                let cookie = try HTTPSetCookie(
                    name: HTTPCookieName("__Host-session"),
                    value: "abc_DEF-123",
                    maxAge: 600,
                    sameSite: .lax
                )
                try Expect.equal(
                    cookie.headerValue,
                    "__Host-session=abc_DEF-123; Path=/; Max-Age=600; Secure; HttpOnly; SameSite=Lax",
                    "cookie.header"
                )
                try Expect.equal(
                    cookie.expired().headerValue,
                    "__Host-session=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Lax",
                    "cookie.expired"
                )
            }

            Step("prefix and SameSite rules are enforced") {
                try Expect.throwsError("cookie.host-not-secure") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("__Host-x"), value: "1", secure: false)
                }
                try Expect.throwsError("cookie.host-with-domain") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("__Host-x"), value: "1", domain: "example.com")
                }
                try Expect.throwsError("cookie.host-path") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("__Host-x"), value: "1", path: "/app")
                }
                try Expect.throwsError("cookie.secure-prefix") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("__Secure-x"), value: "1", secure: false)
                }
                try Expect.throwsError("cookie.samesite-none") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("x"), value: "1", secure: false, sameSite: HTTPCookieSameSite.none)
                }
                try Expect.throwsError("cookie.value") {
                    _ = try HTTPSetCookie(name: HTTPCookieName("x"), value: "a;b")
                }
                try Expect.throwsError("cookie.name") {
                    _ = try HTTPCookieName("bad name")
                }
            }

            Step("Cookie headers parse, first value wins, junk is skipped") {
                var headers = HTTPHeaders()
                headers.append("Cookie", "__Host-session=one; theme=\"dark\"; broken; bad name=x")
                headers.append("Cookie", "__Host-session=two; other=v")

                let request = try HTTPRequest(method: .get, target: "/", headers: headers)
                let cookies = request.cookies()

                try Expect.equal(request.cookie(try HTTPCookieName("__Host-session")), "one", "cookie.first-wins")
                try Expect.equal(cookies[try HTTPCookieName("theme")], "dark", "cookie.quoted")
                try Expect.equal(cookies[try HTTPCookieName("other")], "v", "cookie.second-header")
                try Expect.equal(cookies.count, 3, "cookie.count")
            }

            Step("several Set-Cookie headers stay separate") {
                let response = HTTPResponse(status: .ok).settingCookies([
                    try HTTPSetCookie(name: HTTPCookieName("a"), value: "1"),
                    try HTTPSetCookie(name: HTTPCookieName("b"), value: "2"),
                ])
                try Expect.equal(response.headers.values(for: "Set-Cookie").count, 2, "cookie.multiple")
            }
        }
    }
}
