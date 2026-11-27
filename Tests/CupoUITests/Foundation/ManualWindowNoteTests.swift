import Testing
import CupoCore
@testable import CupoUI

@Suite("Hand-maintained window note")
struct ManualWindowNoteTests {
    @Test("The interface reads the sentence that Core writes for a window never entered, so one text serves both")
    func sameSentenceAsCore() {
        #expect(ManualWindowNote.notEntered == WindowNotes.notEntered)
    }

    @Test("A window is never entered when its reading is missing; the note alone does not decide it")
    func recognisesTheReading() {
        var window = QuotaWindow(id: "manual:1", kind: .weekly, title: "Weekly", usedFraction: 0,
                                 note: WindowNotes.notEntered, reading: .missing)
        #expect(ManualWindowNote.isNotEntered(window))
        window.reading = .current
        #expect(ManualWindowNote.isNotEntered(window) == false)
        window.reading = .outdated
        #expect(ManualWindowNote.isNotEntered(window) == false)
    }
}
