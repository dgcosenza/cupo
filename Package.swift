// swift-tools-version: 6.2
import PackageDescription

// Cupo — a native macOS app that tracks AI-agent usage windows (5-hour, weekly, …).
//
// Build with `Scripts/build.sh` and test with `Scripts/test.sh`; those wrappers
// set the SDK and macro-plugin paths this machine needs (see docs/CONTRIBUTING.md).
let package = Package(
    name: "Cupo",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Cupo", targets: ["Cupo"]),
        .executable(name: "cupo-probe", targets: ["cupo-probe"]),
        .library(name: "CupoCore", targets: ["CupoCore"]),
    ],
    targets: [
        // Models, protocols, infrastructure, persistence, refresh engine, presentation logic.
        // No SwiftUI and no provider-specific knowledge.
        .target(name: "CupoCore"),

        // One `UsageProvider` implementation per supported agent.
        .target(name: "CupoProviders", dependencies: ["CupoCore"]),

        // SwiftUI views, design system and app services (notifications, login item).
        .target(name: "CupoUI", dependencies: ["CupoCore"]),

        // The app entry point: wires the live registry, storage and scenes together.
        .executableTarget(name: "Cupo", dependencies: ["CupoCore", "CupoProviders", "CupoUI"]),

        // Diagnostic CLI: runs providers against this Mac and prints sanitized readings.
        .executableTarget(name: "cupo-probe", dependencies: ["CupoCore", "CupoProviders"]),

        // Fakes shared by every test target (HTTP, files, keychain, processes, clock).
        .target(name: "CupoTestSupport", dependencies: ["CupoCore"]),

        .testTarget(name: "CupoCoreTests", dependencies: ["CupoCore", "CupoTestSupport"]),
        .testTarget(name: "CupoProvidersTests", dependencies: ["CupoCore", "CupoProviders", "CupoTestSupport"]),
        .testTarget(name: "CupoUITests", dependencies: ["CupoCore", "CupoUI", "CupoTestSupport"]),
    ],
    swiftLanguageModes: [.v5]
)
