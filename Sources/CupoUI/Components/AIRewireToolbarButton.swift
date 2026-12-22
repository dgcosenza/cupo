import SwiftUI
import CupoCore

/// Pure presentation rules for the AI-Rewire action buttons in the main window toolbar and menu bar popover.
enum AIRewireButtonPresentation {
    enum BadgeTone: Equatable {
        case neutral
        case active
        case success
        case warning
    }

    struct Model: Equatable {
        let label: String
        let symbolName: String
        let isSpinning: Bool
        let tone: BadgeTone
        let isDisabled: Bool
        let helpText: String
        let accessibilityLabel: String
        let footerStatus: String?
    }

    static func make(
        state: AIRewireAction.State,
        isAvailable: Bool,
        isDemo: Bool,
        sessionCount: Int? = nil
    ) -> Model {
        let blocked = isDemo || !isAvailable
        switch state {
        case .idle:
            let help: String
            if isDemo {
                help = String(localized: "AI-Rewire is unavailable in demo mode.")
            } else if !isAvailable {
                help = String(localized: "AI-Rewire was not found in ~/.local/bin.")
            } else {
                help = String(localized: "Run AI-Rewire — rebuild shared AI brain (~/AI-Brain)")
            }
            return Model(
                label: String(localized: "AI-Rewire"),
                symbolName: "brain",
                isSpinning: false,
                tone: .neutral,
                isDisabled: blocked,
                helpText: help,
                accessibilityLabel: String(localized: "Run AI-Rewire"),
                footerStatus: nil
            )
        case .running:
            return Model(
                label: String(localized: "Syncing…"),
                symbolName: "arrow.triangle.2.circlepath",
                isSpinning: true,
                tone: .active,
                isDisabled: true,
                helpText: String(localized: "AI-Rewire is processing local AI history…"),
                accessibilityLabel: String(localized: "AI-Rewire is running"),
                footerStatus: String(localized: "AI-Rewire: syncing local history…")
            )
        case .completed(let date):
            let time = date.formatted(date: .omitted, time: .shortened)
            let help: String
            let footer: String
            if let sessionCount {
                let formattedCount = sessionCount.formatted()
                help = String(localized: "AI-Rewire finished at \(time) (\(formattedCount) sessions). Click to run again.")
                footer = String(localized: "AI-Rewire synced \(formattedCount) sessions · \(time)")
            } else {
                help = String(localized: "AI-Rewire finished at \(time). Click to run again.")
                footer = String(localized: "AI-Rewire synced · \(time)")
            }
            return Model(
                label: String(localized: "AI-Rewire"),
                symbolName: "checkmark.circle.fill",
                isSpinning: false,
                tone: .success,
                isDisabled: blocked,
                helpText: help,
                accessibilityLabel: String(localized: "Run AI-Rewire (last synced at \(time))"),
                footerStatus: footer
            )
        case .alreadyRunning:
            let message = String(localized: "AI-Rewire is already running. Try again after it finishes.")
            return Model(
                label: String(localized: "AI-Rewire"),
                symbolName: "exclamationmark.triangle.fill",
                isSpinning: false,
                tone: .warning,
                isDisabled: blocked,
                helpText: message,
                accessibilityLabel: message,
                footerStatus: String(localized: "AI-Rewire is already running")
            )
        case .failed(let date, let code):
            let time = date.formatted(date: .omitted, time: .shortened)
            return Model(
                label: String(localized: "AI-Rewire"),
                symbolName: "exclamationmark.triangle.fill",
                isSpinning: false,
                tone: .warning,
                isDisabled: blocked,
                helpText: String(localized: "AI-Rewire failed with exit code \(code) at \(time). Click to retry."),
                accessibilityLabel: String(localized: "AI-Rewire failed with exit code \(code)"),
                footerStatus: String(localized: "AI-Rewire failed (exit \(code)) · \(time)")
            )
        case .failedToStart:
            let message = String(localized: "Cupo could not start AI-Rewire.")
            return Model(
                label: String(localized: "AI-Rewire"),
                symbolName: "exclamationmark.triangle.fill",
                isSpinning: false,
                tone: .warning,
                isDisabled: blocked,
                helpText: message,
                accessibilityLabel: message,
                footerStatus: message
            )
        case .rejectedName:
            let message = String(localized: "A skill name is lower-case words separated by single hyphens.")
            return warningModel(message: message, isDisabled: blocked)
        case .skillAlreadyStored:
            let message = String(localized: "That skill is already stored. Replace it to change it.")
            return warningModel(message: message, isDisabled: blocked)
        case .skillLocked:
            let message = String(localized: "That skill is locked. Unlock it before replacing or removing it.")
            return warningModel(message: message, isDisabled: blocked)
        case .rejectedContent:
            let message = String(localized: "AI-Rewire’s security guard rejected the text. Nothing was saved.")
            return warningModel(message: message, isDisabled: blocked)
        }
    }

