import Foundation

/// Lets a quit wait for the model to save its unsaved state, for at most a short budget, and then lets the quit go ahead.
/// The app answers `applicationShouldTerminate` with "terminate later" and replies through this, exactly once.
public enum QuitFlush {
    /// The longest a quit waits for the model’s saves. Two seconds: a quit that waits longer feels stuck to the person.
    public static let budget: Duration = .seconds(2)

    /// Runs `work`, then calls `reply`, or calls `reply` when `budget` has passed first; `work` then goes on in the background.
    /// `reply` is called once, whichever of the two comes first.
    @MainActor
    public static func run(
        work: @escaping @MainActor () async -> Void,
        budget: Duration = QuitFlush.budget,
        reply: @escaping @MainActor () -> Void
    ) {
        let gate = ReplyGate(reply: reply)
        Task { @MainActor in
            await work()
            gate.fire()
        }
        Task { @MainActor in
            try? await Task.sleep(for: budget)
            gate.fire()
        }
    }
}

/// Calls its reply at most once, however many of the racing paths reach it.
@MainActor
final class ReplyGate {
    private var reply: (@MainActor () -> Void)?

    init(reply: @escaping @MainActor () -> Void) {
        self.reply = reply
    }

    /// Calls the reply the first time, and does nothing afterwards.
    func fire() {
        guard let reply else { return }
        self.reply = nil
        reply()
    }
}
