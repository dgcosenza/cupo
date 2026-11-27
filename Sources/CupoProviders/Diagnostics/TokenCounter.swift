import Foundation
import CupoCore

/// Counts the tokens that one agent’s session logs record. `TokenLedger` is the counter the app uses; the probe gives it an
/// in-memory storage, and the probe’s tests give the probe a stand-in that reports a backlog.
protocol TokenCounter: Sendable {
    /// The tokens processed in each interval, in the order given, or `nil` while a backlog is still being read or when
    /// nothing can be read.
    func tallies(for account: AgentAccount, reader: any TokenLogReader, intervals: [DateInterval]) async -> [TokenTally]?
}

extension TokenLedger: TokenCounter {}
