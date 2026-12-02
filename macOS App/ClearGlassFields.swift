import AppKit
import CoreFoundation
import WebKit

enum CatalogGlassTransparency {
    static let kinds = ["search", "selection", "rating", "table", "panel", "border", "option", "theme"]

    static func percent(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let value = Int(exactly: number.doubleValue), (0...100).contains(value) else { return nil }
        return value
    }

    static func preferenceKey(for kind: String) -> String { "iTool.fields.transparency." + kind }

    static var saved: [String: Int] {
        kinds.reduce(into: [:]) { result, kind in
            result[kind] = percent(UserDefaults.standard.object(forKey: preferenceKey(for: kind)))
        }
    }
}

@available(macOS 26.0, *)
final class ClearGlassFields: NSView, NSSearchFieldDelegate {
    private final class SearchField: NSSearchField {
        private weak var insetEditor: NSTextView?
        private var originalInset: CGFloat = 0

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            if let editor = currentEditor() as? NSTextView, let searchCell = cell as? NSSearchFieldCell {
                // An unbordered search field can get a full-width editor that starts under its glyph.
                let editorRect = convert(editor.bounds, from: editor)
                let minimumTextX = searchCell.searchButtonRect(forBounds: bounds).maxX + 8
                let inset = min(minimumTextX - editorRect.minX, max(0, (editorRect.width - 24) / 2))
                if editor.textContainerInset.width < inset {
                    insetEditor = editor
                    originalInset = editor.textContainerInset.width
                    editor.textContainerInset.width = inset
                }
            }
            return true
        }

