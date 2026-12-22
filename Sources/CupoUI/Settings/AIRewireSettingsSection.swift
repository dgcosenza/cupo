import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CupoCore

/// Profile, operating memory, skills and the daily rebuild, all run through the fixed AI-Rewire binary.
struct AIRewireSettingsSection: View {
    @Environment(AppModel.self) private var appModel
    @Environment(AIRewireAction.self) private var aiRewire
    @State private var profile = ""
    @State private var operatingMemory = ""
    @State private var skills: [String] = []
    @State private var lockedSkills: Set<String> = []
    @State private var profileCapBytes = AIRewireFiles.defaultProfileCapBytes
    @State private var operatingMemoryCapBytes = AIRewireFiles.defaultOperatingMemoryCapBytes
    @State private var selectedSkill = ""

    var body: some View {
        Section {
            Button {
                aiRewire.start()
            } label: {
                if aiRewire.isRunning {
                    Label("AI-Rewire is running", systemImage: "arrow.triangle.2.circlepath")
                } else {
                    Label("Run AI-Rewire Now", systemImage: "brain")
                }
            }
            .disabled(controlsDisabled)
            .accessibilityIdentifier(AccessibilityID.runAIRewire)
            if aiRewire.isRunning {
                ProgressView()
                    .controlSize(.small)
            }
            TextField("Shared profile", text: $profile, axis: .vertical)
                .lineLimit(3...8)
                .disabled(controlsDisabled)
                .accessibilityIdentifier(AccessibilityID.aiRewireProfile)
            HStack {
                Button("Save Profile") {
                    aiRewire.storeProfile(profile)
                }
                .disabled(controlsDisabled)
                .accessibilityIdentifier(AccessibilityID.aiRewireSaveProfile)
                Spacer()
                Text("\(profile.utf8.count) / \(profileCapBytes) B")
                    .font(.caption)
                    .foregroundStyle(profile.utf8.count > profileCapBytes ? .orange : .secondary)
                    .monospacedDigit()
            }
            TextField("Operating memory", text: $operatingMemory, axis: .vertical)
                .lineLimit(3...8)
                .disabled(controlsDisabled)
                .accessibilityIdentifier(AccessibilityID.aiRewireMemory)
            HStack {
                Button("Save Operating Memory") {
                    aiRewire.storeOperatingMemory(operatingMemory)
                }
                .disabled(controlsDisabled)
                .accessibilityIdentifier(AccessibilityID.aiRewireSaveMemory)
                Spacer()
                Text("\(operatingMemory.utf8.count) / \(operatingMemoryCapBytes) B")
                    .font(.caption)
                    .foregroundStyle(operatingMemory.utf8.count > operatingMemoryCapBytes ? .orange : .secondary)
                    .monospacedDigit()
            }
            if !skills.isEmpty {
                Picker("Skill", selection: $selectedSkill) {
                    ForEach(skills, id: \.self) { name in
                        Text(lockedSkills.contains(name) ? "\(name) (locked)" : name).tag(name)
                    }
                }
                .disabled(controlsDisabled)
            }
            Button("Add Skill from File…") {
                chooseSkill(replacing: false)
            }
            .disabled(controlsDisabled)
            .accessibilityIdentifier(AccessibilityID.aiRewireAddSkill)
            Button("Replace Skill from File…") {
                chooseSkill(replacing: true)
            }
            .disabled(controlsDisabled)
            .accessibilityIdentifier(AccessibilityID.aiRewireReplaceSkill)
            if !selectedSkill.isEmpty {
                Button(selectedSkillIsLocked ? "Unlock Skill" : "Lock Skill") {
                    if selectedSkillIsLocked {
                        aiRewire.unlockSkill(named: selectedSkill)
                    } else {
                        aiRewire.lockSkill(named: selectedSkill)
                    }
                }
                .disabled(controlsDisabled)
                .accessibilityIdentifier(AccessibilityID.aiRewireToggleSkillLock)
            }
            Button("Remove Skill", role: .destructive) {
                aiRewire.removeSkill(named: selectedSkill)
            }
            .disabled(controlsDisabled || selectedSkill.isEmpty || selectedSkillIsLocked)
            .accessibilityIdentifier(AccessibilityID.aiRewireRemoveSkill)
            SettingsNote(text: appModel.isDemo
                ? String(localized: "AI-Rewire is unavailable in demo mode.")
                : aiRewire.statusText)
        } header: {
            Text("AI-Rewire")
        } footer: {
            Text("Runs the local AI-Rewire tool: the daily rebuild, the shared profile, the operating memory and skills. Cupo does not display or save the tool’s output.")
        }
        .onAppear(perform: reload)
        .onChange(of: aiRewire.state) { _, newValue in
            if case .completed = newValue {
                reload()
            }
        }
    }

    private var controlsDisabled: Bool {
        appModel.isDemo || aiRewire.isRunning
    }

    private var selectedSkillIsLocked: Bool {
        lockedSkills.contains(selectedSkill)
    }

    /// Reads the shared files. In demo mode the live brain is left untouched and the fields stay empty.
    private func reload() {
        guard !appModel.isDemo else { return }
        let draft = AIRewireFiles.load(home: FileManager.default.homeDirectoryForCurrentUser)
        profile = draft.profile
        operatingMemory = draft.operatingMemory
        skills = draft.skills
        lockedSkills = draft.lockedSkills
        profileCapBytes = draft.profileCapBytes
        operatingMemoryCapBytes = draft.operatingMemoryCapBytes
        if !skills.contains(selectedSkill) {
            selectedSkill = skills.first ?? ""
        }
    }

    private func chooseSkill(replacing: Bool) {
        let panel = NSOpenPanel()
        panel.title = replacing ? "Replace Skill" : "Add Skill"
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md")].compactMap { $0 }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if replacing {
            aiRewire.replaceSkill(file: url)
        } else {
            aiRewire.addSkill(file: url)
        }
    }
}
