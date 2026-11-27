import Foundation
import CupoCore

/// The agents of a window group, where the provider names them in a fact of the same label. Antigravity reports, for
/// example, the fact "Gemini Models" with the models that family runs. The group heading shows those names, so the
/// detail does not repeat them as facts.
enum WindowGroupFamily {
    /// A group heading: the group's name and, when a fact of that name exists, the agents the fact names.
    struct Heading: Equatable {
        let name: String
        /// The trimmed value of the fact labelled `name`, or `nil` when there is no such fact or its value is blank.
        let members: String?
    }

    /// The heading of the group `name`, paired with the agents named by the fact of the same label.
    static func heading(for name: String, facts: [UsageFact]) -> Heading {
        Heading(name: name, members: members(of: name, in: facts))
    }

    /// The facts that remain once the headings of `groupNames` show their agents. A fact whose label names a shown group
    /// and whose value is not blank is left out, because the heading now carries it.
    static func remainingFacts(_ facts: [UsageFact], groupNames: [String]) -> [UsageFact] {
        facts.filter { fact in
            !groupNames.contains(fact.label) || members(of: fact.label, in: [fact]) == nil
        }
    }

    /// The trimmed value of the first fact labelled `name`, or `nil` when none has a value.
    private static func members(of name: String, in facts: [UsageFact]) -> String? {
        guard let fact = facts.first(where: { $0.label == name }) else { return nil }
        let value = fact.value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
