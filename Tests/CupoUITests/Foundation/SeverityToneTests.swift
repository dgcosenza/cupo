import Testing
import CupoCore
@testable import CupoUI

@Suite("Severity tones and design tokens")
struct SeverityToneTests {
    @Test func eachSeverityHasItsPaletteFamily() {
        #expect(SeverityStyle.tone(for: .normal) == .green)
        #expect(SeverityStyle.tone(for: .elevated) == .yellow)
        #expect(SeverityStyle.tone(for: .warning) == .orange)
        #expect(SeverityStyle.tone(for: .critical) == .red)
        #expect(SeverityStyle.tone(for: .exhausted) == .red)
    }

    @Test func usageAtTheThresholdsReachTheRightTone() {
        let cases: [(used: Double, tone: SeverityStyle.Tone)] = [
            (0.0, .green), (0.59, .green), (0.6, .yellow), (0.79, .yellow),
            (0.8, .orange), (0.89, .orange), (0.9, .red), (0.994, .red), (0.995, .red), (1.0, .red),
        ]
        for testCase in cases {
            let severity = Severity(usedFraction: testCase.used)
            #expect(SeverityStyle.tone(for: severity) == testCase.tone, "used \(testCase.used)")
        }
    }

    @Test func spacingFollowsTheDesignScale() {
        let scale = [Theme.Spacing.xxs, Theme.Spacing.xs, Theme.Spacing.s, Theme.Spacing.m, Theme.Spacing.l, Theme.Spacing.xl]
        #expect(scale == [4, 8, 12, 16, 20, 24])
    }

    @Test func cardTokensMatchTheDesignSpecification() {
        #expect(Theme.cardCornerRadius == 16)
        #expect(Theme.cardPadding == 16)
        #expect(Theme.gridGutter == 16)
        #expect(Theme.cardShadowRadius == 6)
        #expect(Theme.cardHoverShadowRadius == 10)
        #expect(Theme.cardShadowOpacity == 0.08)
        #expect(Theme.disabledWindowOpacity == 0.4)
    }
}
