import AppKit
import SwiftUI
import XCTest
@testable import FerroDesigner
@testable import FerroDesignerKit

/// One thing a person meets on a screen: a button, a line of text, a field.
struct ScreenElement {
    /// The accessibility role, such as "AXButton" or "AXStaticText".
    let role: String
    let label: String
    let value: String
    /// The hint an empty field shows.
    let placeholder: String
    fileprivate let node: AnyObject

    /// What a person reads: the label of a control, or the words of a line of text.
    var words: String { label.isEmpty ? value : label }
}

/// The colour of one pixel of the window, each part 0 to 255.
struct ScreenColour: Equatable {
    let red: Int
    let green: Int
    let blue: Int
}

/// A control the test asked for is not on the screen.
struct MissingScreenElement: Error, CustomStringConvertible {
    let wanted: String
    let onScreen: [String]

    var description: String { "\(wanted) is not on the screen. On it: \(onScreen.joined(separator: " | "))" }
}

/// One window's worth of screen: the app's window, or a sheet over it.
///
/// A test reads it and uses its controls through the accessibility tree, the way assistive
/// software does.
@MainActor
struct ScreenSurface {
    fileprivate let root: NSView

    // MARK: Reading

    /// Everything on the surface, in reading order.
    func elements() -> [ScreenElement] {
        root.layoutSubtreeIfNeeded()
        var found: [ScreenElement] = []
        collect(root, depth: 0, into: &found)
        return found
    }

    /// Every line a person can read: labels and text.
    func words() -> [String] { elements().map(\.words).filter { !$0.isEmpty } }

    /// True when some line contains `text`.
    func shows(_ text: String) -> Bool { words().contains { $0.contains(text) } }

    /// The labels of the buttons, switches and choices.
    func controls() -> [String] { pressable().map(\.label) }

    /// The labels of the sliders, in reading order.
    func sliders() -> [String] { elements().filter { $0.role == Self.sliderRole }.map(\.label) }

    /// The state of the switch or choice with this label: true when it is on or chosen.
    func isOn(_ label: String, after anchor: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let control = try control(label, after: anchor, file: file, line: line)
        let selector = NSSelectorFromString("accessibilityValue")
        guard control.node.responds(to: selector), let answer = control.node.perform(selector)?.takeUnretainedValue() else { return false }
        return (answer as? NSNumber)?.boolValue ?? false
    }

    /// True when the control with this label is marked as the chosen one of its group: VoiceOver says "selected".
    func isSelected(_ label: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let control = try control(label, after: nil, file: file, line: line)
        let selector = NSSelectorFromString("isAccessibilitySelected")
        guard control.node.responds(to: selector) else { return false }
        typealias Flag = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(control.node.method(for: selector), to: Flag.self)(control.node, selector)
    }

    /// False when the control with this label is greyed out.
    func isEnabled(_ label: String, after anchor: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let control = try control(label, after: anchor, file: file, line: line)
        let selector = NSSelectorFromString("isAccessibilityEnabled")
        guard control.node.responds(to: selector) else { return true }
        typealias Flag = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(control.node.method(for: selector), to: Flag.self)(control.node, selector)
    }

