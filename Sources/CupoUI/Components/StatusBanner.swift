import SwiftUI
import CupoCore

/// Explains a status other than `.ok`, with the provider’s next step when there is one. Nothing is drawn for `.ok`.
public struct StatusBanner: View {
    private let status: SnapshotStatus
    private let hint: String?

    /// - Parameters:
    ///   - status: the status to explain; `.ok` draws nothing.
    ///   - hint: the next step for the user, such as how to sign in again.
    public init(status: SnapshotStatus, hint: String?) {
        self.status = status
        self.hint = hint
    }

    public var body: some View {
        if let message = status.message, let symbol = StatusPresentation.symbolName(for: status) {
            HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(StatusPresentation.isAttention(status) ? Color.orange : Color.secondary)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(LocalizedStringKey(message))
                        .font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    if let hint, !hint.isEmpty {
                        Text(LocalizedStringKey(hint))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.s)
            .background(
                RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous)
                    .fill(.quaternary)
            )
            .accessibilityElement(children: .combine)
        }
    }
}

/// The symbol and emphasis of a status outside `.ok`. The banners and the sidebar share it.
public enum StatusPresentation {
    /// The SF Symbol for a status, or `nil` for `.ok`.
    public static func symbolName(for status: SnapshotStatus) -> String? {
        switch status {
        case .ok: return nil
        case .needsAuthentication: return "person.crop.circle.badge.exclamationmark"
        case .unavailable: return "minus.circle"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    /// `true` when the user has to act, so the symbol is drawn in orange rather than secondary.
    public static func isAttention(_ status: SnapshotStatus) -> Bool {
        switch status {
        case .needsAuthentication, .failed: return true
        case .ok, .unavailable: return false
        }
    }
}
