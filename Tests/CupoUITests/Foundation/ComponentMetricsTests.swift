import CoreGraphics
import Testing
import CupoCore
@testable import CupoUI

@Suite("Ring label metrics")
struct RingLabelMetricsTests {
    @Test func strokeScalesWithTheRingWithinItsLimits() {
        #expect(RingLabelMetrics(ringSize: 16).lineWidth == 3)
        #expect(abs(RingLabelMetrics(ringSize: 56).lineWidth - 5.88) < 1e-6)
        #expect(abs(RingLabelMetrics(ringSize: 72).lineWidth - 7.56) < 1e-6)
        #expect(abs(RingLabelMetrics(ringSize: 112).lineWidth - 11.76) < 1e-6)
        #expect(RingLabelMetrics(ringSize: 400).lineWidth == 12)
    }

    @Test func numeralsGrowWithTheRing() {
        #expect(abs(RingLabelMetrics(ringSize: 56).valueSize - 14) < 1e-6)
        #expect(abs(RingLabelMetrics(ringSize: 112).valueSize - 28) < 1e-6)
        #expect(RingLabelMetrics(ringSize: 56).valueSize < RingLabelMetrics(ringSize: 72).valueSize)
    }

    @Test func captionsStayWithinTheirLimits() {
        #expect(RingLabelMetrics(ringSize: 56).captionSize == 9.5)
        #expect(RingLabelMetrics(ringSize: 112).captionSize == 13)
    }

    @Test func theLabelKeepsClearOfTheTrackAtEverySize() {
        for size: CGFloat in [56, 72, 112] {
            let metrics = RingLabelMetrics(ringSize: size)
            // The inset is more than the stroke, so the label never sits on the track.
            #expect(metrics.labelInset > metrics.lineWidth, "ring \(size)")
            // A label may use at most 62% of the ring’s side. A four-character numeral then shrinks a little rather
            // than touching the track at its top corners.
            #expect(metrics.labelWidth <= 0.62 * size, "ring \(size)")
            #expect(metrics.labelWidth > 0.5 * size, "ring \(size)")
        }
    }

    @Test func theLabelWidthIsTheRingLessBothInsets() {
        let metrics = RingLabelMetrics(ringSize: 56)
        #expect(abs(metrics.labelWidth - (56 - 2 * metrics.labelInset)) < 1e-9)
    }
}

@Suite("Plan badge speech")
struct PlanBadgeSpeechTests {
    @Test func aPlanIsSpokenWithTheWordPlan() {
        #expect(PlanBadge.spokenLabel(for: "Max") == "Max plan")
        #expect(PlanBadge.spokenLabel(for: "SuperGrok") == "SuperGrok plan")
    }
}

@Suite("Bar fill geometry and unit fractions")
struct BarAndFractionTests {
    @Test func theFillIsTheUsedShareOfTheTrack() {
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: 0.5) == 100)
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: 0) == 0)
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: 1) == 200)
    }

    @Test func aFractionOutsideTheScaleIsClampedAndNaNCountsAsEmpty() {
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: 1.7) == 200)
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: -0.3) == 0)
        #expect(BarGeometry.fillWidth(total: 200, usedFraction: .nan) == 0)
    }

    @Test func noTrackMeansNoFill() {
        #expect(BarGeometry.fillWidth(total: 0, usedFraction: 0.5) == 0)
        #expect(BarGeometry.fillWidth(total: -5, usedFraction: 0.5) == 0)
        #expect(BarGeometry.fillWidth(total: .nan, usedFraction: 0.5) == 0)
    }

    @Test func unitFractionClampsEveryValue() {
        #expect(UnitFraction.clamped(0.4) == 0.4)
        #expect(UnitFraction.clamped(-1) == 0)
        #expect(UnitFraction.clamped(3) == 1)
        #expect(UnitFraction.clamped(.nan) == 0)
    }
}

@Suite("Status symbols and badges")
struct StatusAndBadgeTests {
    @Test func aHealthyStatusHasNoSymbol() {
        #expect(StatusPresentation.symbolName(for: .ok) == nil)
    }

    @Test func eachProblemStatusHasItsSymbol() {
        #expect(StatusPresentation.symbolName(for: .needsAuthentication("Sign in.")) == "person.crop.circle.badge.exclamationmark")
        #expect(StatusPresentation.symbolName(for: .unavailable("No limits.")) == "minus.circle")
        #expect(StatusPresentation.symbolName(for: .failed("Timed out.")) == "exclamationmark.triangle.fill")
    }

    @Test func onlySignInAndFailureNeedTheUserToAct() {
        #expect(StatusPresentation.isAttention(.needsAuthentication("Sign in.")))
        #expect(StatusPresentation.isAttention(.failed("Timed out.")))
        #expect(!StatusPresentation.isAttention(.unavailable("No limits.")))
        #expect(!StatusPresentation.isAttention(.ok))
    }

    @Test func fullDiskAccessDetectionMatchesChromeBlockedStatuses() {
        #expect(StatusPresentation.needsFullDiskAccess(.unavailable("macOS is blocking Cupo from Chrome’s data. Turn on Full Disk Access for Cupo in System Settings.")))
        #expect(StatusPresentation.needsFullDiskAccess(.failed("Chrome's data cannot be opened.")))
        #expect(!StatusPresentation.needsFullDiskAccess(.unavailable("No limits.")))
        #expect(!StatusPresentation.needsFullDiskAccess(.ok))
    }

    @Test @MainActor func fullDiskAccessSettingsURLTargetsPrivacyAllFiles() {
        #expect(SystemSettingsLink.fullDiskAccessPaneURL?.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    @Test func aPlanBadgeShowsTheTrimmedName() {
        #expect(PlanBadge.label(for: " Pro ") == "Pro")
        #expect(PlanBadge.label(for: "SuperGrok") == "SuperGrok")
    }

    @Test func aBlankPlanBadgeIsNotShown() {
        #expect(PlanBadge.label(for: "") == nil)
        #expect(PlanBadge.label(for: "   ") == nil)
    }

    @Test func theRefreshArrowTurnsOnlyWhileRefreshingAndMotionIsAllowed() {
        let allowed = MotionPolicy(reduceMotion: false, isEnabled: true)
        #expect(SymbolMotionRole.refresh.keepsMoving(isActive: true, policy: allowed))
        #expect(!SymbolMotionRole.refresh.keepsMoving(isActive: false, policy: allowed))
        #expect(!SymbolMotionRole.refresh.keepsMoving(isActive: true, policy: MotionPolicy(reduceMotion: true, isEnabled: true)))
        #expect(!SymbolMotionRole.refresh.keepsMoving(isActive: true, policy: MotionPolicy(reduceMotion: false, isEnabled: false)))
    }
}
