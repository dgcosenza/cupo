import AppKit
import SwiftUI
import CupoCore

/// An agent’s icon at a square size: a rounded tile with a symbol, or the installed app’s own icon drawn unclipped.
/// The icon is decorative; the row or card that shows it carries the name.
public struct ProviderIconView: View {
    /// Whose icon this is: the provider’s, or the template’s for an account made from one.
    private let identity: AgentIdentity
    private let symbolOverride: String?
    private let tintOverride: String?
    private let size: CGFloat
    /// A value that changes when a refresh delivers a new reading; the icon then gives one soft pop.
    private let popTrigger: Date?
    /// `true` while the card or row that holds the icon is hovered: the icon grows to 1.06.
    @Environment(\.cupoHovered) private var isHovered
    @Environment(\.cupoMotion) private var motion

    /// The icon of one account, honouring its symbol and tint overrides. An account made from an agent template shows that
    /// template’s icon.
    /// - Parameters:
    ///   - popTrigger: a value that changes with each new reading, such as the time of the last successful refresh.
    ///     The icon pops once for every change; `nil` never pops.
    public init(account: AgentAccount, size: CGFloat, popTrigger: Date? = nil) {
        identity = AgentIdentity.make(for: account)
        symbolOverride = account.symbolName
        tintOverride = account.tintHex
        self.size = size
        self.popTrigger = popTrigger
    }

    /// The default icon of a kind of agent.
    public init(kind: ProviderKind, size: CGFloat) {
        identity = AgentIdentity.make(kind: kind)
        symbolOverride = nil
        tintOverride = nil
        self.size = size
        popTrigger = nil
    }

    /// The icon of an agent template, as the gallery shows it before any account exists.
    init(template: AgentTemplate, size: CGFloat) {
        identity = AgentIdentity.make(template: template)
        symbolOverride = nil
        tintOverride = nil
        self.size = size
        popTrigger = nil
    }

    public var body: some View {
        let cache = ProviderIconCache.shared
        let source = ProviderIconSource.resolve(
            symbolOverride: symbolOverride,
            mark: identity.mark,
            bundleIdentifiers: identity.bundleIdentifiers,
            fallbackSymbol: identity.fallbackSymbol,
            symbolExists: { cache.symbolExists($0) },
            isInstalled: { cache.applicationIcon(bundleIdentifier: $0) != nil }
        )
        let tint = ProviderIconTint.rgb(override: tintOverride, fallback: identity.tintHex)
        let allowsMovement = motion.allowsMovement
        let hoverScale = isHovered && allowsMovement ? 1.06 : 1
        return Group {
            switch source {
            case .tile(let symbol):
                IconTile(glyph: .symbol(symbol), tint: tint, size: size, popTrigger: popTrigger)
            case .mark(let mark):
                IconTile(glyph: .mark(mark), tint: tint, size: size, popTrigger: popTrigger)
            case .application(let bundleIdentifier):
                if let image = cache.applicationIcon(bundleIdentifier: bundleIdentifier) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                } else {
                    IconTile(glyph: .symbol(identity.fallbackSymbol), tint: tint, size: size, popTrigger: popTrigger)
                }
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(hoverScale)
        .animation(motion.movement(Motion.press), value: isHovered)
        .keyframeAnimator(initialValue: 1.0, trigger: popTrigger) { icon, scale in
            icon.scaleEffect(allowsMovement ? scale : 1)
        } keyframes: { _ in
            // One soft pop, 1 → 1.08 → 1 over 0.35 s, when a refresh delivers a new reading.
            KeyframeTrack(\.self) {
                CubicKeyframe(1.08, duration: 0.175)
                CubicKeyframe(1.0, duration: 0.175)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A rounded square filled with a vertical gradient of the tint, with a glyph whose colour contrasts with the tint: an
/// SF Symbol, or one of the drawn marks. A symbol glyph bounces with the icon’s pop, so a fallback symbol moves as the
/// app icons do.
private struct IconTile: View {
    /// What the tile shows: a symbol by name, or a vendor’s drawn mark.
    enum Glyph {
        case symbol(String)
        case mark(AgentMark)
    }

    let glyph: Glyph
    let tint: HexRGB
    let size: CGFloat
    let popTrigger: Date?

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(rgb: tint.mixed(with: .white, amount: 0.10)),
                        Color(rgb: tint.mixed(with: .black, amount: 0.10)),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                switch glyph {
                case .symbol(let symbol):
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.46, weight: .semibold))
                        .foregroundStyle(IconGlyph.color(on: tint))
                        .cupoSymbolEffect(.success, trigger: popTrigger)
                case .mark(let mark):
                    AgentMarkShape(mark: mark)
                        .fill(IconGlyph.color(on: tint))
                        .frame(width: AgentMarkShape.width(for: mark, height: size * 0.46), height: size * 0.46)
                }
            }
    }
}

/// Looks up installed apps and SF Symbols once each, on the main actor, and keeps the answers for the session.
@MainActor
final class ProviderIconCache {
    static let shared = ProviderIconCache()

    /// Negative answers are kept too, so a missing app is not searched for on every redraw.
    private var applicationIcons: [String: NSImage?] = [:]
    private var symbolAvailability: [String: Bool] = [:]

    /// The icon of the installed app with this bundle identifier, or `nil` when no such app is installed.
    func applicationIcon(bundleIdentifier: String) -> NSImage? {
        if let cached = applicationIcons[bundleIdentifier] {
            return cached
        }
        var icon: NSImage?
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        }
        applicationIcons[bundleIdentifier] = .some(icon)
        return icon
    }

    /// `true` when `name` is an SF Symbol this system has.
    func symbolExists(_ name: String) -> Bool {
        if let cached = symbolAvailability[name] {
            return cached
        }
        let exists = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        symbolAvailability[name] = exists
        return exists
    }
}
