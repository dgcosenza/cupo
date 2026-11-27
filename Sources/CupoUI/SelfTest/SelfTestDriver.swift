#if DEBUG
import AppKit
import ApplicationServices

/// Finds, operates and reads the app's controls through its accessibility tree. Every operation is followed by a wait for
/// the state it should produce, so a step judges what happened on screen and in the model, not the answer of the press.
@MainActor
struct SelfTestDriver {
    // MARK: Finding

    /// The main window, which the app identifies as "main".
    func mainWindow() -> AXElement? {
        AXElement.application.children.first { $0.role == "AXWindow" && $0.identifier == "main" }
    }

    /// The first window whose title begins with `prefix`, such as a preview window.
    func window(titled prefix: String) -> AXElement? {
        AXElement.application.children.first { $0.role == "AXWindow" && ($0.title ?? "").hasPrefix(prefix) }
    }

    /// The first element with `identifier` in any window, sheet or open menu.
    func element(_ identifier: String) -> AXElement? {
        AXElement.application.first { $0.identifier == identifier }
    }

    /// Chooses a command of the menu named `menu` in the app's main menu. The main window is made key first, because the
    /// Agent commands are enabled only for the key window. The menu is opened from the menu bar, and the command is picked
    /// once it is enabled and has a frame, which only an open menu gives it; `done` is awaited, and a pick without effect
    /// is tried once more.
    func chooseCommand(_ title: String, in menu: String, until done: () -> Bool) async -> Bool {
        for _ in 0..<2 {
            makeKeyWindow { $0.identifier?.rawValue == "main" }
            let menuBar = AXElement.application.children.first { $0.role == "AXMenuBar" }
            guard let barItem = menuBar?.children.first(where: { $0.title == menu }) else { return false }
            barItem.perform("AXPress")
            var command: AXElement?
            // An item of a closed menu keeps its enabled state but has no frame, so an open menu is awaited by the frame.
            let enabled = await waitUntil(2) {
                command = barItem.first { $0.role == "AXMenuItem" && $0.title == title }
                return command?.isEnabled == true && (command?.frame?.height ?? 0) > 0
            }
            guard enabled, let command else { continue }
            pick(command)
            if await waitUntil(2, done) { return true }
        }
        return false
    }

    /// Chooses the option of a pop-up button whose title begins with `prefix`. The pop-up is pressed to open its menu in
    /// the window titled `windowTitle`, the option is selected, and `done` is awaited. A selection without effect is
    /// tried once more.
    func choosePopUpOption(_ prefix: String, popUp: AXElement, inWindowTitled windowTitle: String,
                           until done: () -> Bool) async -> Bool {
        for _ in 0..<2 {
            makeKeyWindow { $0.title.hasPrefix(windowTitle) }
            popUp.perform("AXPress")
            var option: AXElement?
            let listed = await waitUntil(2) {
                option = popUp.first { $0.role == "AXMenuItem" && ($0.title ?? "").hasPrefix(prefix) }
                return option != nil
            }
            guard listed, let option else { continue }
            pick(option)
            if await waitUntil(2, done) { return true }
        }
        return false
    }

    /// Selects a menu item the way assistive technology does: `AXPick`, and `AXPress` when the item does not pick.
    private func pick(_ item: AXElement) {
        if item.perform("AXPick") != .success {
            item.perform("AXPress")
        }
    }

    /// Brings the app forward and makes the first window that `matches` key and front, so that its controls take input.
    /// A process started from a shell cannot activate itself by `NSApp.activate()` alone, so the application element's
    /// frontmost attribute is set as well: the accessibility interface lets an app do that for itself.
    func makeKeyWindow(where matches: (NSWindow) -> Bool) {
        AXElement.application.set("AXFrontmost", to: kCFBooleanTrue)
        NSApp.activate()
        NSApp.windows.first(where: matches)?.makeKeyAndOrderFront(nil)
    }

    /// The text of every static text beneath `root`, in order.
    func staticTexts(in root: AXElement) -> [String] {
        root.collect { $0.role == "AXStaticText" }.compactMap(\.valueText)
    }

    // MARK: Waiting

    /// Checks `condition` every 50 milliseconds until it holds, and returns `false` when `timeout` seconds pass first.
    /// The run loop keeps turning meanwhile, so the interface keeps updating.
    func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// Reads `value` every 50 milliseconds until three reads in a row agree, and returns the agreed value. When `timeout`
    /// seconds pass first, the last value read is returned. It waits for the interface to stop changing, not for a time.
    func settled<Value: Equatable>(_ timeout: TimeInterval = 2, _ value: () -> Value) async -> Value {
        let deadline = Date().addingTimeInterval(timeout)
        var last = value()
        var agreeing = 0
        while agreeing < 2, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            let next = value()
            agreeing = next == last ? agreeing + 1 : 0
            last = next
        }
        return last
    }

    // MARK: Operating

    /// Presses a control, then waits for `done`. A press with no visible effect is followed by a click at the centre of
    /// the control, which is what a mouse press does.
    func press(_ element: AXElement, timeout: TimeInterval = 2, until done: () -> Bool) async -> Bool {
        element.perform("AXPress")
        if await waitUntil(timeout, done) { return true }
        guard let frame = element.frame else { return false }
        SelfTestInput.click(at: CGPoint(x: frame.midX, y: frame.midY))
        return await waitUntil(timeout, done)
    }

    /// Selects the sidebar row that holds `element`, through the row's selection, then waits for `done`. When the row
    /// does not take the selection, the element is pressed instead.
    func select(_ element: AXElement, until done: () -> Bool) async -> Bool {
        if let row = rowAncestor(of: element) {
            row.set("AXSelected", to: kCFBooleanTrue)
            if await waitUntil(1, done) { return true }
        }
        return await press(element, until: done)
    }

    /// Replaces the text of a field: the whole current text is selected, and `text` is inserted over the selection through
    /// the field itself, so that the binding behind the field receives the change. Returns `true` when the field then
    /// shows `text`.
    func replaceText(in field: AXElement, with text: String) async -> Bool {
        field.set("AXFocused", to: kCFBooleanTrue)
        var whole = CFRange(location: 0, length: field.valueText?.utf16.count ?? 0)
        if let range = AXValueCreate(.cfRange, &whole) {
            field.set("AXSelectedTextRange", to: range)
        }
        field.set("AXSelectedText", to: text as CFString)
        return await waitUntil(2) { field.valueText == text }
    }

    /// The texts an element carries: its value, its title and its label. A sidebar row names its agent in one of them.
    func texts(of element: AXElement) -> [String] {
        [element.valueText, element.title, element.label].compactMap { $0 }
    }

    /// Moves a slider to `value` and reports whether it holds that value.
    func setSlider(_ slider: AXElement, to value: Double) async -> Bool {
        slider.set("AXValue", to: NSNumber(value: value))
        return await waitUntil(2) { abs((slider.number ?? .nan) - value) < 0.5 }
    }

    /// The row of the sidebar or a table that holds `element`, found by walking up at most a few levels.
    private func rowAncestor(of element: AXElement) -> AXElement? {
        var current: AXElement? = element
        for _ in 0..<5 {
            guard let candidate = current else { return nil }
            if candidate.role == "AXRow" { return candidate }
            current = candidate.parent
        }
        return nil
    }
}
#endif
