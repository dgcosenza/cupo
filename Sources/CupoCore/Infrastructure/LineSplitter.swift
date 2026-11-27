import Foundation

/// Splits a child’s stdout into lines and finishes at the first line for which `isComplete` is `true`.
///
/// The completing line is kept and nothing after it is read. A trailing carriage return is removed,
/// so CRLF output yields the same lines as LF output. Collection also finishes once `limit` bytes have
/// arrived, so a child that never completes its conversation cannot exhaust memory.
/// Invariant: `pending`, `lines`, `bytesReceived` and `finished` are accessed only under `lock`.
final class LineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private let isComplete: @Sendable (String) -> Bool
    private let onFinished: @Sendable () -> Void
    private var pending = Data()
    private var lines: [String] = []
    private var bytesReceived = 0
    private var finished = false

    /// `onFinished` is called exactly once, when the conversation ends for any reason.
    init(limit: Int, isComplete: @escaping @Sendable (String) -> Bool, onFinished: @escaping @Sendable () -> Void) {
        self.limit = limit
        self.isComplete = isComplete
        self.onFinished = onFinished
    }

    /// Consumes a chunk of stdout, in arrival order. Input past `limit` is dropped, so the cap is exact.
    func feed(_ chunk: Data) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        // Not finished means fewer than `limit` bytes have arrived, so the budget is at least one byte.
        let accepted = chunk.prefix(limit - bytesReceived)
        bytesReceived += accepted.count
        pending.append(accepted)
        if takeCompleteLines() || bytesReceived >= limit {
            finished = true
        }
        let justFinished = finished
        lock.unlock()
        if justFinished {
            onFinished()
        }
    }

    /// Called when stdout ended. An unterminated remainder counts as the last line.
    func finishInput() {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        if !pending.isEmpty {
            lines.append(text(of: pending))
            pending = Data()
        }
        finished = true
        lock.unlock()
        onFinished()
    }

    /// Every line read so far, oldest first.
    func collectedLines() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    /// Moves complete lines out of `pending`. Returns `true` when one of them completed the conversation. The caller holds `lock`.
    private func takeCompleteLines() -> Bool {
        var start = pending.startIndex
        var completed = false
        while let newline = pending[start...].firstIndex(of: UInt8(ascii: "\n")) {
            let line = text(of: pending[start..<newline])
            lines.append(line)
            start = pending.index(after: newline)
            if isComplete(line) {
                completed = true
                break
            }
        }
        pending = Data(pending[start...])
        return completed
    }

    private func text(of bytes: some DataProtocol) -> String {
        var line = String(decoding: bytes, as: UTF8.self)
        if line.hasSuffix("\r") {
            line.removeLast()
        }
        return line
    }
}
