#if DEBUG
import AppKit
import ApplicationServices

/// One element of the app's own accessibility tree, read and operated through the system accessibility interface from
/// inside the process. That interface is the route that reaches SwiftUI's controls: the NSAccessibility methods of a
/// SwiftUI hosting view vend no children, whereas the interface answers for the app's own elements. It needs no
/// permission for an app's own elements, and it posts nothing to the system.
@MainActor
struct AXElement {
    let raw: AXUIElement

    /// The most elements one search visits, so a search of an unexpectedly large tree stays bounded.
    private static let visitLimit = 12_000
    /// The deepest level a search descends to.
    private static let depthLimit = 40

    /// The application element. Its children are the windows, the menu bar and any menu that is open.
    static var application: AXElement {
        AXElement(raw: AXUIElementCreateApplication(getpid()))
    }

    /// The role, such as `AXButton`.
    var role: String? { text("AXRole") }

    /// The identifier set with `accessibilityIdentifier`, or `nil`.
    var identifier: String? { text("AXIdentifier") }

    /// The title of a window, button or menu item.
    var title: String? { text("AXTitle") }

    /// The accessibility label, which SwiftUI sets from `accessibilityLabel`, or `nil` when the element has none.
    var label: String? { text("AXDescription") }

    /// The value as text: a string, or a number written in decimal notation. `nil` for any other value.
    var valueText: String? {
        guard let value = attribute("AXValue") else { return nil }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    /// The numeric value of a slider or a scroll bar, or `nil` when the element has none.
    var number: Double? {
        (attribute("AXValue") as? NSNumber)?.doubleValue
    }

    /// The orientation of a scroll bar or slider, such as `AXVerticalOrientation`.
    var orientation: String? { text("AXOrientation") }

    /// Whether the element is enabled, or `nil` when it does not say.
    var isEnabled: Bool? { flag("AXEnabled") }

    /// The children, in the order the app vends them.
    var children: [AXElement] {
        ((attribute("AXChildren") as? [AXUIElement]) ?? []).map(AXElement.init(raw:))
    }

    /// The element this one is inside of, or `nil` at the top.
    var parent: AXElement? {
        guard let parent = element("AXParent") else { return nil }
        return AXElement(raw: parent)
    }

    /// The frame in screen coordinates, with the origin at the top left of the primary display.
    var frame: CGRect? {
        guard let position = axValue("AXPosition"), let size = axValue("AXSize") else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin),
              AXValueGetValue(size, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// Performs an action and returns the system's answer. Some controls act although the answer is an error, so a
    /// caller checks what changed rather than the answer.
    @discardableResult
    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(raw, action as CFString)
    }

    /// Sets an attribute and returns the system's answer.
    @discardableResult
    func set(_ attribute: String, to value: AnyObject) -> AXError {
        AXUIElementSetAttributeValue(raw, attribute as CFString, value)
    }

    /// This element and everything beneath it, in depth-first order, that satisfy `predicate`.
    func collect(_ predicate: (AXElement) -> Bool) -> [AXElement] {
        var found: [AXElement] = []
        traverse { element in
            if predicate(element) { found.append(element) }
            return true
        }
        return found
    }

    /// The first element, in depth-first order, beneath this one or this one, that satisfies `predicate`.
    func first(where predicate: (AXElement) -> Bool) -> AXElement? {
        var found: AXElement?
        traverse { element in
            if predicate(element) {
                found = element
                return false
            }
            return true
        }
        return found
    }

    /// Visits this element and everything beneath it, depth first, until `visit` returns `false` or a limit is reached.
    private func traverse(_ visit: (AXElement) -> Bool) {
        var stack: [(element: AXElement, depth: Int)] = [(self, 0)]
        var visited = 0
        while let entry = stack.popLast(), visited < AXElement.visitLimit {
            visited += 1
            guard visit(entry.element) else { return }
            guard entry.depth < AXElement.depthLimit else { continue }
            for child in entry.element.children.reversed() {
                stack.append((child, entry.depth + 1))
            }
        }
    }

    private func attribute(_ name: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(raw, name as CFString, &value) == .success else { return nil }
        return value
    }

    /// The attribute as an accessibility element. The Core Foundation type is checked first, so the attribute is returned
    /// only when it is an element, and `nil` otherwise.
    private func element(_ name: String) -> AXUIElement? {
        guard let object = attribute(name), CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(object, to: AXUIElement.self)
    }

    /// The attribute as an accessibility value, such as a point, a size or a range. The Core Foundation type is checked
    /// first, so the attribute is returned only when it is a value, and `nil` otherwise.
    private func axValue(_ name: String) -> AXValue? {
        guard let object = attribute(name), CFGetTypeID(object) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(object, to: AXValue.self)
    }

    private func text(_ name: String) -> String? {
        attribute(name) as? String
    }

    private func flag(_ name: String) -> Bool? {
        (attribute(name) as? NSNumber)?.boolValue
    }
}
#endif
