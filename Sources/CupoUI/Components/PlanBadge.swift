import SwiftUI

/// A small capsule that names the plan of an account, such as "Pro". Nothing is drawn for a blank plan.
public struct PlanBadge: View {
    private let plan: String

    /// - Parameter plan: the plan name as the provider reports it.
    public init(_ plan: String) {
        self.plan = plan
    }

    public var body: some View {
        if let label = PlanBadge.label(for: plan) {
            Text(LocalizedStringKey(label))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, 2)
                .background(Capsule().fill(.quaternary))
                .accessibilityLabel(PlanBadge.spokenLabel(for: label))
        }
    }

    /// The text to show for a plan: the trimmed name, or `nil` when it is blank.
    static func label(for plan: String) -> String? {
        let trimmed = plan.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What VoiceOver says for the badge: "Max plan", so that a bare "Max" is not taken for anything else.
    static func spokenLabel(for label: String) -> String {
        String(localized: "\(label) plan")
    }
}
