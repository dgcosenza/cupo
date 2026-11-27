import Foundation

extension Array {
    /// Moves the elements at `source` so that they sit immediately before the element that was at
    /// `destination` in the original array (`count` appends them at the end). This is the behaviour of
    /// SwiftUI’s `move(fromOffsets:toOffset:)`, implemented here because Core does not import SwiftUI.
    /// Offsets outside the array are ignored and `destination` is clamped to `0...count`.
    mutating func cupoMove(fromOffsets source: IndexSet, toOffset destination: Int) {
        let offsets = source.filter { $0 >= 0 && $0 < count }
        guard !offsets.isEmpty else { return }
        let target = Swift.min(Swift.max(destination, 0), count)
        let moving = offsets.map { self[$0] }
        // Removing the moved elements that lie before the target shifts the insertion point left by that many.
        let insertionIndex = target - offsets.filter { $0 < target }.count
        for offset in offsets.reversed() {
            remove(at: offset)
        }
        insert(contentsOf: moving, at: insertionIndex)
    }
}
