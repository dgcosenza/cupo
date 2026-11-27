import SwiftUI
import CupoCore

/// Whether a built-in agent was found on this Mac, as the gallery shows it.
enum DetectionBadge: Equatable {
    /// The check has not finished yet.
    case checking
    /// The agent is set up on this Mac.
    case detected
    /// The agent was not found on this Mac.
    case notFound

    /// The badge of `kind`. `nil` results mean the check is still running; a kind missing from the results was not found.
    static func make(detections: [ProviderKind: DetectionResult]?, kind: ProviderKind) -> DetectionBadge {
        guard let detections else { return .checking }
        guard let result = detections[kind], result.isDetected else { return .notFound }
        return .detected
    }
}

/// The line under an agent’s name in the gallery that says whether the agent was found on this Mac.
struct DetectionBadgeView: View {
    let badge: DetectionBadge

    var body: some View {
        switch badge {
        case .checking:
            HStack(spacing: Theme.Spacing.xxs) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking this Mac…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .detected:
            Label {
                Text("Detected on this Mac")
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            .font(.caption)
        case .notFound:
            Text("Not found")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