    private static func warningModel(message: String, isDisabled: Bool) -> Model {
        Model(
            label: String(localized: "AI-Rewire"),
            symbolName: "exclamationmark.triangle.fill",
            isSpinning: false,
            tone: .warning,
            isDisabled: isDisabled,
            helpText: message,
            accessibilityLabel: message,
            footerStatus: message
        )
    }

    static func accentColor(for tone: BadgeTone) -> Color? {
        switch tone {
        case .neutral, .active: return nil
        case .success: return .green
        case .warning: return .orange
        }
    }
}

/// First-class AI-Rewire trigger for the main window toolbar, placed alongside Refresh and Add Agent.
struct AIRewireToolbarButton: View {
    @Environment(AppModel.self) private var model
    @Environment(AIRewireAction.self) private var aiRewire: AIRewireAction?

    var body: some View {
        if let aiRewire {
            let presentation = AIRewireButtonPresentation.make(
                state: aiRewire.state,
                isAvailable: aiRewire.isAvailable,
                isDemo: model.isDemo,
                sessionCount: aiRewire.lastSessionCount
            )
            Button {
                aiRewire.start()
            } label: {
                HStack(spacing: 5) {
                    if presentation.isSpinning {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let accent = AIRewireButtonPresentation.accentColor(for: presentation.tone) {
                        Image(systemName: presentation.symbolName)
                            .foregroundStyle(accent)
                            .contentTransition(.symbolEffect(.replace))
                    } else {
                        Image(systemName: presentation.symbolName)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    Text(verbatim: presentation.label)
                }
            }
            .disabled(presentation.isDisabled)
            .help(presentation.helpText)
            .accessibilityLabel(presentation.accessibilityLabel)
            .accessibilityIdentifier(AccessibilityID.toolbarRunAIRewire)
        }
    }
}

/// Compact AI-Rewire icon button for the menu bar popover header.
struct AIRewirePopoverButton: View {
    @Environment(AppModel.self) private var model
    @Environment(AIRewireAction.self) private var aiRewire: AIRewireAction?

    var body: some View {
        if let aiRewire {
            let presentation = AIRewireButtonPresentation.make(
                state: aiRewire.state,
                isAvailable: aiRewire.isAvailable,
                isDemo: model.isDemo,
                sessionCount: aiRewire.lastSessionCount
            )
            Button {
                aiRewire.start()
            } label: {
                if presentation.isSpinning {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: presentation.symbolName)
                        .font(.caption)
                        .foregroundStyle(AIRewireButtonPresentation.accentColor(for: presentation.tone) ?? .secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(CupoIconButtonStyle())
            .disabled(presentation.isDisabled)
            .help(presentation.helpText)
            .accessibilityLabel(presentation.accessibilityLabel)
            .accessibilityIdentifier(AccessibilityID.menuBarRunAIRewire)
        }
    }
}

/// Live status feedback line shown in the menu bar popover footer while AI-Rewire runs or after it finishes.
struct AIRewirePopoverStatusLine: View {
    @Environment(AppModel.self) private var model
    @Environment(AIRewireAction.self) private var aiRewire: AIRewireAction?

    var body: some View {
        if let aiRewire {
            let presentation = AIRewireButtonPresentation.make(
                state: aiRewire.state,
                isAvailable: aiRewire.isAvailable,
                isDemo: model.isDemo,
                sessionCount: aiRewire.lastSessionCount
            )
            if let status = presentation.footerStatus {
                HStack(spacing: Theme.Spacing.xxs) {
                    if presentation.isSpinning {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: presentation.symbolName)
                            .font(.caption2)
                            .foregroundStyle(AIRewireButtonPresentation.accentColor(for: presentation.tone) ?? .secondary)
                    }
                    Text(verbatim: status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }
}
