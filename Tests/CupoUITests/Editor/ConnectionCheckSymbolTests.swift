import Testing
import CupoCore
@testable import CupoUI

@Suite("The symbol that ends a Test Connection")
struct ConnectionCheckSymbolTests {
    @Test("Windows found show a tick that bounces, and a failure shows a cross that wiggles")
    func tickAndCross() {
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.2)
        let ticked = ConnectionCheckSymbol.make(.finished(.windows([window])))
        #expect(ticked?.name == "checkmark.circle.fill")
        #expect(ticked?.role == .success)

        let crossed = ConnectionCheckSymbol.make(.finished(.failed(.needsAuthentication("Sign in."), hint: nil)))
        #expect(crossed?.name == "xmark.circle.fill")
        #expect(crossed?.role == .failure)
    }

    @Test("No symbol while the test runs or before it starts, and none when the sign-in reported no windows")
    func noSymbolWithoutAFinishedResult() {
        #expect(ConnectionCheckSymbol.make(.idle) == nil)
        #expect(ConnectionCheckSymbol.make(.testing) == nil)
        #expect(ConnectionCheckSymbol.make(.finished(.noWindows)) == nil)
    }
}
