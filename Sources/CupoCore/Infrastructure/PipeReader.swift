import Foundation

/// Drains one pipe on a dispatch source, so a child that writes a lot never blocks on a full pipe.
///
/// Up to `collectLimit` bytes are kept; anything beyond is read and discarded. The file
/// descriptor is closed in the cancel handler, which runs after the last read, so a read
/// can never race with the close. Calling `forceEnd` cancels the source.
/// Invariant: `collected` is guarded by `lock` and the source's reads run on its one serial queue.
final class PipeReader: @unchecked Sendable {
    private static let chunkSize = 64 * 1024

    private let lock = NSLock()
    private let fileDescriptor: Int32
    private let source: DispatchSourceRead
    private let collectLimit: Int
    private let onChunk: @Sendable (Data) -> Void
    private let ended = CompletionGate<Void>()
    private var collected = Data()

    /// Starts reading immediately. `onChunk` receives every chunk in arrival order.
    init(fileDescriptor: Int32, collectLimit: Int, onChunk: @escaping @Sendable (Data) -> Void) {
        self.fileDescriptor = fileDescriptor
        self.collectLimit = collectLimit
        self.onChunk = onChunk
        let queue = DispatchQueue(label: "net.fnxlabs.cupo.pipe-reader")
        source = DispatchSource.makeReadSource(fileDescriptor: fileDescriptor, queue: queue)
        let gate = ended
        let descriptor = fileDescriptor
        source.setEventHandler { [weak self] in
            self?.readAvailable()
        }
        source.setCancelHandler {
            close(descriptor)
            gate.resolve(())
        }
        source.resume()
    }

    /// The bytes kept so far. Complete once `waitForEnd` has returned.
    func output() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return collected
    }

    /// Suspends until the pipe reached end-of-file, or until `forceEnd` closed it.
    func waitForEnd() async {
        await ended.wait()
    }

    /// Stops reading and closes the descriptor. Safe to call more than once.
    func forceEnd() {
        source.cancel()
    }

    private func readAvailable() {
        var buffer = [UInt8](repeating: 0, count: Self.chunkSize)
        let count = buffer.withUnsafeMutableBytes { raw in
            read(fileDescriptor, raw.baseAddress, raw.count)
        }
        if count > 0 {
            let chunk = Data(buffer[0..<count])
            keep(chunk)
            onChunk(chunk)
        } else if count < 0 && (errno == EINTR || errno == EAGAIN) {
            return
        } else {
            source.cancel()
        }
    }

    private func keep(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        let room = collectLimit - collected.count
        guard room > 0 else { return }
        collected.append(chunk.prefix(room))
    }
}
