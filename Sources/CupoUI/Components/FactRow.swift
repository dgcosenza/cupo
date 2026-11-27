import SwiftUI
import CupoCore

/// One fact of an agent as a label and a value: the label on the left in the secondary colour, the value on the right.
/// A long value wraps rather than being cut off.
struct FactRow: View {
    let fact: UsageFact

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            Text(LocalizedStringKey(fact.label))
                .foregroundStyle(.secondary)
            Spacer(minLength: Theme.Spacing.m)
            Text(LocalizedStringKey(fact.value))
                .multilineTextAlignment(.trailing)
        }
    }
}
