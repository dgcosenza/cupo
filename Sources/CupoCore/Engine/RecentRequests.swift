import Foundation

/// The requests of one log file that the ledger remembers, each with the largest tally counted for it. A line of a remembered
/// request adds only what it raises that tally by, so a request counts its largest tally however its lines were read. At most
/// `limit` requests are remembered, and the oldest is forgotten first.
struct RecentRequests {
    private var requests: [String: TokenLedgerRequest] = [:]
    /// The identifiers in the order they were remembered, oldest first.
    private var order: [String] = []
    private let limit: Int

    /// Remembers `saved`, oldest first, within `limit`. A repeated identifier keeps its first entry, and every tally is held to
    /// the document’s count ceiling, so a damaged document cannot overflow a later sum.
    init(_ saved: [TokenLedgerRequest], limit: Int) {
        self.limit = max(0, limit)
        for entry in saved where requests[entry.id] == nil {
            requests[entry.id] = TokenLedgerRequest(id: entry.id, minute: entry.minute,
                                                    tally: TokenLedgerDocument.bounded(entry.tally))
            order.append(entry.id)
        }
        while order.count > self.limit {
            forgetOldest()
        }
    }

    /// The remembered request with `id`, or `nil` when it is not remembered.
    func request(_ id: String) -> TokenLedgerRequest? {
        requests[id]
    }

    /// Remembers a request that is not remembered yet, forgetting the oldest requests while more than `limit` are remembered.
    mutating func remember(_ request: TokenLedgerRequest) {
        requests[request.id] = request
        order.append(request.id)
        while order.count > limit {
            forgetOldest()
        }
    }

    /// Sets the largest tally counted for a remembered request. Does nothing for a request that is not remembered.
    mutating func update(_ id: String, tally: TokenTally) {
        requests[id]?.tally = tally
    }

    /// The remembered requests, oldest first, in the form the ledger document keeps them.
    var saved: [TokenLedgerRequest] {
        order.compactMap { requests[$0] }
    }

    private mutating func forgetOldest() {
        let oldest = order.removeFirst()
        requests[oldest] = nil
    }
}
