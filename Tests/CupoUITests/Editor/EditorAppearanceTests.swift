import AppKit
import Foundation
import Testing
import CupoCore
@testable import CupoUI

@MainActor
@Suite("Icon picker symbols")
struct EditorSymbolTests {
    @Test("Every curated symbol exists on this macOS")
    func everySymbolResolves() {
        for symbol in EditorSymbols.all {
            let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil)
            #expect(image != nil, "\(symbol.name) is not an SF Symbol on this system.")
        }
    }

    @Test("The picker offers twenty-four symbols, each with its own name and title")
    func curatedList() {
        #expect(EditorSymbols.all.count == 24)
        #expect(Set(EditorSymbols.all.map(\.name)).count == EditorSymbols.all.count)
        #expect(Set(EditorSymbols.all.map(\.title)).count == EditorSymbols.all.count)
    }

    @Test("The grid holds three rows of eight; a count that does not divide leaves a shorter last row")
    func rows() {
        let grid = EditorSymbols.rows(columns: 8)
        #expect(grid.count == 3)
        #expect(grid.allSatisfy { $0.count == 8 })
        #expect(EditorSymbols.rows(columns: 5).last?.count == 4)
        #expect(EditorSymbols.rows(columns: 0).isEmpty)
    }
}

@Suite("Tint swatches")
struct EditorTintTests {
    @Test("Every preset is a valid #RRGGBB colour in capitals, and no two presets match")
    func presetsAreValid() {
        for preset in EditorTints.presets {
            #expect(HexRGB.parse(preset.hex) != nil, "\(preset.hex) is not a valid colour.")
            #expect(preset.hex == preset.hex.uppercased())
            #expect(preset.hex.count == 7 && preset.hex.hasPrefix("#"))
        }
        #expect(EditorTints.presets.count == 9)
        #expect(Set(EditorTints.presets.map(\.hex)).count == 9)
    }

    @Test("The provider default is in use when the account has no tint; a preset is in use when its hex matches")
    func selection() {
        let red = EditorTints.presets[0]
        #expect(EditorTints.isSelected(nil, tintHex: nil))
        #expect(!EditorTints.isSelected(nil, tintHex: "#FF3B30"))
        #expect(EditorTints.isSelected(red, tintHex: "#FF3B30"))
        #expect(EditorTints.isSelected(red, tintHex: "#ff3b30"))
        #expect(!EditorTints.isSelected(red, tintHex: nil))
        #expect(!EditorTints.isSelected(EditorTints.presets[1], tintHex: "#FF3B30"))
    }

    @Test("The first swatch clears the override, and a preset writes its hex")
    func applying() {
        var account = AgentAccount(name: "Codex", provider: .codex, tintHex: "#0A84FF")
        EditorTints.apply(nil, to: &account)
        #expect(account.tintHex == nil)
        EditorTints.apply(EditorTints.presets[5], to: &account)
        #expect(account.tintHex == "#007AFF")
    }
}

@Suite("Icon source")
struct EditorIconSourceTests {
    @Test("A blank symbol means the app icon; a named symbol means a symbol")
    func blankMeansApp() {
        #expect(EditorIconSource.make(symbolName: nil) == .app)
        #expect(EditorIconSource.make(symbolName: "   ") == .app)
        #expect(EditorIconSource.make(symbolName: "bolt.fill") == .symbol)
    }

    @Test("The app icon clears the symbol; a symbol keeps the one in use, or takes the first curated one")
    func applying() {
        var account = AgentAccount(name: "Codex", provider: .codex, symbolName: "bolt.fill")
        EditorIconSource.app.apply(to: &account)
        #expect(account.symbolName == nil)
        EditorIconSource.symbol.apply(to: &account)
        #expect(account.symbolName == EditorSymbols.all.first?.name)
        account.symbolName = "cloud.fill"
        EditorIconSource.symbol.apply(to: &account)
        #expect(account.symbolName == "cloud.fill")
    }
}
