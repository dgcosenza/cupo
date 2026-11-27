import Testing
@testable import CupoUI

@Suite("The looks of Cupo's button styles")
struct CupoButtonLooksTests {
    @Test("A press wins over hover, hover wins over rest, and a disabled control shows neither")
    func stateResolution() {
        #expect(CupoButtonState.resolve(isHovered: true, isPressed: true, isEnabled: true) == .pressed)
        #expect(CupoButtonState.resolve(isHovered: true, isPressed: false, isEnabled: true) == .hovered)
        #expect(CupoButtonState.resolve(isHovered: false, isPressed: false, isEnabled: true) == .rest)
        #expect(CupoButtonState.resolve(isHovered: true, isPressed: true, isEnabled: false) == .rest)
    }

    @Test("A card lifts to 1.012 under the pointer and sinks to 0.985 while pressed, and stays put without movement")
    func cardScale() {
        #expect(CupoCardLook.scale(for: .rest, allowsMovement: true) == 1)
        #expect(CupoCardLook.scale(for: .hovered, allowsMovement: true) == 1.012)
        #expect(CupoCardLook.scale(for: .pressed, allowsMovement: true) == 0.985)
        #expect(CupoCardLook.scale(for: .hovered, allowsMovement: false) == 1)
        #expect(CupoCardLook.scale(for: .pressed, allowsMovement: false) == 1)
    }

    @Test("A hovered card gets a larger soft shadow and a hairline; at rest it has neither")
    func cardShadowAndHairline() {
        let hovered = CupoCardLook.make(state: .hovered, allowsMovement: true)
        #expect(hovered.shadowRadius == 14)
        #expect(hovered.shadowOpacity == 0.12)
        #expect(hovered.shadowOffsetY == 6)
        #expect(hovered.hairlineOpacity == 0.14)

        let rest = CupoCardLook.make(state: .rest, allowsMovement: true)
        #expect(rest.shadowOpacity == 0)
        #expect(rest.hairlineOpacity == 0)
    }

    @Test("Under Reduce Motion a hovered card keeps its hairline, but not its scale or its larger shadow")
    func cardUnderReduceMotion() {
        let look = CupoCardLook.make(state: .hovered, allowsMovement: false)
        #expect(look.scale == 1)
        #expect(look.shadowOpacity == 0)
        #expect(look.shadowRadius == 0)
        #expect(look.hairlineOpacity == 0.14)
    }

    @Test("An icon grows to 1.08 under the pointer on a 10% background, and shrinks to 0.90 on a 16% background when pressed")
    func iconLook() {
        let rest = CupoIconLook.make(state: .rest, allowsMovement: true, isEnabled: true)
        #expect(rest.glyphScale == 1)
        #expect(rest.backgroundOpacity == 0)

        let hovered = CupoIconLook.make(state: .hovered, allowsMovement: true, isEnabled: true)
        #expect(hovered.glyphScale == 1.08)
        #expect(hovered.backgroundOpacity == 0.10)

        let pressed = CupoIconLook.make(state: .pressed, allowsMovement: true, isEnabled: true)
        #expect(pressed.glyphScale == 0.90)
        #expect(pressed.backgroundOpacity == 0.16)
    }

    @Test("Under Reduce Motion an icon keeps its background, which is opacity, but its glyph stays at full size")
    func iconUnderReduceMotion() {
        let pressed = CupoIconLook.make(state: .pressed, allowsMovement: false, isEnabled: true)
        #expect(pressed.glyphScale == 1)
        #expect(pressed.backgroundOpacity == 0.16)
        let hovered = CupoIconLook.make(state: .hovered, allowsMovement: false, isEnabled: true)
        #expect(hovered.glyphScale == 1)
        #expect(hovered.backgroundOpacity == 0.10)
    }

    @Test("A disabled icon is drawn at rest, whatever state it is asked for, and faded to the disabled opacity")
    func disabledIcon() {
        let disabled = CupoIconLook.make(state: .hovered, allowsMovement: true, isEnabled: false)
        #expect(disabled.glyphScale == 1)
        #expect(disabled.backgroundOpacity == 0)
        #expect(disabled.glyphOpacity == Theme.disabledControlOpacity)
        #expect(CupoIconLook.make(state: .pressed, allowsMovement: true, isEnabled: false).backgroundOpacity == 0)
        #expect(CupoIconLook.make(state: .rest, allowsMovement: true, isEnabled: true).glyphOpacity == 1)
    }

    @Test("A row is highlighted under the pointer and sinks to 0.985 when pressed, with no sink under Reduce Motion")
    func rowLook() {
        #expect(CupoRowLook.make(state: .rest, allowsMovement: true) == CupoRowLook(scale: 1, highlightOpacity: 0))
        #expect(CupoRowLook.make(state: .hovered, allowsMovement: true) == CupoRowLook(scale: 1, highlightOpacity: 1))
        #expect(CupoRowLook.make(state: .pressed, allowsMovement: true) == CupoRowLook(scale: 0.985, highlightOpacity: 1))
        #expect(CupoRowLook.make(state: .pressed, allowsMovement: false) == CupoRowLook(scale: 1, highlightOpacity: 1))
    }
}
