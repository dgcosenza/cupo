import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Automatic window titles")
struct ManualWindowTitleTests {
    @Test("A custom length names itself in hours, or in days when it is a whole number of days")
    func customTitles() {
        #expect(ManualWindowTitle.custom(hours: 7) == "7-hour window")
        #expect(ManualWindowTitle.custom(hours: 1) == "1-hour window")
        #expect(ManualWindowTitle.custom(hours: 24) == "1-day window")
        #expect(ManualWindowTitle.custom(hours: 48) == "2-day window")
        #expect(ManualWindowTitle.custom(hours: 8_760) == "365-day window")
    }

    @Test("The titles the editor writes are automatic, with or without surrounding space")
    func writtenTitlesAreAutomatic() {
        for title in ["5-hour window", "Daily", "Weekly", "Monthly", "1-hour window", "7-hour window", "1-day window",
                      "365-day window", "  Weekly  "] {
            #expect(ManualWindowTitle.isAutomatic(title), "\(title) should be automatic")
        }
    }

    @Test("A blank title is automatic, so a window that has no name takes the length’s title")
    func blankIsAutomatic() {
        #expect(ManualWindowTitle.isAutomatic(""))
        #expect(ManualWindowTitle.isAutomatic("   "))
    }

    @Test("A title the user wrote is never automatic, even when it looks like a length")
    func typedTitlesAreNotAutomatic() {
        for title in ["Gym limit", "Weekly limit", "Weekly window", "Claude weekly", "5-hour"] {
            #expect(ManualWindowTitle.isAutomatic(title) == false, "\(title) should be kept")
        }
    }

    @Test("A title is automatic only when the editor would write it for some length it accepts")
    func onlyProducibleTitlesAreAutomatic() {
        // 24 hours is written "1-day window", so "24-hour window" is one the editor never writes.
        #expect(ManualWindowTitle.isAutomatic("24-hour window") == false)
        // 8760 hours is written "365-day window", and 366 days is beyond the longest length the editor accepts.
        #expect(ManualWindowTitle.isAutomatic("8760-hour window") == false)
        #expect(ManualWindowTitle.isAutomatic("366-day window") == false)
        #expect(ManualWindowTitle.isAutomatic("0-hour window") == false)
    }

    @Test("A preset length gives a window its preset title when the window’s title was automatic")
    func presetGivesItsTitle() {
        var window = ManualWindow(title: "1-hour window", kind: .custom, periodSeconds: 3_600, anchor: editorTestNow)
        ManualWindowEdit.applyPreset(.thirtyDays, to: &window, now: editorTestNow)
        #expect(window.title == "Monthly")
        #expect(window.kind == .monthly)
    }

    @Test("A window with no name takes the title of the length it is given")
    func blankTitleTakesTheLength() {
        var window = ManualWindow(title: "", kind: .custom, periodSeconds: 3_600, anchor: editorTestNow)
        ManualWindowEdit.applyPreset(.sevenDays, to: &window, now: editorTestNow)
        #expect(window.title == "Weekly")
        ManualWindowEdit.setCustomHours(2, on: &window, now: editorTestNow)
        #expect(window.title == "2-hour window")
    }

    @Test("Each length change re-titles the window while the title stays automatic")
    func repeatedChangesKeepFollowing() {
        var window = ManualWindow(title: "5-hour window", kind: .fiveHour, periodSeconds: 18_000, anchor: editorTestNow)
        ManualWindowEdit.setCustomHours(3, on: &window, now: editorTestNow)
        #expect(window.title == "3-hour window")
        ManualWindowEdit.applyPreset(.oneDay, to: &window, now: editorTestNow)
        #expect(window.title == "Daily")
        ManualWindowEdit.setCustomHours(48, on: &window, now: editorTestNow)
        #expect(window.title == "2-day window")
    }

    @Test("A length the window already has leaves its title alone, whatever the title is")
    func unchangedLengthKeepsTheTitle() {
        var window = ManualWindow(title: "5-hour window", kind: .fiveHour, periodSeconds: 18_000, anchor: editorTestNow)
        window.title = "Renamed"
        ManualWindowEdit.applyPreset(.fiveHours, to: &window, now: editorTestNow)
        #expect(window.title == "Renamed")
        ManualWindowEdit.setCustomHours(5, on: &window, now: editorTestNow)
        #expect(window.title == "Renamed")
    }

    @Test("Custom hours equal to the current length keep the title the user chose")
    func customHoursOfTheCurrentLengthKeepTheTitle() {
        var window = ManualWindow(title: "Gym limit", kind: .daily, periodSeconds: 86_400, anchor: editorTestNow)
        ManualWindowEdit.setCustomHours(24, on: &window, now: editorTestNow)
        #expect(window.title == "Gym limit")
    }
}
