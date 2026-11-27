#if DEBUG
import AppKit

/// The click that the self-test sends when a control does not answer its accessibility press. The event goes to the app's
/// own window, the frontmost one under the point, exactly as a mouse click reaches it; nothing is posted to the system.
@MainActor
enum SelfTestInput {
    /// Clicks at `point`, given in accessibility coordinates: the origin at the top left of the primary display.
    static func click(at point: CGPoint) {
        guard let primary = NSScreen.screens.first else { return }
        let screenPoint = NSPoint(x: point.x, y: primary.frame.height - point.y)
        guard let window = NSApp.orderedWindows.first(where: { $0.isVisible && $0.frame.contains(screenPoint) }) else {
            return
        }
        let location = window.convertPoint(fromScreen: screenPoint)
        let timestamp = ProcessInfo.processInfo.systemUptime
        for (type, pressure) in [(NSEvent.EventType.leftMouseDown, Float(1)), (.leftMouseUp, Float(0))] {
            guard let event = NSEvent.mouseEvent(
                with: type,
                location: location,
                modifierFlags: [],
                timestamp: timestamp,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: pressure
            ) else { continue }
            window.sendEvent(event)
        }
    }
}
#endif
