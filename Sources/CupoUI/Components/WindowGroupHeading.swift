import SwiftUI
import CupoCore

/// The heading of a window group: its name, and beneath it the agents the group’s fact names, in a second line.
struct WindowGroupHeading: View {
    let name: String
    let facts: [UsageFact]
    let titleFont: Font
    let membersFont: Font
    /// `true` draws the name in the secondary colour, as the cards and the popover do; the detail draws it in primary.
    let usesSecondaryTitle: Bool

    var body: some View {
        let heading = WindowGroupFamily.heading(for: name, facts: facts)
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(LocalizedStringKey(heading.name))
                .font(titleFont)
                .foregroundStyle(usesSecondaryTitle ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            if let members = heading.members {
                Text(LocalizedStringKey(members))
                    .font(membersFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