    /// Where the control with this label is and how large, in the window: zero is its bottom left corner.
    /// For what the words do not tell: whether a control is cut, squeezed or wrapped.
    func frame(of label: String, after anchor: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> CGRect {
        try place(of: try control(label, after: anchor, file: file, line: line), named: label, file: file, line: line)
    }

    /// Where the one line of text with exactly these words is, in the window: zero is its bottom left corner.
    /// For what the words do not tell: whether a control runs over the text beside it.
    func frame(ofLine words: String, file: StaticString = #filePath, line: UInt = #line) throws -> CGRect {
        let lines = elements().filter { $0.role == "AXStaticText" && $0.words == words }
        guard let found = lines.first, lines.count == 1 else {
            throw Self.missing("One line \"\(words)\" (found \(lines.count))", file: file, line: line)
        }
        return try place(of: found, named: words, file: file, line: line)
    }

    private func place(of element: ScreenElement, named name: String, file: StaticString, line: UInt) throws -> CGRect {
        let selector = NSSelectorFromString("accessibilityFrame")
        guard element.node.responds(to: selector), let window = root.window else {
            throw Self.missing("The place of \"\(name)\"", file: file, line: line)
        }
        typealias Place = @convention(c) (AnyObject, Selector) -> CGRect
        let onScreen = unsafeBitCast(element.node.method(for: selector), to: Place.self)(element.node, selector)
        return onScreen.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
    }

    /// Waits until some line contains `text`. Fails the test, with what the surface shows, when none does.
    func expect(_ text: String, timeout: Duration = .seconds(3), file: StaticString = #filePath, line: UInt = #line) async {
        guard await wait(timeout: timeout, until: { shows(text) }) else {
            return XCTFail("\"\(text)\" did not appear. On the screen: \(words().joined(separator: " | "))", file: file, line: line)
        }
    }

    /// Waits until no line contains `text`. Fails the test when one still does.
    func expectGone(_ text: String, timeout: Duration = .seconds(3), file: StaticString = #filePath, line: UInt = #line) async {
        guard await wait(timeout: timeout, until: { !shows(text) }) else {
            return XCTFail("\"\(text)\" is still on the screen.", file: file, line: line)
        }
    }

    /// Waits until the screen or the store has caught up. False when it did not within `timeout`.
    func wait(timeout: Duration = .seconds(3), until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    // MARK: Using

    /// Presses the button, switch or choice with this exact label.
    ///
    /// When several controls share the label, such as one per row, `anchor` names a line that
    /// comes before the wanted one: the press goes to the first control after that line.
    func press(_ label: String, after anchor: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        try Self.press(try control(label, after: anchor, file: file, line: line), file: file, line: line)
    }

    /// Presses the one control whose label contains `part`, such as a row named after its item.
    func press(containing part: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let controls = pressable()
        let matches = controls.filter { $0.label.contains(part) }
        guard let match = matches.first, matches.count == 1 else {
            throw Self.missing("One control with \"\(part)\" in its label (found \(matches.count))", onScreen: controls.map(\.label), file: file, line: line)
        }
        try Self.press(match, file: file, line: line)
    }

    /// Types into the field with this label or placeholder, the way the keyboard does.
    func type(_ text: String, into name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let fields = elements().filter { Self.typable.contains($0.role) }
        guard let field = fields.first(where: { $0.label == name || $0.placeholder == name }) else {
            throw Self.missing("The field \"\(name)\"", onScreen: fields.map { $0.label.isEmpty ? $0.placeholder : $0.label }, file: file, line: line)
        }
        // A one-line field answers through its cell, and is edited through the window's shared editor.
        let control = (field.node as? NSCell)?.controlView as? NSTextField ?? field.node as? NSTextField
        let editor: NSTextView
        if let area = field.node as? NSTextView {
            root.window?.makeFirstResponder(area)
            editor = area
        } else if let control, root.window?.makeFirstResponder(control) == true,
                  let current = control.currentEditor() as? NSTextView {
            editor = current
        } else {
            throw Self.missing("A way to type into \"\(name)\" (\(Swift.type(of: field.node)))", file: file, line: line)
        }
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    /// What VoiceOver says for the value of the slider with this label, such as "150%".
    func spokenValue(of label: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        let slider = try control(label, after: nil, file: file, line: line)
        let spoken = Self.text(slider.node, "accessibilityValueDescription")
        return spoken.isEmpty ? slider.value : spoken
    }

    /// Moves the slider with this label to `value`. `range` is the range of the slider's values.
    ///
    /// The value goes in the way assistive software sets it. Where an AppKit slider draws the
    /// control (macOS 15 and older), that alone moves the knob and tells the app nothing, so the
    /// slider is also moved the way a drag moves it: its value is set and its action is sent.
    func slide(
        _ label: String, to value: Double, in range: ClosedRange<Double>, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let slider = try control(label, after: nil, file: file, line: line)
        let selector = NSSelectorFromString("setAccessibilityValue:")
        guard slider.role == Self.sliderRole, slider.node.responds(to: selector) else {
            throw Self.missing("A way to slide \"\(label)\" (\(slider.role), \(Swift.type(of: slider.node)))", file: file, line: line)
        }
        _ = slider.node.perform(selector, with: NSNumber(value: value))
        guard let drawn = appKitSlider(drawing: slider) else { return }
        // The AppKit slider may count in its own range, so the place goes over as a share of the way.
        let share = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        drawn.doubleValue = drawn.minValue + share * (drawn.maxValue - drawn.minValue)
        _ = drawn.sendAction(drawn.action, to: drawn.target)
    }

    /// What draws the slider with this label on this system, for the message of a failed check.
    func drawing(of label: String) -> String {
        guard let slider = elements().first(where: { $0.role == Self.sliderRole && $0.label == label }) else {
            return "no slider \"\(label)\""
        }
        let node = String(describing: Swift.type(of: slider.node))
        guard let drawn = appKitSlider(drawing: slider) else { return "\(node), no AppKit slider" }
        return "\(node), drawn by \(Swift.type(of: drawn)) \(drawn.minValue)...\(drawn.maxValue) at \(drawn.doubleValue)"
    }

    /// The AppKit slider that draws this element, on a system where one does: the element is its
    /// cell, or it lies at the element's place in the window.
    private func appKitSlider(drawing element: ScreenElement) -> NSSlider? {
        if let own = (element.node as? NSCell)?.controlView as? NSSlider ?? element.node as? NSSlider { return own }
        let selector = NSSelectorFromString("accessibilityFrame")
        guard element.node.responds(to: selector), let window = root.window else { return nil }
        typealias Place = @convention(c) (AnyObject, Selector) -> CGRect
        let place = unsafeBitCast(element.node.method(for: selector), to: Place.self)(element.node, selector)
        let middle = CGPoint(x: place.midX, y: place.midY)
        return Self.sliders(under: root).first { window.convertToScreen($0.convert($0.bounds, to: nil)).contains(middle) }
    }

    private static func sliders(under view: NSView) -> [NSSlider] {
        ((view as? NSSlider).map { [$0] } ?? []) + view.subviews.flatMap { sliders(under: $0) }
    }

    // MARK: The accessibility tree

    /// The roles a press works on: a button, a switch, one choice of a segmented control and a disclosure.
    /// A menu button is left out on purpose: pressing one would open a real menu on the screen.
    private static let pressableRoles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXDisclosureTriangle"]
    private static let sliderRole = "AXSlider"
    private static let typable: Set<String> = ["AXTextArea", "AXTextField"]

    private func pressable() -> [ScreenElement] { elements().filter { Self.pressableRoles.contains($0.role) } }

    /// The control with this exact label: the only one, or the first after the line `anchor`.
    private func control(_ label: String, after anchor: String?, file: StaticString, line: UInt) throws -> ScreenElement {
        var all = elements()
        if let anchor {
            guard let start = all.firstIndex(where: { $0.words.contains(anchor) }) else {
                throw Self.missing("The line \"\(anchor)\"", onScreen: all.map(\.words).filter { !$0.isEmpty }, file: file, line: line)
            }
            all = Array(all[start...])
        }
        let controls = all.filter { Self.pressableRoles.contains($0.role) || $0.role == Self.sliderRole }
        let matches = controls.filter { $0.label == label }
        guard let match = matches.first else {
            throw Self.missing("The control \"\(label)\"", onScreen: controls.map(\.label), file: file, line: line)
        }
        guard anchor != nil || matches.count == 1 else {
            throw Self.missing("One control \"\(label)\" (found \(matches.count): name the line before it)", file: file, line: line)
        }
        return match
    }

    private static func press(_ control: ScreenElement, file: StaticString, line: UInt) throws {
        let selector = NSSelectorFromString("accessibilityPerformPress")
        guard control.node.responds(to: selector) else {
            throw missing("A way to press \"\(control.label)\"", file: file, line: line)
        }
        typealias Press = @convention(c) (AnyObject, Selector) -> Bool
        _ = unsafeBitCast(control.node.method(for: selector), to: Press.self)(control.node, selector)
    }

    /// Records what is missing at the test's own line, then hands back the error that stops the test.
    /// XCTest alone can report a later error that the app itself caught, so the line is recorded here.
    fileprivate static func missing(_ wanted: String, onScreen: [String] = [], file: StaticString, line: UInt) -> MissingScreenElement {
        let problem = MissingScreenElement(wanted: wanted, onScreen: onScreen)
        XCTFail(problem.description, file: file, line: line)
        return problem
    }

    /// SwiftUI's own nodes answer the accessibility messages without adopting the protocol,
    /// and answer some text with an attributed string. So every read goes through a message.
    private static func text(_ node: AnyObject, _ message: String) -> String {
        let selector = NSSelectorFromString(message)
        guard node.responds(to: selector), let answer = node.perform(selector)?.takeUnretainedValue() else { return "" }
        if let attributed = answer as? NSAttributedString { return attributed.string }
        return answer as? String ?? ""
    }

    private static func children(of node: AnyObject) -> [AnyObject] {
        let selector = NSSelectorFromString("accessibilityChildren")
        guard node.responds(to: selector), let answer = node.perform(selector)?.takeUnretainedValue() as? [AnyObject] else { return [] }
        return answer
    }

    private func collect(_ node: AnyObject, depth: Int, into found: inout [ScreenElement]) {
        guard depth < 80 else { return }
        let label = Self.text(node, "accessibilityLabel")
        found.append(ScreenElement(
            role: Self.text(node, "accessibilityRole"),
            // A menu in the button style has its name as a title, which assistive software reads as well.
            label: label.isEmpty ? Self.text(node, "accessibilityTitle") : label,
            value: Self.text(node, "accessibilityValue"),
            placeholder: Self.text(node, "accessibilityPlaceholderValue"),
            node: node
        ))
        for child in Self.children(of: node) { collect(child, depth: depth + 1, into: &found) }
    }
}

/// The app's own screens, hosted for a test.
///
/// The real `StudioShellView` runs on an isolated store in a window that is never shown, so
/// nothing appears on the screen of the person who runs the tests. No screen recording and no
/// accessibility permission is involved: the test reads its own process.
///
/// Keep away from a control that leaves the process: a menu button, a file panel, the clipboard
/// and the Finder are the real ones.
@MainActor
final class HostedStudio {
    let store: StudioStore
    /// The app's window.
    let screen: ScreenSurface
    private let window: NSWindow
    private let windowsBefore: Set<ObjectIdentifier>
    private var sheetsSeen: Set<ObjectIdentifier> = []

    init(store: StudioStore, width: CGFloat = 1360, height: CGFloat = 860) {
        self.store = store
        // SwiftUI builds its accessibility tree only for a client that asks for it.
        _ = NSApplication.shared
        for attribute in ["AXEnhancedUserInterface", "AXManualAccessibility"] {
            NSApp.accessibilitySetValue(NSNumber(value: true), forAttribute: NSAccessibility.Attribute(rawValue: attribute))
        }
        windowsBefore = Set(NSApp.windows.map(ObjectIdentifier.init))
        let host = NSHostingView(rootView: StudioShellView(store: store))
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        screen = ScreenSurface(root: host)
    }

    /// Closes the window and every sheet the test opened.
    ///
    /// Fails the test when one of them came to the screen: a test must not put a window in
    /// front of the person who runs it.
    func close(file: StaticString = #filePath, line: UInt = #line) {
        let shown = ([window] + sheetWindows()).filter(\.isVisible)
        XCTAssertEqual(shown.map(\.className), [], "a window of the hosted studio is on the screen", file: file, line: line)
        for sheet in sheetWindows() { sheet.close() }
        window.close()
    }

    /// The sheet that the last press opened.
    ///
    /// SwiftUI builds a sheet for the hidden window and never takes a closed one away. So a sheet
    /// is handed out once, when it is new. That a sheet closed shows in the store, not on the screen.
    func sheet(timeout: Duration = .seconds(3), file: StaticString = #filePath, line: UInt = #line) async throws -> ScreenSurface {
        var opened: NSView?
        _ = await screen.wait(timeout: timeout) {
            opened = sheetWindows().last { !sheetsSeen.contains(ObjectIdentifier($0)) }?.contentView
            return opened != nil
        }
        sheetsSeen.formUnion(sheetWindows().map(ObjectIdentifier.init))
        guard let opened else { throw ScreenSurface.missing("A new sheet", onScreen: screen.controls(), file: file, line: line) }
        return ScreenSurface(root: opened)
    }

    /// The first AppKit view of a kind in the app's window, such as the 3D viewport.
    /// For what the accessibility tree does not tell: what a native view draws.
    func nativeView<Kind: NSView>(_ kind: Kind.Type) -> Kind? {
        func find(in view: NSView) -> Kind? {
            if let match = view as? Kind { return match }
            for child in view.subviews {
                if let match = find(in: child) { return match }
            }
            return nil
        }
        return window.contentView.flatMap(find)
    }

    /// The colours the window draws inside `area`, one per pixel, without the window being shown.
    /// `area` is in the window, zero at its bottom left corner, as `ScreenSurface.frame(of:)` gives it.
    /// For what the accessibility tree does not tell: what a picture shows. A 3D viewport stays blank here.
    func colours(in area: CGRect) -> [ScreenColour] {
        guard let view = window.contentView, let drawn = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
        view.cacheDisplay(in: view.bounds, to: drawn)
        let perPoint = CGFloat(drawn.pixelsWide) / max(1, view.bounds.width)
        // The picture counts its rows from the top, the window from the bottom.
        let columns = Int((area.minX * perPoint).rounded(.up))..<Int((area.maxX * perPoint).rounded(.down))
        let rows = Int(((view.bounds.height - area.maxY) * perPoint).rounded(.up))..<Int(((view.bounds.height - area.minY) * perPoint).rounded(.down))
        var found: [ScreenColour] = []
        for row in rows where row >= 0 && row < drawn.pixelsHigh {
            for column in columns where column >= 0 && column < drawn.pixelsWide {
                guard let colour = drawn.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { continue }
                found.append(ScreenColour(
                    red: Int((colour.redComponent * 255).rounded()), green: Int((colour.greenComponent * 255).rounded()),
                    blue: Int((colour.blueComponent * 255).rounded())
                ))
            }
        }
        return found
    }

    /// The windows SwiftUI made for this studio's sheets, oldest first.
    private func sheetWindows() -> [NSWindow] {
        NSApp.windows.filter {
            $0 !== window && !windowsBefore.contains(ObjectIdentifier($0)) && $0.className.contains("SheetPresentationWindow")
        }
    }
}
