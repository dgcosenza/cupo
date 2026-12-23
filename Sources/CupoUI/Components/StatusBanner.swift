import SwiftUI
import CupoCore

/// Explains a status other than `.ok`, with the provider’s next step when there is one. Nothing is drawn for `.ok`.
public struct StatusBanner: View {
    private let status: SnapshotStatus
    private let hint: String?
    private let onOpenFullDiskAccess: (() -> Void)?

    /// - Parameters:
    ///   - status: the status to explain; `.ok` draws nothing.
    ///   - hint: the next step for the user, such as how to sign in again.
    ///   - onOpenFullDiskAccess: optional action offered when the status asks for macOS Full Disk Access.
    public init(status: SnapshotStatus, hint: String?, onOpenFullDiskAccess: (() -> Void)? = nil) {
        self.status = status
        self.hint = hint
        self.onOpenFullDiskAccess = onOpenFullDiskAccess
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
                    if let onOpenFullDiskAccess, StatusPresentation.needsFullDiskAccess(status) {
                        Button("Open Full Disk Access…", action: onOpenFullDiskAccess)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .padding(.top, Theme.Spacing.xxs)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.s)
            .background(
                RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous)
                    .fill(.quaternary)
            )
            .accessibilityElement(children: onOpenFullDiskAccess != nil && StatusPresentation.needsFullDiskAccess(status) ? .contain : .combine)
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

    /// `true` when the status explains that macOS is blocking Full Disk Access (such as Chrome’s data).
    public static func needsFullDiskAccess(_ status: SnapshotStatus) -> Bool {
        guard !status.isOK, let message = status.message else { return false }
        let lower = message.localizedLowercase
        return lower.contains("full disk access")
            || lower.contains("chrome’s data")
            || lower.contains("chrome's data")
    }
}
