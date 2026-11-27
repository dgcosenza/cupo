import SwiftUI

/// The rule for the storage notice at the top of the Overview, kept apart from the view so it can be tested.
enum StorageNoticeRules {
    /// The message to show: the current storage notice, unless the user dismissed exactly this message. A change of
    /// message brings the notice back.
    static func visibleMessage(current: String?, dismissed: String?) -> String? {
        guard let current, !current.isEmpty, current != dismissed else { return nil }
        return current
    }
}

/// A warning that something about the saved data could not be read or written. Dismiss hides it until its message changes.
struct StorageNoticeBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.body)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(MarkdownLiteral.escape(message)))
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.borderless)
                .help("Hide this message until it changes")
        }
        .padding(Theme.Spacing.s)
        .background(
            RoundedRectangle(cornerRadius: Theme.insetCornerRadius, style: .continuous)
                .fill(.quaternary)
        )
        .accessibilityElement(children: .contain)
    }
}
