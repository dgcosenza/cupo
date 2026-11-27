/// What the Overview shows in place of its summary and cards: a spinner until the saved agents have been read, the empty
/// state when there are none, and otherwise the agents. Until the model has loaded it cannot know whether any exist, so
/// the empty state is never chosen before then.
enum OverviewContent: Equatable {
    /// The saved agents have not been read yet.
    case loading
    /// The agents have been read and there are none.
    case empty
    /// At least one agent to show.
    case agents

    /// The content for a model that has, or has not, finished loading, with `accountCount` agents.
    static func make(hasLoaded: Bool, accountCount: Int) -> OverviewContent {
        guard hasLoaded else { return .loading }
        return accountCount == 0 ? .empty : .agents
    }
}
