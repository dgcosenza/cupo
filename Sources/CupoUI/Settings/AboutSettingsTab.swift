import AppKit
import SwiftUI

/// The About tab: the app icon, the name, the version and the disclaimer about the agents' makers.
struct AboutSettingsTab: View {
    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            }
            Text("Cupo")
                .font(.title.weight(.semibold))
            Text(verbatim: AboutVersion.text(shortVersion: AboutVersion.bundleShortVersion))
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Keeps your AI agents’ usage windows in view.")
                .font(.body)
                .multilineTextAlignment(.center)
                .padding(.top, Theme.Spacing.xs)
            Text(LocalizedStringKey(AboutText.openSource))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, Theme.Spacing.xs)
            Text("Cupo is an independent tool and is not affiliated with Anthropic, OpenAI, Google or xAI.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // A row only when a link is set, so that an unset link leaves no gap in the tab.
            let links = AboutLinks.visible(sourceCode: AppLinks.sourceCode, supportDevelopment: AppLinks.supportDevelopment)
            if !links.isEmpty {
                HStack(spacing: Theme.Spacing.m) {
                    ForEach(links, id: \.title) { link in
                        Link(link.title, destination: link.url)
                    }
                }
                .padding(.top, Theme.Spacing.xs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.xl)
    }
}

/// The sentences of the About tab that the project states about itself. They are kept here so that a test can pin their wording.
enum AboutText {
    /// The licence line: Cupo is open source, released under the MIT License.
    static let openSource = "Cupo is open source, released under the MIT License."
}

/// The version line of the About tab.
enum AboutVersion {
    /// The bundle’s short version string, or `nil` when the running executable has no app bundle.
    static var bundleShortVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// "Version 1.0.0" for a released build, or "Development build" when there is no version to show.
    static func text(shortVersion: String?) -> String {
        guard let version = shortVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty else {
            return String(localized: "Development build")
        }
        return String(localized: "Version \(version)")
    }
}
