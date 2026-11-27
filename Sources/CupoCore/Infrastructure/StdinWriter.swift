import Foundation

/// Writes to a child’s stdin on a serial queue, so a write that waits for a full pipe never blocks the caller.
///
/// Writes are ordered and close comes after every queued write. `F_SETNOSIGPIPE` makes a write to a child
/// that already exited fail with `EPIPE` instead of killing the app with SIGPIPE.
/// Invariant: `isOpen` is guarded by `lock`, and writes and the close run in order on the serial `queue`.
final class StdinWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "net.fnxlabs.cupo.stdin-writer")
    private let fileDescriptor: Int32
    private let closed = CompletionGate<Void>()
    private var isOpen = true

    /// Takes ownership of the write end of the child’s stdin pipe.
    init(fileDescriptor: Int32) {
        self.fileDescriptor = fileDescriptor
        _ = fcntl(fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    /// Queues `data` to be written after everything queued before it.
    func send(_ data: Data) {
        queue.async {
            self.writeAll(data)
        }
    }

    /// Queues the close after every pending write. Use `waitClosed` to learn when it happened.
    func close() {
        queue.async {
            self.closeDescriptor()
        }
    }

    /// Suspends until the descriptor has been closed. Only completes after `close` was called.
    func waitClosed() async {
        await closed.wait()
    }

    private func writeAll(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard isOpen else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let written = Darwin.write(fileDescriptor, base + offset, raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return
                }
                offset += written
            }
        }
    }

    private func closeDescriptor() {
        lock.lock()
        if isOpen {
            isOpen = false
            _ = Darwin.close(fileDescriptor)
        }
        lock.unlock()
        closed.resolve(())
    }
}
