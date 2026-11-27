import Foundation

/// An exclusive, non-blocking lock on a file inside the data folder, held for as long as the object lives.
///
/// Two running copies of Cupo must not share one folder: each would rewrite whole documents from its own memory.
/// The operating system drops the lock when the process exits, so a crashed copy never leaves it behind.
/// Invariant: `descriptor` and `path` are immutable after initialization, so there is no mutable state to guard.
final class FolderLock: @unchecked Sendable {
    /// The result of an attempt to take the lock.
    enum Outcome {
        case acquired(FolderLock)
        /// Another running process holds the lock.
        case heldElsewhere
        /// The lock file could not be created or locked for another reason. The folder is not treated as held.
        case unavailable
    }

    /// The lock file’s name inside the data folder.
    static let fileName = "cupo.lock"

    private let descriptor: Int32
    /// The path of the lock file the descriptor was opened from.
    private let path: String

    private init(descriptor: Int32, path: String) {
        self.descriptor = descriptor
        self.path = path
    }

    /// Tries to take the lock on the file in `folder`. The folder must already exist.
    static func acquire(in folder: URL) -> Outcome {
        let path = folder.appendingPathComponent(fileName).path
        let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return .unavailable }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let reason = errno
            close(descriptor)
            return reason == EWOULDBLOCK ? .heldElsewhere : .unavailable
        }
        return .acquired(FolderLock(descriptor: descriptor, path: path))
    }

    /// `true` when the lock file at its path is no longer the file this lock holds. That happens when the data folder was
    /// removed and created again, so the lock now guards a folder that another copy may have claimed.
    func isStale() -> Bool {
        var held = stat()
        guard fstat(descriptor, &held) == 0 else { return true }
        var current = stat()
        guard stat(path, &current) == 0 else { return true }
        return held.st_dev != current.st_dev || held.st_ino != current.st_ino
    }

    deinit {
        close(descriptor)
    }
}
