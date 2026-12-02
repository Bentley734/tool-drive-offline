import AppKit

private final class GlassNavigationButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
}

/// The window overlays this view on the web header only while native glass is enabled.
@available(macOS 26.0, *)
final class LiquidGlassToolbar: NSView {
    private let onAction: (String) -> Void
    private let glass = NSGlassEffectView()
    private let controls = NSView()
    private let divider = NSBox()
    private let settings = GlassNavigationButton()
    private let library = GlassNavigationButton()
    private let plex = GlassNavigationButton()
    private let updates = GlassNavigationButton()
    private var compact = false
    private var themeTransparency = 50
    private var usesThemeTransparency = false

    override var intrinsicContentSize: NSSize { NSSize(width: 300, height: 44) }

    init(onAction: @escaping (String) -> Void) {
        self.onAction = onAction
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 44))
        appearance = NSAppearance(named: .darkAqua)
        glass.frame = bounds
        glass.autoresizingMask = [.width, .height]
        glass.style = .regular
        glass.cornerRadius = 22
        addSubview(glass)
        controls.frame = bounds
        controls.autoresizingMask = [.width, .height]
        controls.wantsLayer = true
        controls.layer?.cornerCurve = .continuous
        glass.contentView = controls
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("Catalog toolbar")

        configure(library, name: "Library", action: "library", symbol: "books.vertical")
        configure(plex, name: "Plex", action: "plex", symbol: "server.rack")
        configure(updates, name: "Updates", action: "updates", symbol: "arrow.triangle.2.circlepath")
        divider.boxType = .separator
        divider.setAccessibilityElement(false)
        controls.addSubview(divider)
        configure(settings, name: "Settings", action: "settings", symbol: "gearshape")
        settings.imagePosition = .imageOnly

        update(theme: "front-row", plexConnected: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(onAction:)") }

    private func image(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                .applying(.init(paletteColors: [.labelColor])))
    }

    private func configure(_ button: NSButton, name: String, action: String, symbol: String) {
        button.identifier = NSUserInterfaceItemIdentifier(action)
        button.title = name
        button.image = image(symbol)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.imageScaling = .scaleProportionallyDown
        let type = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        button.font = type
        button.attributedTitle = NSAttributedString(string: name,
            attributes: [.font: type, .foregroundColor: NSColor.labelColor])
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.contentTintColor = .labelColor
        button.showsBorderOnlyWhileMouseInside = true
        button.target = self
        button.action = #selector(navigate(_:))
        button.focusRingType = .exterior
        button.toolTip = name
        button.setAccessibilityLabel(name)
        controls.addSubview(button)
    }

    func update(theme: String, plexConnected: Bool, updatesReady: Bool = false) {
        // Keep bright concert lights legible through the real glass material.
        // This translucent backing affects the content plane only; the outer
        // glass still supplies the live backdrop, highlights and refracted rim.
        usesThemeTransparency = theme == "liquid-glass"
        let shade: CGFloat
        switch theme {
        case "night-shift":
            glass.tintColor = NSColor.systemOrange.withAlphaComponent(0.055)
            shade = 0.08
        case "laser-grid":
            glass.tintColor = NSColor.systemTeal.withAlphaComponent(0.065)
            shade = 0.48
        case "liquid-glass":
            glass.tintColor = NSColor.systemIndigo.withAlphaComponent(0.065)
            shade = themeBackingOpacity
        case "front-row":
            glass.tintColor = nil
            shade = 0.28
        default:
            glass.tintColor = nil
            shade = 0.08
        }
        controls.layer?.backgroundColor = NSColor.black.withAlphaComponent(shade).cgColor
        plex.image = image(plexConnected ? "checkmark.circle.fill" : "server.rack")
        plex.toolTip = plexConnected ? "Plex is connected" : "Plex"
        plex.setAccessibilityHelp(plex.toolTip)
        updates.image = image(updatesReady ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
        updates.toolTip = updatesReady ? "Update ready" : "Updates"
        updates.setAccessibilityLabel(updatesReady ? "Updates, update ready" : "Updates")
    }

    private var themeBackingOpacity: CGFloat {
        let workspace = NSWorkspace.shared
        if workspace.accessibilityDisplayShouldReduceTransparency || workspace.accessibilityDisplayShouldIncreaseContrast {
            return 1
        }
        let level = CGFloat(themeTransparency) / 100
        return max(1 - 1.2 * level, 0.68 - 0.56 * level)
    }

    func setThemeTransparency(_ value: Int) {
        themeTransparency = value
        refreshThemeTransparency()
    }

    func refreshThemeTransparency() {
        guard usesThemeTransparency else { return }
        controls.layer?.backgroundColor = NSColor.black.withAlphaComponent(themeBackingOpacity).cgColor
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        glass.frame = bounds
        controls.frame = glass.bounds
        controls.layer?.cornerRadius = h * 0.5
        let isCompact = w < 270
        if compact != isCompact {
            compact = isCompact
            for button in [library, plex, updates] {
                button.imagePosition = compact ? .imageOnly : .imageLeading
            }
        }
        let inset: CGFloat = 6
        let settingsWidth: CGFloat = min(41, w * 0.22)
        let navWidth = max(0, w - 2 * inset - settingsWidth - 6)
        let height = max(0, min(32, h - 8))
        let y = (h - height) * 0.5
        var x = inset
        for (button, share) in [(library, 0.36), (plex, 0.28), (updates, 0.36)] {
            let width = navWidth * share
            button.frame = NSRect(x: x, y: y, width: width, height: height).integral
            x += width
        }
        divider.frame = NSRect(x: x + 2, y: (h - 16) * 0.5, width: 1, height: 16).integral
        settings.frame = NSRect(x: w - inset - settingsWidth, y: y, width: settingsWidth, height: height).integral
        glass.cornerRadius = h * 0.5
        if window != nil, library.nextKeyView !== plex {
            library.nextKeyView = plex
            plex.nextKeyView = updates
            updates.nextKeyView = settings
        }
    }

    func focusAction(_ action: String) {
        let target: NSView?
        switch action {
        case "library": target = library
        case "plex": target = plex
        case "updates": target = updates
        case "settings": target = settings
        default: target = nil
        }
        if let target { window?.makeFirstResponder(target) }
    }

    @objc private func navigate(_ sender: NSButton) {
        if let action = sender.identifier?.rawValue { onAction(action) }
    }
}
