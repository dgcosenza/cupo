import SwiftUI
import CupoCore

/// The form of an agent, in the order DESIGN.md gives: the agent, its appearance, then either its windows and their source
/// (an agent tracked by hand) or its data source (an agent read automatically), and its notes.
struct EditorFormView: View {
    @Binding var draft: AgentAccount

    var body: some View {
        let descriptor = ProviderCatalog.descriptor(for: draft.provider)
        Form {
            AgentFieldsSection(draft: $draft)
            AppearanceSection(draft: $draft)
            if descriptor.isManuallyTracked {
                ManualWindowsSections(draft: $draft)
                ManualDataSourceSection(descriptor: descriptor, usagePageURL: AgentIdentity.make(for: draft).usagePageURL)
            } else {
                DataSourceSection(draft: $draft)
            }
            NotesSection(notes: $draft.notes)
        }
        .formStyle(.grouped)
    }
}

/// The name of the agent, and the switch that starts or stops tracking it.
private struct AgentFieldsSection: View {
    @Binding var draft: AgentAccount

    var body: some View {
        Section {
            TextField("Name", text: $draft.name)
                .accessibilityIdentifier(AccessibilityID.editorName)
            Toggle("Track this agent", isOn: $draft.isEnabled)
        } header: {
            Text("Agent")
        } footer: {
            if EditorDraftRules.trimmedName(draft).isEmpty {
                Text("Enter a name for this agent.")
            }
        }
    }
}

/// The notes of the agent, in an area about three lines high.
private struct NotesSection: View {
    @Binding var notes: String

    var body: some View {
        Section {
            TextEditor(text: $notes)
                .frame(height: 66)
                .accessibilityLabel("Notes")
        } header: {
            Text("Notes")
        }
    }
}