        override func textDidEndEditing(_ notification: Notification) {
            if let editor = insetEditor { editor.textContainerInset.width = originalInset }
            insetEditor = nil
            super.textDidEndEditing(notification)
        }
    }

    private final class SearchContent: NSView {
        let field: NSSearchField

        init(field: NSSearchField) {
            self.field = field
            super.init(frame: .zero)
            // The glass view fills its content view. Keep the search field at its native line height inside it.
            field.translatesAutoresizingMaskIntoConstraints = false
            addSubview(field)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
                field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
                field.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func mouseDown(with event: NSEvent) {
            if field.isEnabled { window?.makeFirstResponder(field) }
        }
    }

    private final class RatingContent: NSView {
        let field = NSTextField()
        let stepper = NSStepper()
        var forwardScroll: ((NSEvent) -> Void)?

        override init(frame: NSRect) {
            super.init(frame: frame)
            field.isBordered = false
            field.drawsBackground = false
            field.cell?.usesSingleLineMode = true
            field.font = .systemFont(ofSize: 16, weight: .medium)
            field.focusRingType = .exterior
            field.setAccessibilityHelp("Enter a rating from 0 to 10. Use the arrow keys to adjust by half a point.")
            stepper.minValue = 0
            stepper.maxValue = 10
            stepper.increment = 0.5
            stepper.valueWraps = false
            stepper.setAccessibilityLabel("Adjust minimum sound rating")
            let suffix = NSTextField(labelWithString: "/ 10")
            suffix.textColor = .secondaryLabelColor
            suffix.setAccessibilityElement(false)
            for view in [field, stepper, suffix] {
                view.translatesAutoresizingMaskIntoConstraints = false
                addSubview(view)
            }
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                field.trailingAnchor.constraint(equalTo: stepper.leadingAnchor, constant: -6),
                field.centerYAnchor.constraint(equalTo: centerYAnchor),
                stepper.trailingAnchor.constraint(equalTo: suffix.leadingAnchor, constant: -10),
                stepper.centerYAnchor.constraint(equalTo: centerYAnchor),
                suffix.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
                suffix.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func mouseDown(with event: NSEvent) {
            if field.isEnabled { window?.makeFirstResponder(field) }
        }

        override func scrollWheel(with event: NSEvent) {
            if let forwardScroll = forwardScroll { forwardScroll(event) }
            else { super.scrollWheel(with: event) }
        }
    }

    override var isFlipped: Bool { true }
    private var boxes = [String: NSGlassEffectView]()
    private var controls = [String: NSControl]()
    private var lastValues = [String: String]()
    var change: ((String, String) -> Void)?
    var navigateFromRating: ((String, Bool) -> Void)?
    var forwardRatingScroll: ((NSEvent) -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
    func focus(_ id: String) { if let control = controls[id] { window?.makeFirstResponder(control) } }
    func update(_ rows: [[String: Any]], scale: CGFloat) {
        let ids = Set(rows.compactMap { $0["id"] as? String })
        for id in Array(boxes.keys) where !ids.contains(id) { boxes.removeValue(forKey: id)?.removeFromSuperview(); controls.removeValue(forKey: id); lastValues.removeValue(forKey: id) }
        for row in rows.prefix(80) {
            guard let id = row["id"] as? String, id.range(of: "^field-[0-9]{1,6}$", options: .regularExpression) != nil,
                  let kind = row["kind"] as? String, ["search", "selection", "rating"].contains(kind),
                  let x = row["x"] as? Double, let y = row["y"] as? Double,
                  let width = row["width"] as? Double, let height = row["height"] as? Double,
                  [x,y,width,height].allSatisfy({ $0.isFinite }), x >= 0, y >= 0, width > 0, height > 0 else { continue }
            let frame = NSRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
            guard frame.maxX <= bounds.width + 2, frame.maxY <= bounds.height + 2 else { continue }
            let box: NSGlassEffectView
            let control: NSControl
            if let existing = boxes[id], let field = controls[id] { box = existing; control = field }
            else {
                box = NSGlassEffectView(); box.style = .clear; box.cornerRadius = 12
                // The effect is optional at runtime so the app can also build with the macOS 26 SDK.
                if #available(macOS 27.0, *), box.responds(to: NSSelectorFromString("setEffectIsInteractive:")) {
                    box.setValue(true, forKey: "effectIsInteractive")
                }
                if kind == "search" {
                    let field = SearchField()
                    field.isBordered = false; field.drawsBackground = false; field.focusRingType = .exterior
                    field.delegate = self; field.sendsSearchStringImmediately = true
                    field.target = self; field.action = #selector(searchValue(_:))
                    box.contentView = SearchContent(field: field)
                    control = field
                } else if kind == "rating" {
                    let content = RatingContent(frame: .zero)
                    content.forwardScroll = forwardRatingScroll
                    content.field.delegate = self
                    content.stepper.target = self
                    content.stepper.action = #selector(stepRating(_:))
                    box.contentView = content
                    control = content.field
                } else {
                    let field = NSPopUpButton(frame: .zero, pullsDown: false)
                    field.isBordered = false; field.focusRingType = .exterior
                    field.target = self; field.action = #selector(selectValue(_:))
                    field.autoresizingMask = [.width, .height]
                    box.contentView = field
                    control = field
                }
                control.identifier = NSUserInterfaceItemIdentifier(id)
                addSubview(box); boxes[id] = box; controls[id] = control
            }
            box.frame = frame
            let transparency = CatalogGlassTransparency.percent(row["transparency"]) ?? 100
            // Adjust the glass treatment while keeping native control labels and focus rings opaque.
            let tint = transparency == 100 ? nil : NSColor(white: 0.08, alpha: 0.82 * CGFloat(100 - transparency) / 100)
            if box.tintColor != tint { box.tintColor = tint }
            control.isEnabled = !(row["disabled"] as? Bool ?? false)
            control.setAccessibilityLabel(row["label"] as? String ?? "Selection")
            let value = row["value"] as? String ?? ""
            let previous = lastValues.updateValue(value, forKey: id)
            if let rating = box.contentView as? RatingContent {
                rating.stepper.isEnabled = control.isEnabled
                let number = Self.ratingNumber(value) ?? 0
                rating.stepper.doubleValue = number
                let display = Self.ratingDisplay(number)
                if let editor = rating.field.currentEditor() as? NSTextView {
                    if value != previous && Self.ratingNumber(editor.string) != number { editor.string = display }
                } else if rating.field.stringValue != display { rating.field.stringValue = display }
            } else if let search = control as? NSSearchField {
                if search.stringValue != value { search.stringValue = value }
                search.placeholderString = row["placeholder"] as? String
            } else if let picker = control as? NSPopUpButton {
                picker.frame = box.bounds.insetBy(dx: 7, dy: 3)
                let options = row["options"] as? [[String: Any]] ?? []
                let old = picker.itemArray.map { [$0.representedObject as? String ?? "", $0.title, $0.isEnabled ? "1" : "0"] }
                let new = options.prefix(2000).map { [$0["value"] as? String ?? "", $0["title"] as? String ?? "", ($0["disabled"] as? Bool ?? false) ? "0" : "1"] }
                if old != new {
                    picker.removeAllItems()
                    for item in new {
                        // NSMenu permits duplicate visible titles; identities remain the option values.
                        let entry = NSMenuItem(title: item[1], action: nil, keyEquivalent: "")
                        entry.representedObject = item[0]; entry.identifier = NSUserInterfaceItemIdentifier(id)
                        entry.target = self; entry.action = #selector(selectMenuItem(_:)); entry.isEnabled = item[2] == "1"
                        picker.menu?.addItem(entry)
                    }
                    picker.menu?.autoenablesItems = false
                }
                if let index = picker.itemArray.firstIndex(where: { $0.representedObject as? String == value }) { picker.selectItem(at: index) }
            }
        }
    }
    private func emit(_ id: String, _ value: String) {
        guard lastValues[id] != value else { return }
        lastValues[id] = value; change?(id, value)
    }
    @objc private func searchValue(_ sender: NSSearchField) {
        guard let id = sender.identifier?.rawValue else { return }
        emit(id, sender.stringValue)
    }
    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let id = field.identifier?.rawValue else { return }
        if field is NSSearchField { emit(id, field.stringValue) }
        else if let rating = field.superview as? RatingContent, rating.field.isEnabled {
            let text = field.currentEditor()?.string ?? field.stringValue
            guard let number = Self.ratingNumber(text) ?? (text.isEmpty ? 0 : nil) else { return }
            rating.stepper.doubleValue = number
            emit(id, Self.ratingValue(number))
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let rating = field.superview as? RatingContent,
              let id = field.identifier?.rawValue, field.isEnabled else { return }
        let number = Self.ratingNumber(field.stringValue) ?? Self.ratingNumber(lastValues[id] ?? "") ?? 0
        setRating(number, in: rating, id: id, editing: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let rating = control.superview as? RatingContent, let id = control.identifier?.rawValue else { return false }
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            advanceRating(in: rating, id: id, up: commandSelector == #selector(NSResponder.moveUp(_:)))
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            guard let navigateFromRating = navigateFromRating else { return false }
            navigateFromRating(id, commandSelector == #selector(NSResponder.insertBacktab(_:)))
        default:
            return false
        }
        return true
    }

    private static func ratingNumber(_ text: String) -> Double? {
        let separator = Locale.current.decimalSeparator ?? "."
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: separator, with: ".")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return min(10, max(0, value))
    }

    private static func ratingValue(_ number: Double) -> String {
        number == number.rounded() ? String(Int(number)) : String(number)
    }

    private static func ratingDisplay(_ number: Double) -> String {
        ratingValue(number).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
    }

    private func setRating(_ number: Double, in rating: RatingContent, id: String, editing: Bool = true) {
        let display = Self.ratingDisplay(number)
        if editing, let editor = rating.field.currentEditor() as? NSTextView { editor.string = display }
        else { rating.field.stringValue = display }
        rating.stepper.doubleValue = number
        emit(id, Self.ratingValue(number))
    }

    private func advanceRating(in rating: RatingContent, id: String, up: Bool) {
        let current = Self.ratingNumber(lastValues[id] ?? "") ?? 0
        let stepped = up ? (current * 2).rounded(.down) + 1 : (current * 2).rounded(.up) - 1
        setRating(min(10, max(0, stepped / 2)), in: rating, id: id)
    }

    @objc private func stepRating(_ sender: NSStepper) {
        guard let rating = sender.superview as? RatingContent, let id = rating.field.identifier?.rawValue,
              rating.field.isEnabled else { return }
        let current = Self.ratingNumber(lastValues[id] ?? "") ?? 0
        if sender.doubleValue != current { advanceRating(in: rating, id: id, up: sender.doubleValue > current) }
    }
    @objc private func selectMenuItem(_ sender: NSMenuItem) {
        guard let id = sender.identifier?.rawValue, let value = sender.representedObject as? String else { return }
        emit(id, value)
    }
    @objc private func selectValue(_ sender: NSPopUpButton) {
        guard let id = sender.identifier?.rawValue, let value = sender.selectedItem?.representedObject as? String else { return }
        emit(id, value)
    }
}

extension AppDelegate {
    func handleFieldAppearance(_ payload: [String: Any]) {
        let action = payload["action"] as? String
        if action == "previewThemeTransparency" {
            if let value = CatalogGlassTransparency.percent(payload["value"]) {
                previewCatalogGlassThemeTransparency(value)
            }
            return
        }
        if action == "transparency" {
            guard let kind = payload["kind"] as? String, CatalogGlassTransparency.kinds.contains(kind),
                  let value = CatalogGlassTransparency.percent(payload["value"]) else { return }
            UserDefaults.standard.set(value, forKey: CatalogGlassTransparency.preferenceKey(for: kind))
            if kind == "theme" { previewCatalogGlassThemeTransparency(value) }
            return
        }
        if payload["action"] as? String == "style", payload["kind"] as? String == "panel",
           let value = payload["value"] as? String {
            setCatalogPanelColor(value)
            return
        }
        if action == "style", let kind = payload["kind"] as? String,
           let tab = CatalogTabTextColor(rawValue: kind), let value = payload["value"] as? String {
            tab.set(value)
            return
        }
        if payload["action"] as? String == "style", let kind = payload["kind"] as? String,
           ["search", "selection", "rating", "table", "border", "option"].contains(kind), let value = payload["value"] as? String,
           CatalogPanelColor.supports(value) {
            UserDefaults.standard.set(value, forKey: "iTool.fields." + kind)
            return
        }
        guard #available(macOS 26.0, *), let content = window?.contentView else { return }
        if clearFieldView == nil {
            let overlay = ClearGlassFields(frame: content.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.change = { [weak self] id, value in
                guard let self = self else { return }
                self.web.evaluateJavaScript("window.applyNativeFieldValue?.(...\(self.javascriptJSON([id, value])))", completionHandler: nil)
            }
            overlay.navigateFromRating = { [weak self] id, backwards in
                guard let self = self else { return }
                self.window?.makeFirstResponder(self.web)
                self.web.evaluateJavaScript("window.focusAfterNativeRating?.(...\(self.javascriptJSON([id, backwards])))", completionHandler: nil)
            }
            overlay.forwardRatingScroll = { [weak self] event in self?.web.scrollWheel(with: event) }
            content.addSubview(overlay, positioned: .above, relativeTo: web)
            clearFieldView = overlay
        }
        guard let overlay = clearFieldView as? ClearGlassFields else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            overlay.update([], scale: 1); return
        }
        if payload["action"] as? String == "focus", let id = payload["id"] as? String { overlay.focus(id) }
        else if let fields = payload["fields"] as? [[String: Any]] { overlay.update(fields, scale: web.pageZoom) }
    }
}
