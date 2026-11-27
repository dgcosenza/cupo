import Foundation
import Testing
@testable import CupoCore

@Suite struct SeverityTests {
    @Test func levelsBeginAtTheirThresholds() {
        let cases: [(fraction: Double, expected: Severity)] = [
            (0.0, .normal), (0.5999, .normal),
            (0.60, .elevated), (0.7999, .elevated),
            (0.80, .warning), (0.8999, .warning),
            (0.90, .critical), (0.9949, .critical),
            (0.995, .exhausted), (1.0, .exhausted),
        ]
        for testCase in cases {
            #expect(Severity(usedFraction: testCase.fraction) == testCase.expected, "fraction \(testCase.fraction)")
        }
    }

    @Test func outOfRangeValuesAreClampedToTheScale() {
        #expect(Severity(usedFraction: -0.3) == .normal)
        #expect(Severity(usedFraction: 1.7) == .exhausted)
        #expect(Severity(usedFraction: .infinity) == .exhausted)
        #expect(Severity(usedFraction: -.infinity) == .normal)
    }

    @Test func notANumberCountsAsUnused() {
        #expect(Severity(usedFraction: .nan) == .normal)
    }

    @Test func ordersFromNormalToExhausted() {
        #expect(Severity.allCases == [.normal, .elevated, .warning, .critical, .exhausted])
        #expect(Severity.normal < Severity.elevated)
        #expect(Severity.warning < Severity.critical)
        #expect(Severity.critical < Severity.exhausted)
        #expect(max(Severity.elevated, Severity.warning) == .warning)
        #expect(!(Severity.exhausted < Severity.normal))
    }
}
