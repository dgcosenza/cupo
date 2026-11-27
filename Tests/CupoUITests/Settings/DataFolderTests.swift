import Foundation
import Testing
@testable import CupoUI

@Suite("Data folder")
struct DataFolderTests {
    private let folder = URL(fileURLWithPath: "/Users/tester/Library/Application Support/Cupo", isDirectory: true)

    @Test("The data folder is never revealed in demo mode")
    func dataFolderAvailability() {
        #expect(DataFolder.isAvailable(isDemo: false))
        #expect(!DataFolder.isAvailable(isDemo: true))
    }

    @Test("Finder selects the folder itself once it exists")
    func existingFolder() {
        #expect(DataFolder.target(for: folder, exists: { _ in true }) == folder)
    }

    @Test("Until the first save the folder does not exist, so its parent is selected instead")
    func missingFolder() {
        let target = DataFolder.target(for: folder, exists: { _ in false })
        #expect(target?.path == "/Users/tester/Library/Application Support")
    }

    @Test("A storage with no folder reveals nothing")
    func noFolder() {
        #expect(DataFolder.target(for: nil, exists: { _ in true }) == nil)
    }
}
