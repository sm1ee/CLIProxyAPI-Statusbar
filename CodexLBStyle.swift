import AppKit
import Combine
import SwiftUI

import UserNotifications

private enum VisualStyle {
    static let menuWidth: CGFloat = 400
    static let inset: CGFloat = 14
    static let contentWidth: CGFloat = menuWidth - inset * 2
    /// Account card with one detail line per window; a window whose countdown and estimate cannot
    /// share a row adds `accountCardDetailLineHeight`.
    static let accountCardHeight: CGFloat = 146
    static let accountCardDetailLineHeight: CGFloat = 18
    static let cardRadius: CGFloat = 10
    static let cardPadding: CGFloat = 12
    static let sectionHeaderHeight: CGFloat = 30

    static let panelBackground = NSColor.clear
    /// Set from Settings > Brightness; scales the neutral surfaces below (cards, tracks, chart).
    static var intensity: CGFloat = 1

    static var cardBackground: NSColor { NSColor.labelColor.withAlphaComponent(min(0.05 * intensity, 0.2)) }
    static var border: NSColor { NSColor.labelColor.withAlphaComponent(min(0.08 * intensity, 0.25)) }
    static let textPrimary = NSColor.labelColor
    static let textSecondary = NSColor.secondaryLabelColor
    static let textMuted = NSColor.tertiaryLabelColor
    static var track: NSColor { NSColor.labelColor.withAlphaComponent(min(0.10 * intensity, 0.3)) }
    static var trackDim: NSColor { NSColor.labelColor.withAlphaComponent(min(0.07 * intensity, 0.22)) }
    static let green = NSColor.systemGreen
    static let greenDim = NSColor.systemGreen.withAlphaComponent(0.16)
    static let amber = NSColor.systemOrange
    static let amberDim = NSColor.systemOrange.withAlphaComponent(0.16)
    static let red = NSColor.systemRed
    static let redDim = NSColor.systemRed.withAlphaComponent(0.16)
    static let blue = NSColor.controlAccentColor
    static let blueDim = NSColor.controlAccentColor.withAlphaComponent(0.16)
    static var chart: NSColor { NSColor.labelColor.withAlphaComponent(min(0.18 + 0.1 * intensity, 0.6)) }
    static var labelWash: NSColor { NSColor.labelColor.withAlphaComponent(min(0.07 * intensity, 0.22)) }
}

private extension NSColor {
    /// Layer colors are static CGColors, so resolve dynamic colors against the app's current appearance.
    var resolvedCG: CGColor {
        var result = cgColor
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            result = self.cgColor
        }
        return result
    }
}

private class RoundedPanelView: NSView {
    init(width: CGFloat, height: CGFloat, background: NSColor = VisualStyle.panelBackground) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        wantsLayer = true
        layer?.backgroundColor = background.resolvedCG
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class DotView: NSView {
    private let color: NSColor

    init(color: NSColor, size: CGFloat = 7) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = color.resolvedCG
        layer?.cornerRadius = size / 2
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class BadgeView: NSButton {
    enum Tone {
        case neutral
        case active
        case warning
        case danger
        case burnFirst
        case preserve

        /// Tinted pill: accent text on a faint wash of the same accent, no hard border.
        private var accent: NSColor {
            switch self {
            case .neutral:
                return VisualStyle.textSecondary
            case .active:
                return VisualStyle.green
            case .warning, .burnFirst:
                return VisualStyle.amber
            case .danger:
                return VisualStyle.red
            case .preserve:
                return VisualStyle.blue
            }
        }

        var background: NSColor {
            self == .neutral ? VisualStyle.labelWash : accent.withAlphaComponent(0.14)
        }

        var border: NSColor {
            self == .neutral ? VisualStyle.border : accent.withAlphaComponent(0.22)
        }

        var text: NSColor {
            accent
        }
    }

    let accountId: String?
    let currentValue: String?
    private let tone: Tone
    private var hoverTrackingArea: NSTrackingArea?

    init(
        text: String,
        tone: Tone,
        dot: Bool = false,
        symbolName: String? = nil,
        accountId: String? = nil,
        currentValue: String? = nil,
        target: AnyObject? = nil,
        action: Selector? = nil,
        enabled: Bool = true,
        busy: Bool = false
    ) {
        self.accountId = accountId
        self.currentValue = currentValue
        self.tone = tone
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        title = ""
        self.target = target
        self.action = action
        isEnabled = enabled && target != nil && action != nil
        alphaValue = busy ? 0.55 : 1
        setAccessibilityLabel(text)
        wantsLayer = true
        layer?.backgroundColor = tone.background.resolvedCG
        layer?.borderColor = tone.border.resolvedCG
        layer?.borderWidth = 1
        layer?.cornerRadius = 11

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        var markerWidth: CGFloat = 0
        if let symbolName {
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: text)
            image.contentTintColor = tone.text
            image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            NSLayoutConstraint.activate([
                image.widthAnchor.constraint(equalToConstant: 11),
                image.heightAnchor.constraint(equalToConstant: 11),
            ])
            stack.addArrangedSubview(image)
            markerWidth = 16
        } else if dot {
            stack.addArrangedSubview(DotView(color: tone.text, size: 6))
            markerWidth = 11
        }
        let label = makeLabel(text, size: 11, weight: .medium, color: tone.text)
        stack.addArrangedSubview(label)
        let leadingPadding: CGFloat = markerWidth > 0 ? 8 : 10
        let contentWidth = label.intrinsicContentSize.width + leadingPadding + markerWidth + 10

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 22),
            widthAnchor.constraint(equalToConstant: ceil(contentWidth)),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leadingPadding),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else {
            return
        }
        layer?.borderWidth = 1
        layer?.borderColor = tone.text.withAlphaComponent(0.5).resolvedCG
        layer?.backgroundColor = tone.text.withAlphaComponent(0.24).resolvedCG
    }

    override func mouseExited(with event: NSEvent) {
        layer?.borderWidth = 1
        layer?.borderColor = tone.border.resolvedCG
        layer?.backgroundColor = tone.background.resolvedCG
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else {
            return
        }
        alphaValue = 0.68
        super.mouseDown(with: event)
        alphaValue = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

/// Compact chip button used in section headers (Sort, Filter).
private final class HeaderChipButton: NSButton {
    private var hoverTrackingArea: NSTrackingArea?

    init(title: String?, symbolName: String, active: Bool, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        setButtonType(.momentaryChange)
        self.target = target
        self.action = action
        wantsLayer = true
        layer?.cornerRadius = 9
        let color = active ? VisualStyle.blue : VisualStyle.textSecondary
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title ?? symbolName)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        contentTintColor = color
        if let title {
            imagePosition = .imageLeading
            imageHugsTitle = true
            attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: color,
            ])
        } else {
            imagePosition = .imageOnly
            self.title = ""
        }
        heightAnchor.constraint(equalToConstant: 18).isActive = true
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 10, height: 18)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverTrackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = VisualStyle.labelWash.resolvedCG
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private func providerTint(_ kind: ProviderKind) -> NSColor {
    switch kind {
    case .claude:
        return NSColor(srgbRed: 0xD9 / 255.0, green: 0x77 / 255.0, blue: 0x57 / 255.0, alpha: 1) // #D97757
    case .codex, .copilot, .xai, .antigravity, .other:
        // Official OpenAI / GitHub Copilot / Grok marks are monochrome (white on dark, black on light).
        return NSColor.labelColor
    case .gemini:
        return NSColor(srgbRed: 0x31 / 255.0, green: 0x86 / 255.0, blue: 0xFF / 255.0, alpha: 1) // #3186FF
    case .qwen:
        return NSColor(srgbRed: 0x61 / 255.0, green: 0x5C / 255.0, blue: 0xED / 255.0, alpha: 1) // #615CED
    case .kimi:
        return NSColor(srgbRed: 0x17 / 255.0, green: 0x83 / 255.0, blue: 0xFF / 255.0, alpha: 1) // #1783FF
    }
}

private func providerHasBrandColor(_ kind: ProviderKind) -> Bool {
    switch kind {
    case .claude, .gemini, .qwen, .kimi:
        return true
    case .codex, .copilot, .xai, .antigravity, .other:
        return false
    }
}

private func menuBarProviderColor(_ kind: ProviderKind, mode: MeterColors) -> NSColor {
    guard mode == .full, providerHasBrandColor(kind) else {
        return menuBarInk()
    }
    return providerTint(kind)
}

private enum OfficialProviderSVG {
    /// Official 24x24 SVG paths (even-odd fill) for each supported provider.
    static func paths(for kind: ProviderKind) -> [String]? {
        switch kind {
        case .claude:
            return ["M4.709 15.955l4.72-2.647.08-.23-.08-.128H9.2l-.79-.048-2.698-.073-2.339-.097-2.266-.122-.571-.121L0 11.784l.055-.352.48-.321.686.06 1.52.103 2.278.158 1.652.097 2.449.255h.389l.055-.157-.134-.098-.103-.097-2.358-1.596-2.552-1.688-1.336-.972-.724-.491-.364-.462-.158-1.008.656-.722.881.06.225.061.893.686 1.908 1.476 2.491 1.833.365.304.145-.103.019-.073-.164-.274-1.355-2.446-1.446-2.49-.644-1.032-.17-.619a2.97 2.97 0 01-.104-.729L6.283.134 6.696 0l.996.134.42.364.62 1.414 1.002 2.229 1.555 3.03.456.898.243.832.091.255h.158V9.01l.128-1.706.237-2.095.23-2.695.08-.76.376-.91.747-.492.584.28.48.685-.067.444-.286 1.851-.559 2.903-.364 1.942h.212l.243-.242.985-1.306 1.652-2.064.73-.82.85-.904.547-.431h1.033l.76 1.129-.34 1.166-1.064 1.347-.881 1.142-1.264 1.7-.79 1.36.073.11.188-.02 2.856-.606 1.543-.28 1.841-.315.833.388.091.395-.328.807-1.969.486-2.309.462-3.439.813-.042.03.049.061 1.549.146.662.036h1.622l3.02.225.79.522.474.638-.079.485-1.215.62-1.64-.389-3.829-.91-1.312-.329h-.182v.11l1.093 1.068 2.006 1.81 2.509 2.33.127.578-.322.455-.34-.049-2.205-1.657-.851-.747-1.926-1.62h-.128v.17l.444.649 2.345 3.521.122 1.08-.17.353-.608.213-.668-.122-1.374-1.925-1.415-2.167-1.143-1.943-.14.08-.674 7.254-.316.37-.729.28-.607-.461-.322-.747.322-1.476.389-1.924.315-1.53.286-1.9.17-.632-.012-.042-.14.018-1.434 1.967-2.18 2.945-1.726 1.845-.414.164-.717-.37.067-.662.401-.589 2.388-3.036 1.44-1.882.93-1.086-.006-.158h-.055L4.132 18.56l-1.13.146-.487-.456.061-.746.231-.243 1.908-1.312-.006.006z"]
        case .codex:
            return ["M9.205 8.658v-2.26c0-.19.072-.333.238-.428l4.543-2.616c.619-.357 1.356-.523 2.117-.523 2.854 0 4.662 2.212 4.662 4.566 0 .167 0 .357-.024.547l-4.71-2.759a.797.797 0 00-.856 0l-5.97 3.473zm10.609 8.8V12.06c0-.333-.143-.57-.429-.737l-5.97-3.473 1.95-1.118a.433.433 0 01.476 0l4.543 2.617c1.309.76 2.189 2.378 2.189 3.948 0 1.808-1.07 3.473-2.76 4.163zM7.802 12.703l-1.95-1.142c-.167-.095-.239-.238-.239-.428V5.899c0-2.545 1.95-4.472 4.591-4.472 1 0 1.927.333 2.712.928L8.23 5.067c-.285.166-.428.404-.428.737v6.898zM12 15.128l-2.795-1.57v-3.33L12 8.658l2.795 1.57v3.33L12 15.128zm1.796 7.23c-1 0-1.927-.332-2.712-.927l4.686-2.712c.285-.166.428-.404.428-.737v-6.898l1.974 1.142c.167.095.238.238.238.428v5.233c0 2.545-1.974 4.472-4.614 4.472zm-5.637-5.303l-4.544-2.617c-1.308-.761-2.188-2.378-2.188-3.948A4.482 4.482 0 014.21 6.327v5.423c0 .333.143.571.428.738l5.947 3.449-1.95 1.118a.432.432 0 01-.476 0zm-.262 3.9c-2.688 0-4.662-2.021-4.662-4.519 0-.19.024-.38.047-.57l4.686 2.71c.286.167.571.167.856 0l5.97-3.448v2.26c0 .19-.07.333-.237.428l-4.543 2.616c-.619.357-1.356.523-2.117.523zm5.899 2.83a5.947 5.947 0 005.827-4.756C22.287 18.339 24 15.84 24 13.296c0-1.665-.713-3.282-1.998-4.448.119-.5.19-.999.19-1.498 0-3.401-2.759-5.947-5.946-5.947-.642 0-1.26.095-1.88.31A5.962 5.962 0 0010.205 0a5.947 5.947 0 00-5.827 4.757C1.713 5.447 0 7.945 0 10.49c0 1.666.713 3.283 1.998 4.448-.119.5-.19 1-.19 1.499 0 3.401 2.759 5.946 5.946 5.946.642 0 1.26-.095 1.88-.309a5.96 5.96 0 004.162 1.713z"]
        case .copilot:
            return ["M19.245 5.364c1.322 1.36 1.877 3.216 2.11 5.817.622 0 1.2.135 1.592.654l.73.964c.21.278.323.61.323.955v2.62c0 .339-.173.669-.453.868C20.239 19.602 16.157 21.5 12 21.5c-4.6 0-9.205-2.583-11.547-4.258-.28-.2-.452-.53-.453-.868v-2.62c0-.345.113-.679.321-.956l.73-.963c.392-.517.974-.654 1.593-.654l.029-.297c.25-2.446.81-4.213 2.082-5.52 2.461-2.54 5.71-2.851 7.146-2.864h.198c1.436.013 4.685.323 7.146 2.864zm-7.244 4.328c-.284 0-.613.016-.962.05-.123.447-.305.85-.57 1.108-1.05 1.023-2.316 1.18-2.994 1.18-.638 0-1.306-.13-1.851-.464-.516.165-1.012.403-1.044.996a65.882 65.882 0 00-.063 2.884l-.002.48c-.002.563-.005 1.126-.013 1.69.002.326.204.63.51.765 2.482 1.102 4.83 1.657 6.99 1.657 2.156 0 4.504-.555 6.985-1.657a.854.854 0 00.51-.766c.03-1.682.006-3.372-.076-5.053-.031-.596-.528-.83-1.046-.996-.546.333-1.212.464-1.85.464-.677 0-1.942-.157-2.993-1.18-.266-.258-.447-.661-.57-1.108-.32-.032-.64-.049-.96-.05zm-2.525 4.013c.539 0 .976.426.976.95v1.753c0 .525-.437.95-.976.95a.964.964 0 01-.976-.95v-1.752c0-.525.437-.951.976-.951zm5 0c.539 0 .976.426.976.95v1.753c0 .525-.437.95-.976.95a.964.964 0 01-.976-.95v-1.752c0-.525.437-.951.976-.951zM7.635 5.087c-1.05.102-1.935.438-2.385.906-.975 1.037-.765 3.668-.21 4.224.405.394 1.17.657 1.995.657h.09c.649-.013 1.785-.176 2.73-1.11.435-.41.705-1.433.675-2.47-.03-.834-.27-1.52-.63-1.813-.39-.336-1.275-.482-2.265-.394zm6.465.394c-.36.292-.6.98-.63 1.813-.03 1.037.24 2.06.675 2.47.968.957 2.136 1.104 2.776 1.11h.044c.825 0 1.59-.263 1.995-.657.555-.556.765-3.187-.21-4.224-.45-.468-1.335-.804-2.385-.906-.99-.088-1.875.058-2.265.394zM12 7.615c-.24 0-.525.015-.84.044.03.16.045.336.06.526l-.001.159a2.94 2.94 0 01-.014.25c.225-.022.425-.027.612-.028h.366c.187 0 .387.006.612.028-.015-.146-.015-.277-.015-.409.015-.19.03-.365.06-.526a9.29 9.29 0 00-.84-.044z"]
        case .gemini:
            return ["M20.616 10.835a14.147 14.147 0 01-4.45-3.001 14.111 14.111 0 01-3.678-6.452.503.503 0 00-.975 0 14.134 14.134 0 01-3.679 6.452 14.155 14.155 0 01-4.45 3.001c-.65.28-1.318.505-2.002.678a.502.502 0 000 .975c.684.172 1.35.397 2.002.677a14.147 14.147 0 014.45 3.001 14.112 14.112 0 013.679 6.453.502.502 0 00.975 0c.172-.685.397-1.351.677-2.003a14.145 14.145 0 013.001-4.45 14.113 14.113 0 016.453-3.678.503.503 0 000-.975 13.245 13.245 0 01-2.003-.678z"]
        case .antigravity:
            return ["M21.751 22.607c1.34 1.005 3.35.335 1.508-1.508C17.73 15.74 18.904 1 12.037 1 5.17 1 6.342 15.74.815 21.1c-2.01 2.009.167 2.511 1.507 1.506 5.192-3.517 4.857-9.714 9.715-9.714 4.857 0 4.522 6.197 9.714 9.715z"]
        case .xai:
            return ["M9.27 15.29l7.978-5.897c.391-.29.95-.177 1.137.272.98 2.369.542 5.215-1.41 7.169-1.951 1.954-4.667 2.382-7.149 1.406l-2.711 1.257c3.889 2.661 8.611 2.003 11.562-.953 2.341-2.344 3.066-5.539 2.388-8.42l.006.007c-.983-4.232.242-5.924 2.75-9.383.06-.082.12-.164.179-.248l-3.301 3.305v-.01L9.267 15.292M7.623 16.723c-2.792-2.67-2.31-6.801.071-9.184 1.761-1.763 4.647-2.483 7.166-1.425l2.705-1.25a7.808 7.808 0 00-1.829-1A8.975 8.975 0 005.984 5.83c-2.533 2.536-3.33 6.436-1.962 9.764 1.022 2.487-.653 4.246-2.34 6.022-.599.63-1.199 1.259-1.682 1.925l7.62-6.815"]
        case .qwen:
            return ["M19.713 2.825h-5.907c0-.251-.066-.503-.196-.728L12.819.728A1.46 1.46 0 0 0 11.559 0h-1.58c-.52 0-1 .275-1.26.728l-2.42 4.19a1.45 1.45 0 0 0 0 1.453l.791 1.37c.26.448.74.727 1.26.727h11.36c.52 0 1-.275 1.26-.728l.79-1.37a1.45 1.45 0 0 0 0-1.451l-.79-1.37a1.46 1.46 0 0 0-1.26-.728zM.195 9.905l2.951 5.115a1.46 1.46 0 0 0-.531.531l-.791 1.37a1.45 1.45 0 0 0 0 1.452l.79 1.37c.26.448.74.727 1.26.727h4.84c.52 0 1-.275 1.26-.728l.79-1.37a1.45 1.45 0 0 0 0-1.451L5.086 7.083a1.46 1.46 0 0 0-1.26-.728h-1.58c-.52 0-1 .276-1.26.728l-.79 1.37a1.45 1.45 0 0 0 0 1.452m15.888 13.367 2.951-5.115c.217.125.469.196.728.196h1.582c.52 0 1-.275 1.26-.728l.79-1.37a1.45 1.45 0 0 0 0-1.451l-2.42-4.191a1.46 1.46 0 0 0-1.259-.728h-1.582c-.52 0-1 .276-1.259.728l-5.678 9.838a1.45 1.45 0 0 0 0 1.452l.79 1.37c.26.448.74.727 1.26.727h1.582c.52 0 1-.275 1.26-.728z"]
        case .kimi:
            return [
                "M21.846 0a1.923 1.923 0 110 3.846H20.15a.226.226 0 01-.227-.226V1.923C19.923.861 20.784 0 21.846 0z",
                "M11.065 11.199l7.257-7.2c.137-.136.06-.41-.116-.41H14.3a.164.164 0 00-.117.051l-7.82 7.756c-.122.12-.302.013-.302-.179V3.82c0-.127-.083-.23-.185-.23H3.186c-.103 0-.186.103-.186.23V19.77c0 .128.083.23.186.23h2.69c.103 0 .186-.102.186-.23v-3.25c0-.069.025-.135.069-.178l2.424-2.406a.158.158 0 01.205-.023l6.484 4.772a7.677 7.677 0 003.453 1.283c.108.012.2-.095.2-.23v-3.06c0-.117-.07-.212-.164-.227a5.028 5.028 0 01-2.027-.807l-5.613-4.064c-.117-.078-.132-.279-.028-.381z",
            ]
        case .other:
            return nil
        }
    }

    private static var cache: [ProviderKind: CGPath] = [:]

    @MainActor
    static func cgPath(for kind: ProviderKind) -> CGPath? {
        if let existing = cache[kind] { return existing }
        guard let dList = paths(for: kind) else { return nil }
        let combined = CGMutablePath()
        for d in dList {
            parseSVGPath(d, into: combined)
        }
        cache[kind] = combined
        return combined
    }

    private static func parseSVGPath(_ d: String, into path: CGMutablePath) {
        let chars = Array(d.utf8)
        let count = chars.count
        var i = 0

        func skipSeparators() {
            while i < count {
                let c = chars[i]
                if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x2C { // space, tab, nl, cr, ','
                    i += 1
                } else {
                    break
                }
            }
        }

        func isLetter(_ c: UInt8) -> Bool {
            (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
        }

        func readFlag() -> Bool? {
            skipSeparators()
            guard i < count else { return nil }
            let c = chars[i]
            if c == 48 { i += 1; return false } // '0'
            if c == 49 { i += 1; return true }  // '1'
            return nil
        }

        func readNumber() -> CGFloat? {
            skipSeparators()
            guard i < count else { return nil }
            let start = i
            if chars[i] == 43 || chars[i] == 45 { i += 1 } // '+' or '-'
            var hasDigits = false
            while i < count && chars[i] >= 48 && chars[i] <= 57 {
                hasDigits = true
                i += 1
            }
            if i < count && chars[i] == 46 { // '.'
                i += 1
                while i < count && chars[i] >= 48 && chars[i] <= 57 {
                    hasDigits = true
                    i += 1
                }
            }
            guard hasDigits else {
                i = start
                return nil
            }
            if i < count && (chars[i] == 101 || chars[i] == 69) { // 'e' or 'E'
                let expStart = i
                i += 1
                if i < count && (chars[i] == 43 || chars[i] == 45) { i += 1 }
                var expDigits = false
                while i < count && chars[i] >= 48 && chars[i] <= 57 {
                    expDigits = true
                    i += 1
                }
                if !expDigits { i = expStart }
            }
            let slice = String(decoding: chars[start..<i], as: UTF8.self)
            return Double(slice).map { CGFloat($0) }
        }

        func addArc(from p0: CGPoint, rx rawRx: CGFloat, ry rawRy: CGFloat, rotationDeg: CGFloat,
                    largeArc: Bool, sweep: Bool, to p1: CGPoint) {
            if p0 == p1 { return }
            var rx = abs(rawRx), ry = abs(rawRy)
            if rx == 0 || ry == 0 {
                path.addLine(to: p1)
                return
            }
            let phi = rotationDeg * .pi / 180
            let cosPhi = cos(phi), sinPhi = sin(phi)
            let dx2 = (p0.x - p1.x) / 2
            let dy2 = (p0.y - p1.y) / 2
            let x1p = cosPhi * dx2 + sinPhi * dy2
            let y1p = -sinPhi * dx2 + cosPhi * dy2
            var rxSq = rx * rx, rySq = ry * ry
            let x1pSq = x1p * x1p, y1pSq = y1p * y1p
            let lambda = x1pSq / rxSq + y1pSq / rySq
            if lambda > 1 {
                let scale = sqrt(lambda)
                rx *= scale
                ry *= scale
                rxSq = rx * rx
                rySq = ry * ry
            }
            let num = max(0, rxSq * rySq - rxSq * y1pSq - rySq * x1pSq)
            let den = rxSq * y1pSq + rySq * x1pSq
            let coef = (largeArc == sweep ? -1.0 : 1.0) * sqrt(den > 0 ? num / den : 0)
            let cxp = coef * (rx * y1p / ry)
            let cyp = coef * -(ry * x1p / rx)
            let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
            let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2

            func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
                let dot = ux * vx + uy * vy
                let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
                let ratio = max(-1, min(1, len > 0 ? dot / len : 1))
                let sign: CGFloat = (ux * vy - uy * vx) < 0 ? -1 : 1
                return sign * acos(ratio)
            }
            let vx = (x1p - cxp) / rx, vy = (y1p - cyp) / ry
            let theta1 = angle(1, 0, vx, vy)
            var dTheta = angle(vx, vy, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
            if !sweep && dTheta > 0 { dTheta -= 2 * .pi }
            if sweep && dTheta < 0 { dTheta += 2 * .pi }

            let segments = max(1, Int(ceil(abs(dTheta) / (.pi / 2))))
            let delta = dTheta / CGFloat(segments)
            let alpha = (4.0 / 3.0) * tan(delta / 4.0)
            var t = theta1
            for _ in 0..<segments {
                let t2 = t + delta
                let cosT1 = cos(t), sinT1 = sin(t)
                let cosT2 = cos(t2), sinT2 = sin(t2)
                let ep1x = cosT1 - alpha * sinT1, ep1y = sinT1 + alpha * cosT1
                let ep2x = cosT2 + alpha * sinT2, ep2y = sinT2 - alpha * cosT2
                func mapPoint(_ ux: CGFloat, _ uy: CGFloat) -> CGPoint {
                    CGPoint(
                        x: cx + cosPhi * rx * ux - sinPhi * ry * uy,
                        y: cy + sinPhi * rx * ux + cosPhi * ry * uy
                    )
                }
                path.addCurve(to: mapPoint(cosT2, sinT2), control1: mapPoint(ep1x, ep1y), control2: mapPoint(ep2x, ep2y))
                t = t2
            }
        }

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastControl: CGPoint?
        var command: UInt8 = 0

        while i < count {
            skipSeparators()
            guard i < count else { break }
            if isLetter(chars[i]) {
                command = chars[i]
                i += 1
            } else if command == 0 {
                break
            }

            switch command {
            case 77, 109: // M, m
                guard let x = readNumber(), let y = readNumber() else { return }
                let next = command == 109 ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: next)
                current = next
                subpathStart = next
                lastControl = nil
                command = command == 109 ? 108 : 76 // subsequent pairs are l or L
            case 76, 108: // L, l
                guard let x = readNumber(), let y = readNumber() else { return }
                let next = command == 108 ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: next)
                current = next
                lastControl = nil
            case 72, 104: // H, h
                guard let x = readNumber() else { return }
                let next = CGPoint(x: command == 104 ? current.x + x : x, y: current.y)
                path.addLine(to: next)
                current = next
                lastControl = nil
            case 86, 118: // V, v
                guard let y = readNumber() else { return }
                let next = CGPoint(x: current.x, y: command == 118 ? current.y + y : y)
                path.addLine(to: next)
                current = next
                lastControl = nil
            case 67, 99: // C, c
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { return }
                let rel = command == 99
                let c1 = rel ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let c2 = rel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case 83, 115: // S, s
                guard let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { return }
                let rel = command == 115
                let c1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let c2 = rel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case 65, 97: // A, a
                guard let rx = readNumber(), let ry = readNumber(),
                      let rot = readNumber(),
                      let largeArc = readFlag(), let sweep = readFlag(),
                      let x = readNumber(), let y = readNumber() else { return }
                let rel = command == 97
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                addArc(from: current, rx: rx, ry: ry, rotationDeg: rot, largeArc: largeArc, sweep: sweep, to: end)
                current = end
                lastControl = nil
            case 90, 122: // Z, z
                path.closeSubpath()
                current = subpathStart
                lastControl = nil
                command = 0
            default:
                return
            }
        }
    }
}

/// Draws the exact official vector logo for each AI provider inside `rect`.
@MainActor
private func drawProviderIcon(_ kind: ProviderKind, in rect: NSRect, color: NSColor) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    let side = min(rect.width, rect.height)
    let ox = rect.midX - side / 2
    let oy = rect.midY - side / 2
    let s = side / 24.0
    if let cgPath = OfficialProviderSVG.cgPath(for: kind) {
        // Flip Y from SVG's top-left origin into AppKit's bottom-left origin.
        ctx.translateBy(x: ox, y: oy + side)
        ctx.scaleBy(x: s, y: -s)
        color.setFill()
        ctx.addPath(cgPath)
        ctx.fillPath(using: .evenOdd)
    } else {
        ctx.translateBy(x: ox, y: oy)
        ctx.scaleBy(x: s, y: s)
        color.setFill()
        color.setStroke()
        let diamond = NSBezierPath()
        diamond.move(to: NSPoint(x: 12, y: 20.5))
        diamond.line(to: NSPoint(x: 20.5, y: 12))
        diamond.line(to: NSPoint(x: 12, y: 3.5))
        diamond.line(to: NSPoint(x: 3.5, y: 12))
        diamond.close()
        diamond.lineWidth = 2.2
        diamond.lineJoinStyle = .round
        diamond.stroke()
        NSBezierPath(ovalIn: NSRect(x: 9.6, y: 9.6, width: 4.8, height: 4.8)).fill()
    }
    ctx.restoreGState()
}

private final class ProviderIconView: NSView {
    private let kind: ProviderKind
    private let tint: NSColor

    init(kind: ProviderKind, size: CGFloat = 18) {
        self.kind = kind
        self.tint = providerTint(kind)
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = kind.displayName
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawProviderIcon(kind, in: bounds.insetBy(dx: 1, dy: 1), color: tint)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class PlanPillView: NSView {
    init(text: String, tint: NSColor) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.backgroundColor = tint.withAlphaComponent(0.16).resolvedCG

        let label = makeLabel(text, size: 10, weight: .semibold, color: tint)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 15),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private struct StatusBarAccountCell {
    let accountId: String
    let value: Double?
    let windows: [Double?]
    let label: String?
    let bottleneckLabel: String?
}

private struct StatusBarProviderGroup {
    let provider: ProviderKind?
    let cells: [StatusBarAccountCell]
}

/// Layout constants for the status-bar accounts meter, shared by drawing and right-click hit-testing.
private enum AccountMeterMetrics {
    static let intraGroupGap: CGFloat = 10
    static let dividerGap: CGFloat = 9
    static let dividerWidth: CGFloat = 1
    static let iconSize: CGFloat = 13
    static let iconGap: CGFloat = 5
    static let percentGap: CGFloat = 4
    static let overflowWidth: CGFloat = 24
    static let percentFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    static let windowTagFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .semibold)
    static let stackedPercentFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    static let barWidth: CGFloat = 42
    static let barHeight: CGFloat = 6

    static func labelWidth(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: labelFont]).width
    }

    static func percentColumnWidth(value: Double?, bottleneckLabel: String?) -> CGFloat {
        guard let value else { return 0 }
        let percent = formatQuotaPercent(value)
        if let bottleneckLabel {
            let tagW = (bottleneckLabel as NSString).size(withAttributes: [.font: windowTagFont]).width
            let pctW = (percent as NSString).size(withAttributes: [.font: stackedPercentFont]).width
            return max(tagW, pctW).rounded(.up)
        }
        return (percent as NSString).size(withAttributes: [.font: percentFont]).width.rounded(.up)
    }

    static func cellWidth(for cell: StatusBarAccountCell) -> CGFloat {
        let pctW = percentColumnWidth(value: cell.value, bottleneckLabel: cell.bottleneckLabel)
        let extra = pctW > 0 ? (percentGap + pctW) : 0
        return (barWidth + extra).rounded(.up)
    }

    static func groupedLayout(
        groups: [StatusBarProviderGroup],
        overflow: Int
    ) -> (width: CGFloat, hitRanges: [(range: ClosedRange<CGFloat>, accountId: String)]) {
        var cursor: CGFloat = 0
        var ranges: [(ClosedRange<CGFloat>, String)] = []
        for (groupIndex, group) in groups.enumerated() {
            if groupIndex > 0 {
                cursor += dividerGap + dividerWidth + dividerGap
            }
            if group.provider != nil {
                cursor += iconSize + iconGap
            }
            for (cellIndex, cell) in group.cells.enumerated() {
                if cellIndex > 0 {
                    cursor += intraGroupGap
                }
                let width = cellWidth(for: cell)
                if !cell.accountId.isEmpty {
                    ranges.append((cursor...(cursor + width), cell.accountId))
                }
                cursor += width
            }
        }
        if overflow > 0 {
            cursor += overflowWidth
        }
        return (max(cursor, barWidth), ranges)
    }
}

private func menuBarInk() -> NSColor {
    NSColor.labelColor.withAlphaComponent(1)
}

private func sectionHeader(_ title: String, meta: String?, accessory: NSView? = nil) -> NSStackView {
    let titleLabel = makeLabel(title, size: 13, weight: .semibold, color: VisualStyle.textPrimary)
    var views: [NSView] = [titleLabel]
    if let accessory {
        views.append(accessory)
    }
    views.append(NSView.spacer())
    if let meta {
        let metaLabel = makeLabel(meta, size: 11, color: VisualStyle.textMuted)
        metaLabel.alignment = .right
        views.append(metaLabel)
    }
    let header = NSStackView(views: views)
    header.orientation = .horizontal
    header.alignment = .centerY
    header.spacing = 6
    header.translatesAutoresizingMaskIntoConstraints = false
    return header
}

private final class UsageChartView: NSView {
    private let values: [Double]
    private let style: UsageChartStyle

    init(values: [Double], style: UsageChartStyle) {
        self.values = values
        self.style = style
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty else {
            return
        }
        switch style {
        case .bars:
            drawBars()
        case .line, .area:
            drawLine(filled: style == .area)
        }
    }

    private func drawBars() {
        let peak = max(values.max() ?? 0, 1)
        // Pitch comes from the width so a fine-grained series (hourly points for a week) still ends
        // inside the chart: a fixed bar+gap used to draw the newest bars past the right edge.
        let pitch = bounds.width / CGFloat(values.count)
        let gap = min(pitch * 0.3, values.count > 40 ? 1.5 : 3)
        let barWidth = max(0.75, pitch - gap)
        let radius = min(2, barWidth / 2)
        for (index, value) in values.enumerated() {
            let x = CGFloat(index) * pitch
            if value <= 0 {
                VisualStyle.trackDim.setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: barWidth, height: 2), xRadius: 1, yRadius: 1).fill()
                continue
            }
            let height = max(3, bounds.height * CGFloat(value / peak))
            // Latest interval is emphasized; everything else stays neutral.
            (index == values.count - 1 ? VisualStyle.blue : VisualStyle.chart).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: barWidth, height: height), xRadius: radius, yRadius: radius).fill()
        }
    }

    /// Smoothed line (monotone-ish midpoint curves) with an optional soft fill and a dot on the latest point.
    private func drawLine(filled: Bool) {
        let peak = max(values.max() ?? 0, 1)
        let top = bounds.height - 3
        let step = values.count > 1 ? (bounds.width - 4) / CGFloat(values.count - 1) : 0
        let points = values.enumerated().map { index, value in
            NSPoint(x: 2 + CGFloat(index) * step, y: 1 + top * CGFloat(max(value, 0) / peak))
        }
        let line = NSBezierPath()
        line.move(to: points[0])
        for index in 1..<max(points.count, 1) where points.count > 1 {
            let previous = points[index - 1], current = points[index]
            let midX = (previous.x + current.x) / 2
            line.curve(to: current, controlPoint1: NSPoint(x: midX, y: previous.y), controlPoint2: NSPoint(x: midX, y: current.y))
        }

        VisualStyle.trackDim.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        if filled, let area = line.copy() as? NSBezierPath, let last = points.last {
            area.line(to: NSPoint(x: last.x, y: 0))
            area.line(to: NSPoint(x: points[0].x, y: 0))
            area.close()
            NSGradient(starting: VisualStyle.blue.withAlphaComponent(0.28), ending: VisualStyle.blue.withAlphaComponent(0.02))?
                .draw(in: area, angle: -90)
        }
        line.lineWidth = 1.5
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        (filled ? VisualStyle.blue : VisualStyle.chart.withAlphaComponent(0.9)).setStroke()
        line.stroke()
        if let last = points.last {
            VisualStyle.blue.setFill()
            NSBezierPath(ovalIn: NSRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)).fill()
        }
    }
}


private final class StackedPanelView: NSView {
    init(panels: [NSView]) {
        let height = panels.reduce(0) { $0 + $1.frame.height }
        super.init(frame: NSRect(x: 0, y: 0, width: VisualStyle.menuWidth, height: height))
        var top = height
        for panel in panels {
            top -= panel.frame.height
            panel.frame.origin = NSPoint(x: 0, y: top)
            panel.autoresizingMask = [.width]
            addSubview(panel)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class VersionFooterView: NSView {
    init(text: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: VisualStyle.menuWidth, height: 16))
        let label = makeLabel(text, size: 10, color: VisualStyle.textMuted)
        label.alignment = .right
        addSubview(label)
        NSLayoutConstraint.activate([
            // Aligns with native menu item titles.
            // Right edge lines up with the menu's key-equivalent column (⌘Q).
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 0),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class StatusMessageView: RoundedPanelView {
    init(title: String, message: String, detail: String? = nil) {
        super.init(width: VisualStyle.menuWidth, height: detail == nil ? 96 : 118)
        let titleLabel = makeLabel(title, size: 15, weight: .bold, color: VisualStyle.textPrimary)
        let messageLabel = makeLabel(message, size: 12, color: VisualStyle.textSecondary)
        messageLabel.maximumNumberOfLines = 2
        var views: [NSView] = [titleLabel, messageLabel]
        if let detail {
            let detailLabel = makeLabel(detail, size: 11, color: VisualStyle.textMuted)
            detailLabel.maximumNumberOfLines = 2
            views.append(detailLabel)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}

private final class MenuContentContainerView: NSView {
    init(content: NSView) {
        super.init(frame: content.frame)
        replaceContent(with: content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func replaceContent(with content: NSView) {
        subviews.forEach { $0.removeFromSuperview() }
        frame.size = content.frame.size
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }
}

/// Scroll document that pins content to the top.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private extension NSView {
    static func spacer() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }
}

private func makeLabel(
    _ text: String,
    size: CGFloat,
    weight: NSFont.Weight = .regular,
    color: NSColor = VisualStyle.textPrimary
) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.translatesAutoresizingMaskIntoConstraints = false
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1
    label.backgroundColor = .clear
    return label
}

// Matches codex-lb-statusbar's quota thresholds: >=70% green, 30..<70% amber, <30% red.
private func quotaColor(_ percent: Double) -> NSColor {
    if percent >= 70 { return VisualStyle.green }
    if percent >= 30 { return VisualStyle.amber }
    return VisualStyle.red
}

private final class QuotaTrack: NSView {
    private let percent: Double?
    private let expected: Double?

    init(percent: Double?, expected: Double?) {
        self.percent = percent
        self.expected = expected
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        VisualStyle.track.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
        if let percent {
            quotaColor(percent).setFill()
            let fill = NSRect(x: 0, y: 0, width: bounds.width * percent / 100, height: bounds.height)
            NSBezierPath(roundedRect: fill, xRadius: 3, yRadius: 3).fill()
        }
        if let expected {
            VisualStyle.textPrimary.withAlphaComponent(0.6).setFill()
            NSRect(x: min(bounds.width - 1, bounds.width * expected / 100), y: 0, width: 1, height: bounds.height).fill()
        }
    }
}

/// Reset-credit action button matching codex-lb-statusbar: reads as a clean link at rest and becomes a tinted pill on hover.
private final class ResetCreditButton: NSButton {
    let accountId: String
    let resetOption: QuotaResetOption
    private var hoverTrackingArea: NSTrackingArea?

    init(
        option: QuotaResetOption,
        accountId: String,
        target: AnyObject?,
        action: Selector?,
        enabled: Bool,
        busy: Bool
    ) {
        self.accountId = accountId
        self.resetOption = option
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isBordered = false
        setButtonType(.momentaryChange)
        self.target = target
        self.action = action
        isEnabled = enabled
        alphaValue = busy ? 0.55 : 1
        wantsLayer = true
        layer?.cornerRadius = 9
        let color = enabled ? VisualStyle.blue : VisualStyle.textMuted
        let symbol = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil)
        image = symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold))
        imagePosition = .imageLeading
        imageHugsTitle = true
        contentTintColor = color
        let titleText = busy ? "Resetting..." : option.buttonTitle
        attributedTitle = NSAttributedString(string: titleText, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: color,
        ])
        setAccessibilityLabel(titleText)
        heightAnchor.constraint(equalToConstant: 18).isActive = true
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 12, height: 18)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverTrackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        layer?.backgroundColor = VisualStyle.blue.withAlphaComponent(0.16).resolvedCG
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class ProxyCredentialCardView: NSView {
    static let height: CGFloat = VisualStyle.accountCardHeight
    static let extraRowHeight: CGFloat = 38
    static let resetRowHeight: CGFloat = 26
    let cardHeight: CGFloat
    private let accountId: String
    private let contextMenuProvider: (String) -> Void

    override func rightMouseDown(with event: NSEvent) {
        openContextMenu()
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            openContextMenu()
        } else {
            super.mouseDown(with: event)
        }
    }

    func openContextMenu() {
        contextMenuProvider(accountId)
    }

    init(
        credential: CredentialSummary,
        accountUsage: AccountUsage?,
        accountQuota: AccountQuota?,
        quotaStale: Bool,
        usagePeriod: UsagePeriod,
        preferences: ProxyPreferences,
        offline: Bool,
        isRefreshing: Bool,
        mutation: AccountMutationKind?,
        actionTarget: AnyObject,
        priorityAction: Selector,
        statusAction: Selector,
        resetAction: Selector? = nil,
        contextMenuProvider: @escaping (String) -> Void
    ) {
        let filteredWindows = (accountQuota?.windows ?? []).filter { window in
            (window.label != "5h" || preferences.showFiveHours) && (window.label != "Weekly" || preferences.showWeekly)
        }
        let thirdWindow = filteredWindows.count > 2 ? filteredWindows[2] : nil
        let resetOptions = credential.disabled ? [] : (accountQuota?.resetOptions ?? [])
        self.cardHeight = Self.height
            + (thirdWindow == nil ? 0 : Self.extraRowHeight)
            + (resetOptions.isEmpty ? 0 : Self.resetRowHeight)
        self.accountId = credential.id
        self.contextMenuProvider = contextMenuProvider
        super.init(frame: NSRect(x: 0, y: 0, width: VisualStyle.contentWidth, height: cardHeight))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = VisualStyle.cardBackground.resolvedCG
        layer?.borderColor = VisualStyle.border.resolvedCG
        layer?.borderWidth = 1
        layer?.cornerRadius = VisualStyle.cardRadius

        let controlsBusy = mutation != nil
        let priorityBusy = mutation == .priority
        let statusBusy = mutation == .status || mutation == .cooldown || mutation == .refresh
        let reauthBusy = mutation == .reauth
        let resetBusy = mutation == .resetCredit

        let providerIcon = ProviderIconView(kind: credential.providerKind, size: 18)
        let title = makeLabel(credential.displayName, size: 13, weight: .semibold)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let planName = resolvedPlan(credential: credential, quota: accountQuota)
        let subtitleDetail = credential.note ?? credential.name
        let subtitle = makeLabel(subtitleDetail, size: 11, color: VisualStyle.textMuted)
        subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let subtitleRow: NSView
        if let planName {
            let planPill = PlanPillView(text: planName, tint: providerTint(credential.providerKind))
            let row = NSStackView(views: [planPill, subtitle])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            subtitleRow = row
        } else {
            subtitleRow = subtitle
        }
        let identity = NSStackView(views: [title, subtitleRow])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = 2
        identity.translatesAutoresizingMaskIntoConstraints = false

        let priorityPresentation = routingPriorityPresentation(credential.priority)
        let priorityTone: BadgeView.Tone = switch priorityPresentation.tone {
        case .neutral: .neutral
        case .burnFirst: .burnFirst
        case .preserve: .preserve
        }
        let nextPriority = nextRoutingPriority(after: credential.priority)
        let priority = BadgeView(
            text: priorityBusy ? "Updating..." : priorityPresentation.label,
            tone: priorityTone,
            symbolName: priorityBusy ? "arrow.triangle.2.circlepath" : priorityPresentation.symbolName,
            accountId: credential.id,
            currentValue: String(credential.priority ?? 0),
            target: actionTarget,
            action: priorityAction,
            enabled: !offline && !controlsBusy && !credential.requiresLogin,
            busy: priorityBusy
        )
        if !offline && !credential.requiresLogin {
            priority.toolTip = "Routing priority \(credential.priority ?? 0) · Click to change to \(routingPriorityPresentation(nextPriority).label)"
        }

        let statusText: String
        let statusTone: BadgeView.Tone
        var statusDot = false
        var statusSymbol: String? = nil
        var statusActionKind: String? = nil
        var statusToolTip: String? = nil
        if statusBusy {
            statusText = "Updating..."
            statusTone = .neutral
            statusSymbol = "arrow.triangle.2.circlepath"
        } else if reauthBusy {
            statusText = "Signing in..."
            statusTone = .warning
            statusSymbol = "arrow.triangle.2.circlepath"
        } else if credential.disabled {
            statusText = "Paused"
            statusTone = .neutral
            statusActionKind = "resume"
            statusToolTip = "Resume account"
        } else if credential.requiresLogin {
            statusText = "Re-auth"
            statusTone = .danger
            statusSymbol = "person.badge.key"
            statusActionKind = "reauth"
            statusToolTip = "Sign in again"
        } else if credential.inCooldown {
            statusText = "Cooling"
            statusTone = .warning
            statusSymbol = "clock.arrow.circlepath"
            if credential.authIndex != nil {
                statusActionKind = "cooldown"
                statusToolTip = "Clear cooldown"
            }
        } else if credential.state == .available {
            statusText = "Active"
            statusTone = .active
            statusDot = true
            statusActionKind = "pause"
            statusToolTip = "Pause account"
        } else if credential.state == .unavailable {
            statusText = "Unavailable"
            statusTone = .danger
        } else {
            statusText = "Unknown"
            statusTone = .warning
        }

        let status = BadgeView(
            text: statusText,
            tone: statusTone,
            dot: statusDot,
            symbolName: statusSymbol,
            accountId: credential.id,
            currentValue: statusActionKind,
            target: statusActionKind != nil ? actionTarget : nil,
            action: statusActionKind != nil ? statusAction : nil,
            enabled: !offline && !controlsBusy && statusActionKind != nil,
            busy: statusBusy || reauthBusy
        )
        status.toolTip = !offline ? statusToolTip : nil

        let topRow = NSStackView(views: [providerIcon, identity, priority, status])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.setCustomSpacing(6, after: identity)
        topRow.setCustomSpacing(6, after: priority)
        topRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topRow)

        func column(_ name: String, value text: String, percent: Double?, reset: Date?, pace: (expected: Double, text: String)?, note: String? = nil) -> NSView {
            let value = makeLabel(text, size: 12, weight: .semibold, color: percent.map(quotaColor) ?? VisualStyle.textPrimary)
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            let header = NSStackView(views: [
                makeLabel(name, size: 12, weight: .medium, color: VisualStyle.textSecondary), NSView.spacer(), value,
            ])
            header.orientation = .horizontal
            header.translatesAutoresizingMaskIntoConstraints = false
            let track = QuotaTrack(percent: percent, expected: pace?.expected)
            let resetLabel = reset.map { $0 > Date() ? "Resets in \(shortDuration($0.timeIntervalSinceNow))" : "Reset due" }
            let detail = makeLabel(resetLabel ?? note ?? "", size: 10, color: VisualStyle.textMuted)
            let paceLabel = makeLabel(pace?.text ?? "", size: 10, color: VisualStyle.textMuted)
            let column = NSStackView(views: [header, track, detail, paceLabel])
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 2
            column.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                header.widthAnchor.constraint(equalTo: column.widthAnchor),
                track.widthAnchor.constraint(equalTo: column.widthAnchor),
                track.heightAnchor.constraint(equalToConstant: 6),
            ])
            return column
        }
        let windows = filteredWindows
        var columns = windows.prefix(2).map { window in
            column(window.label, value: window.remaining.map { "\(Int($0.rounded()))%" } ?? "—",
                   percent: window.remaining, reset: window.reset, pace: window.pace())
        }
        if columns.count < 2 {
            let count = accountUsage?.requests ?? credential.runtimeRequests
            columns.append(column("Requests", value: count.map(compactNumber) ?? "—", percent: nil,
                                  reset: nil, pace: nil, note: accountUsage == nil ? "Runtime total" : usagePeriod.rawValue))
        }
        if columns.count < 2 {
            columns.append(column("Quota", value: "—", percent: nil, reset: nil, pace: nil,
                                  note: credential.disabled ? "Paused" : "Unavailable"))
        }
        let quota = NSStackView(views: columns)
        quota.orientation = .horizontal
        quota.alignment = .top
        quota.distribution = .fillEqually
        quota.spacing = 16
        quota.translatesAutoresizingMaskIntoConstraints = false
        addSubview(quota)

        var thirdRowView: NSView? = nil
        if let thirdWindow {
            let pctText = thirdWindow.remaining.map { "\(Int($0.rounded()))%" } ?? "—"
            let valueLabel = makeLabel(pctText, size: 11.5, weight: .semibold,
                                       color: thirdWindow.remaining.map(quotaColor) ?? VisualStyle.textPrimary)
            valueLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            let resetText = thirdWindow.reset.map { $0 > Date() ? "Resets in \(shortDuration($0.timeIntervalSinceNow))" : "Reset due" } ?? ""
            let metaLabel = makeLabel(resetText, size: 10, color: VisualStyle.textMuted)
            let header = NSStackView(views: [
                makeLabel(thirdWindow.label, size: 11.5, weight: .medium, color: VisualStyle.textSecondary),
                metaLabel,
                NSView.spacer(),
                valueLabel,
            ])
            header.orientation = .horizontal
            header.alignment = .centerY
            header.spacing = 6
            header.translatesAutoresizingMaskIntoConstraints = false
            let track = QuotaTrack(percent: thirdWindow.remaining, expected: thirdWindow.pace()?.expected)
            let stack = NSStackView(views: [header, track])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 4
            stack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                header.widthAnchor.constraint(equalTo: stack.widthAnchor),
                track.widthAnchor.constraint(equalTo: stack.widthAnchor),
                track.heightAnchor.constraint(equalToConstant: 6),
            ])
            addSubview(stack)
            thirdRowView = stack
        }

        var resetRowView: NSView? = nil
        if !resetOptions.isEmpty {
            let canReset = !offline && !controlsBusy && !isRefreshing && resetAction != nil
            var rowViews: [NSView] = resetOptions.map { option in
                let button = ResetCreditButton(
                    option: option,
                    accountId: credential.id,
                    target: canReset ? actionTarget : nil,
                    action: canReset ? resetAction : nil,
                    enabled: canReset,
                    busy: resetBusy
                )
                var tipParts = [option.detailText]
                if case .claudeGrant(_, _, _, let rawLabel) = option.kind, !rawLabel.isEmpty {
                    tipParts.append(rawLabel)
                }
                if let exp = option.expiresAt {
                    let df = DateFormatter()
                    df.dateFormat = "MMM d"
                    tipParts.append("Expires \(df.string(from: exp))")
                }
                button.toolTip = tipParts.joined(separator: " · ")
                return button
            }
            rowViews.append(NSView.spacer())
            if let earliest = resetOptions.compactMap(\.expiresAt).min() {
                let df = DateFormatter()
                df.dateFormat = "MMM d"
                let expLabel = makeLabel("Exp \(df.string(from: earliest))", size: 10, color: VisualStyle.textMuted)
                rowViews.append(expLabel)
            }
            let row = NSStackView(views: rowViews)
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            addSubview(row)
            resetRowView = row
        }

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = VisualStyle.border.resolvedCG
        addSubview(divider)
        let requestInfo = accountUsage.map { "\(compactNumber($0.requests)) req · \(compactNumber($0.tokens)) tokens" }
        let extraWindows = windows.count > 3 ? "+\(windows.count - 3) limits" : nil
        let credit = resetOptions.isEmpty ? accountQuota?.resetCredits.flatMap { $0 > 0 ? "\($0) reset credits" : nil } : nil
        let footerText = [requestInfo, accountQuota?.balance ?? credit, extraWindows].compactMap { $0 }.joined(separator: " · ")
        let providerLabel: String = {
            let base = credential.providerKind.displayName
            if let plan = planName, !plan.isEmpty, plan.lowercased() != base.lowercased() {
                return "\(base) · \(plan)"
            }
            return base
        }()
        let footer = NSStackView(views: [
            makeLabel(footerText.isEmpty ? "Auth file" : footerText, size: 11, color: VisualStyle.textMuted),
            NSView.spacer(),
            makeLabel(quotaStale ? "Stale quota" : providerLabel, size: 11, color: VisualStyle.textMuted),
        ])
        footer.orientation = .horizontal
        footer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(footer)
        let pad = VisualStyle.cardPadding
        var cardConstraints: [NSLayoutConstraint] = [
            widthAnchor.constraint(equalToConstant: VisualStyle.contentWidth),
            heightAnchor.constraint(equalToConstant: cardHeight),
            topRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
            topRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
            topRow.topAnchor.constraint(equalTo: topAnchor, constant: pad),
            quota.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
            quota.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
            quota.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 14),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
            divider.heightAnchor.constraint(equalToConstant: 1),
            divider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -8),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            footer.heightAnchor.constraint(equalToConstant: 16),
        ]
        if let thirdRowView {
            cardConstraints.append(contentsOf: [
                thirdRowView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
                thirdRowView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
                thirdRowView.topAnchor.constraint(equalTo: quota.bottomAnchor, constant: 8),
            ])
        }
        if let resetRowView {
            cardConstraints.append(contentsOf: [
                resetRowView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad - 4),
                resetRowView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
                resetRowView.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -6),
                resetRowView.heightAnchor.constraint(equalToConstant: 20),
            ])
        }
        NSLayoutConstraint.activate(cardConstraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class ProxyAccountsPanelView: RoundedPanelView {
    init(
        cards: [ProxyCredentialCardView],
        active: Int,
        total: Int,
        fetchedAt: Date,
        offline: Bool,
        isRefreshing: Bool,
        sort: AccountSort,
        attentionOnly: Bool,
        providerFilterTitle: String? = nil,
        providerFilterActive: Bool = false,
        target: AnyObject,
        refresh: Selector,
        sortAction: Selector,
        filterAction: Selector,
        providerFilterAction: Selector? = nil
    ) {
        let gap: CGFloat = 8
        let chrome: CGFloat = 40
        let listHeight = cards.isEmpty ? 56 : cards.reduce(CGFloat(0)) { $0 + $1.cardHeight } + CGFloat(max(0, cards.count - 1)) * gap
        let firstFour = cards.prefix(4)
        let fourCardHeight = firstFour.isEmpty ? 56 : firstFour.reduce(CGFloat(0)) { $0 + $1.cardHeight } + CGFloat(max(0, firstFour.count - 1)) * gap
        let visibleHeight = min(listHeight, fourCardHeight)
        super.init(width: VisualStyle.menuWidth, height: chrome + visibleHeight)

        let refreshControl: NSView
        if isRefreshing {
            let indicator = NSProgressIndicator()
            indicator.style = .spinning
            indicator.controlSize = .small
            indicator.translatesAutoresizingMaskIntoConstraints = false
            indicator.startAnimation(nil)
            NSLayoutConstraint.activate([
                indicator.widthAnchor.constraint(equalToConstant: 16),
                indicator.heightAnchor.constraint(equalToConstant: 16),
            ])
            refreshControl = indicator
        } else {
            let refreshButton = NSButton()
            refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
            refreshButton.imagePosition = .imageOnly
            refreshButton.isBordered = false
            refreshButton.setButtonType(.momentaryPushIn)
            refreshButton.target = target
            refreshButton.action = refresh
            refreshButton.translatesAutoresizingMaskIntoConstraints = false
            refreshButton.contentTintColor = VisualStyle.textMuted
            refreshButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            refreshButton.toolTip = "Refresh accounts and quotas"
            refreshButton.widthAnchor.constraint(equalToConstant: 22).isActive = true
            refreshButton.heightAnchor.constraint(equalToConstant: 22).isActive = true
            refreshControl = refreshButton
        }

        let statusText: String
        if isRefreshing {
            statusText = "Refreshing..."
        } else if offline {
            statusText = "Offline · \(shortDuration(Date().timeIntervalSince(fetchedAt))) ago"
        } else {
            statusText = DateFormatter.localizedString(from: fetchedAt, dateStyle: .none, timeStyle: .short)
        }
        let meta = "\(active)/\(total) active · \(statusText)"
        let header = sectionHeader("Accounts", meta: meta, accessory: refreshControl)
        if offline, let metaLabel = header.arrangedSubviews.last as? NSTextField {
            metaLabel.textColor = VisualStyle.amber
        }
        if let providerFilterTitle, let providerFilterAction {
            let providerButton = HeaderChipButton(
                title: providerFilterTitle,
                symbolName: "square.grid.2x2",
                active: providerFilterActive,
                target: target,
                action: providerFilterAction
            )
            providerButton.toolTip = "Filter by provider · click to switch"
            header.addArrangedSubview(providerButton)
        }
        let sortButton = HeaderChipButton(
            title: sort.shortTitle,
            symbolName: "arrow.up.arrow.down",
            active: false,
            target: target,
            action: sortAction
        )
        sortButton.toolTip = "Sort by \(sort.rawValue) · click for \(sort.next.rawValue)"
        let filterButton = HeaderChipButton(
            title: nil,
            symbolName: attentionOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
            active: attentionOnly,
            target: target,
            action: filterAction
        )
        filterButton.toolTip = attentionOnly ? "Showing accounts that need attention · click to show all" : "Show only accounts that need attention"
        header.addArrangedSubview(sortButton)
        header.addArrangedSubview(filterButton)
        addSubview(header)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = gap
        stack.translatesAutoresizingMaskIntoConstraints = false
        if cards.isEmpty {
            let empty = makeLabel(total == 0 ? "No auth files found." : "No accounts need attention.", size: 12, color: VisualStyle.textSecondary)
            let box = NSView()
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(empty)
            NSLayoutConstraint.activate([
                box.widthAnchor.constraint(equalToConstant: VisualStyle.contentWidth),
                box.heightAnchor.constraint(equalToConstant: 56),
                empty.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                empty.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            ])
            stack.addArrangedSubview(box)
        }
        for card in cards { stack.addArrangedSubview(card) }
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = listHeight > visibleHeight
        scroll.autohidesScrollers = true
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: VisualStyle.contentWidth),
        ])
        scroll.documentView = document
        addSubview(scroll)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: VisualStyle.inset + 2),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -VisualStyle.inset - 2),
            header.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            header.heightAnchor.constraint(equalToConstant: 20),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: VisualStyle.inset),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -VisualStyle.inset),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class ProxyUsagePanelView: RoundedPanelView {
    static let height: CGFloat = 150

    init(snapshot: ProxySnapshot, style: UsageChartStyle) {
        super.init(width: VisualStyle.menuWidth, height: Self.height)
        let header = sectionHeader("Usage", meta: snapshot.period.rawValue)
        addSubview(header)
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.layer?.backgroundColor = VisualStyle.cardBackground.resolvedCG
        card.layer?.borderColor = VisualStyle.border.resolvedCG
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = VisualStyle.cardRadius
        addSubview(card)
        func metric(_ name: String, _ value: String) -> NSView {
            let valueLabel = makeLabel(value, size: 14, weight: .semibold)
            valueLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
            let stack = NSStackView(views: [makeLabel(name, size: 11, color: VisualStyle.textMuted), valueLabel])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 1
            return stack
        }
        let usage = snapshot.usage
        let cost = usage.flatMap { overview -> String? in
            guard let value = overview.estimatedCost, let priced = overview.pricedRequests, priced > 0 else { return nil }
            return value.formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
        }
        let row = NSStackView(views: [
            metric("Est. cost", cost ?? "—"),
            metric("Tokens", usage?.totalTokens.map(compactNumber) ?? "—"),
            metric("Requests", usage.map { compactNumber($0.totalRequests) } ?? "—"),
            metric("Error rate", usage?.successRate.map { String(format: "%.1f%%", 100 - $0) } ?? "—"),
        ])
        if let usage, let priced = usage.pricedRequests, priced < usage.totalRequests {
            row.toolTip = "\(priced) of \(usage.totalRequests) requests priced"
        }
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        let chart = UsageChartView(values: usage?.tokenSeries(period: snapshot.period, now: snapshot.fetchedAt) ?? [], style: style)
        chart.toolTip = snapshot.usageError
        card.addSubview(chart)
        let axis = NSStackView(views: [
            makeLabel(snapshot.period.axisLabel, size: 10, color: VisualStyle.textMuted),
            NSView.spacer(),
            makeLabel(usage == nil ? "Usage unavailable" : usage?.totalRequests == 0 ? "No activity" : "Now",
                      size: 10, color: VisualStyle.textMuted),
        ])
        axis.orientation = .horizontal
        axis.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(axis)
        let inset = VisualStyle.inset
        let pad = VisualStyle.cardPadding
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset + 2),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset - 2),
            header.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            header.heightAnchor.constraint(equalToConstant: 20),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: pad),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -pad),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            chart.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            chart.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            chart.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 12),
            chart.heightAnchor.constraint(equalToConstant: 34),
            axis.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            axis.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            axis.topAnchor.constraint(equalTo: chart.bottomAnchor, constant: 4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

@MainActor
private final class ProxyAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let versionFooterIdentifier = NSUserInterfaceItemIdentifier("cliProxyVersionFooter")
    private static let skippedAppVersionKey = "cliProxyStatusbar.skippedAppVersion"
    private let store = ProxyStore()
    private let updater = AppUpdater()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var settingsWindow: NSWindow?
    private var refreshTimer: Timer?
    private var updateCheckTimer: Timer?
    private var availableUpdate: AppUpdater.Update?
    private var isInstallingUpdate = false
    private var observations: Set<AnyCancellable> = []
    private var appearanceObservation: NSKeyValueObservation?
    private var hotKey: GlobalHotKey?
    private var rightClickMonitor: Any?
    private var statusClickMonitor: Any?
    private var statusBarAccountHitRanges: [(range: ClosedRange<CGFloat>, accountId: String)] = []
    private var statusBarMeterWidth: CGFloat = 0
    private var trackingMenu = false
    private var rebuildScheduled = false
    private var selectedProviderFilter: ProviderKind?
    private var promptedForLogin = false
    private var priorAttention: Set<String>?
    private var quotaAlertLevel = 0
    private var quotaAlertInitialized = false
    private var priorExpiry: Set<String>?
    private var priorUpdate: String?
    private var alertServer: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Settings...", action: #selector(openSettings), keyEquivalent: ",").target = self
        mainMenu.addItem(appItem)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        for (label, selector, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] {
            editMenu.addItem(withTitle: label, action: selector, keyEquivalent: key)
        }
        edit.submenu = editMenu
        mainMenu.addItem(edit)
        NSApp.mainMenu = mainMenu

        statusClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let button = self.statusItem.button,
                  let window = event.window, window === button.window else {
                return event
            }
            guard event.type == .rightMouseDown || event.modifierFlags.contains(.control) else {
                return event
            }
            let point = button.convert(event.locationInWindow, from: nil)
            if let accountId = self.statusBarAccountId(at: point, in: button) {
                self.showAccountMenu(accountId)
                return nil
            }
            return event
        }

        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in
                self?.rebuild(updateVisiblePanel: self?.trackingMenu ?? false)
            }
        }

        store.objectWillChange.sink { [weak self] in
            self?.scheduleRebuild()
        }.store(in: &observations)
        var previous = store.preferences
        store.$preferences.dropFirst().sink { [weak self] preferences in
            let periodChanged = previous.period != preferences.period
            let shortcutChanged = previous.shortcut != preferences.shortcut
            let alertsEnabled = !previous.alerts && preferences.alerts
            previous = preferences
            DispatchQueue.main.async {
                guard let self else { return }
                if periodChanged { self.store.reloadPeriod() }
                if shortcutChanged { self.updateHotKey() }
                if alertsEnabled { self.requestNotifications() }
            }
        }.store(in: &observations)
        store.$showingSettings.dropFirst().sink { [weak self] showing in
            if !showing { DispatchQueue.main.async { self?.settingsWindow?.orderOut(nil) } }
        }.store(in: &observations)
        updateHotKey()
        rebuild()
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3_600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkAppUpdates(userInitiated: false) }
        }
        Task {
            try? await Task.sleep(for: .seconds(15))
            await checkAppUpdates(userInitiated: false)
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        Task { await refresh() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        updateCheckTimer?.invalidate()
        if let statusClickMonitor {
            NSEvent.removeMonitor(statusClickMonitor)
            self.statusClickMonitor = nil
        }
        if let rightClickMonitor {
            NSEvent.removeMonitor(rightClickMonitor)
            self.rightClickMonitor = nil
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem.button?.performClick(nil)
        return true
    }

    func menuWillOpen(_ menu: NSMenu) {
        trackingMenu = true
        // Menu tracking swallows rightMouseDown before views see it; intercept locally so
        // right-clicking or Control-clicking any account card opens its action menu.
        guard rightClickMonitor == nil else { return }
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                  let content = event.window?.contentView,
                  var view = content.hitTest(content.convert(event.locationInWindow, from: nil)) else {
                return event
            }
            while !(view is ProxyCredentialCardView) {
                guard let parent = view.superview else { return event }
                view = parent
            }
            (view as? ProxyCredentialCardView)?.openContextMenu()
            return nil
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        trackingMenu = false
        if let rightClickMonitor {
            NSEvent.removeMonitor(rightClickMonitor)
            self.rightClickMonitor = nil
        }
        DispatchQueue.main.async { [weak self] in self?.rebuild() }
    }

    private func afterMenuCloses(_ work: @escaping () -> Void) {
        if trackingMenu {
            statusItem.menu?.cancelTracking()
        }
        DispatchQueue.main.async {
            work()
        }
    }

    private func credential(withId id: String) -> CredentialSummary? {
        store.snapshot?.credentials.first { $0.id == id }
    }

    private func updateHotKey() {
        hotKey = nil
        if store.preferences.shortcut {
            hotKey = GlobalHotKey { [weak self] in self?.statusItem.button?.performClick(nil) }
        }
    }

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ title: String, _ body: String) {
        guard store.preferences.alerts else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private func evaluateAlerts(_ snapshot: ProxySnapshot, accounts: [CredentialSummary]) {
        if alertServer != store.activeURL {
            alertServer = store.activeURL
            priorAttention = nil
            priorExpiry = nil
            quotaAlertInitialized = false
            priorUpdate = nil
        }
        let attention = Set(accounts.filter { !$0.disabled && ($0.requiresLogin || $0.state == .unavailable) }.map(\.id))
        if let priorAttention, !attention.subtracting(priorAttention).isEmpty {
            notify("CLI Proxy API", "An account needs attention.")
        }
        priorAttention = attention
        let expiry = Set(accounts.compactMap { account -> String? in
            guard !account.disabled, let date = store.quotas[account.id]?.creditExpiry,
                  (0..<86_400).contains(date.timeIntervalSinceNow) else { return nil }
            return "\(account.id):\(date.timeIntervalSince1970)"
        })
        if let priorExpiry, !expiry.subtracting(priorExpiry).isEmpty {
            notify("CLI Proxy API", "An unused reset credit expires within 24 hours.")
        }
        if !store.quotas.isEmpty { priorExpiry = expiry }
        let values = aggregateQuota(accounts).compactMap { $0 }
        if let remaining = values.min() {
            let previous = quotaAlertLevel
            if remaining < 10 { quotaAlertLevel = 2 }
            else if remaining < 30 && (previous != 2 || remaining >= 15) { quotaAlertLevel = 1 }
            else if remaining >= 35 { quotaAlertLevel = 0 }
            if quotaAlertInitialized && quotaAlertLevel > previous {
                notify("CLI Proxy API", "Average quota below \(quotaAlertLevel == 2 ? 10 : 30)%.")
            }
            quotaAlertInitialized = true
        }
        if let status = store.updateStatus, status.contains(" → "), priorUpdate != status {
            priorUpdate = status
            notify("EasyCLIProxyAPI update available", status)
        }
    }

    private func remaining(_ credential: CredentialSummary) -> Double? {
        store.quotas[credential.id]?.windows.compactMap(\.remaining).min()
    }

    private func sorted(_ accounts: [CredentialSummary]) -> [CredentialSummary] {
        let preferences = store.preferences
        if preferences.sort == .server { return accounts }
        return accounts.sorted { left, right in
            switch preferences.sort {
            case .lowest, .highest:
                if remaining(left) != remaining(right) {
                    guard let a = remaining(left) else { return false }
                    guard let b = remaining(right) else { return true }
                    return preferences.sort == .lowest ? a < b : a > b
                }
            case .reset:
                let a = store.quotas[left.id]?.windows.compactMap(\.reset).min() ?? .distantFuture
                let b = store.quotas[right.id]?.windows.compactMap(\.reset).min() ?? .distantFuture
                if a != b { return a < b }
            case .name, .server: break
            }
            return left.displayName.localizedStandardCompare(right.displayName) == .orderedAscending
        }
    }

    private func aggregateQuota(_ accounts: [CredentialSummary]) -> [Double?] {
        let labels = [(store.preferences.showFiveHours, "5h"), (store.preferences.showWeekly, "Weekly")].filter(\.0).map(\.1)
        return labels.map { label in
            let values = accounts.filter(isCountedForQuota).compactMap { account in
                store.quotas[account.id]?.windows.first { $0.label == label }?.remaining
            }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
    }

    private func content() -> NSView {
        guard let snapshot = store.snapshot else {
            let title = store.error == nil ? "CLI Proxy API Status"
                : store.error?.contains("비밀번호") == true ? "Login required" : "Connection issue"
            return StatusMessageView(title: title, message: store.error ?? "Refreshing usage data...",
                                     detail: "Server: \(store.activeURL)")
        }
        let preferences = store.preferences
        let offline = store.error != nil
        let all = snapshot.credentials
        let distinctProviders = availableProviders(in: all)
        if let activeFilter = selectedProviderFilter, !distinctProviders.contains(activeFilter) {
            selectedProviderFilter = nil
        }
        var filtered = all
        if let selectedProviderFilter {
            filtered = filtered.filter { $0.providerKind == selectedProviderFilter }
        }
        if preferences.attentionOnly {
            filtered = filtered.filter {
                $0.state != .available || $0.inCooldown || (remaining($0).map { $0 < 30 } ?? false) || store.quotaErrors.contains($0.id)
            }
        }
        let cards = sorted(filtered).map { account in
            ProxyCredentialCardView(
                credential: account,
                accountUsage: account.authIndex.flatMap { snapshot.accountUsage[$0] },
                accountQuota: store.quotas[account.id],
                quotaStale: store.quotaErrors.contains(account.id) && store.quotas[account.id] != nil,
                usagePeriod: snapshot.period,
                preferences: preferences,
                offline: offline,
                isRefreshing: store.refreshing,
                mutation: store.mutatingAccounts[account.id],
                actionTarget: self,
                priorityAction: #selector(cyclePriority(_:)),
                statusAction: #selector(toggleStatus(_:)),
                resetAction: #selector(triggerQuotaReset(_:)),
                contextMenuProvider: { [weak self] accountId in
                    self?.showAccountMenu(accountId)
                }
            )
        }
        let accounts = ProxyAccountsPanelView(
            cards: cards,
            active: all.filter { $0.state == .available }.count,
            total: all.count,
            fetchedAt: snapshot.fetchedAt,
            offline: offline,
            isRefreshing: store.refreshing,
            sort: preferences.sort,
            attentionOnly: preferences.attentionOnly,
            providerFilterTitle: distinctProviders.count > 1 ? (selectedProviderFilter?.displayName ?? "All") : nil,
            providerFilterActive: selectedProviderFilter != nil,
            target: self,
            refresh: #selector(refreshNow),
            sortAction: #selector(cycleAccountSort),
            filterAction: #selector(toggleAccountFilter),
            providerFilterAction: distinctProviders.count > 1 ? #selector(cycleProviderFilter) : nil
        )
        var panels: [NSView] = [accounts]
        if preferences.showUsage { panels.append(ProxyUsagePanelView(snapshot: snapshot, style: preferences.chart)) }
        let panel = StackedPanelView(panels: panels)
        if offline { panel.alphaValue = 0.65; panel.toolTip = store.error }
        return panel
    }

    private func versionFooterText(_ snapshot: ProxySnapshot?) -> String {
        var parts = ["Status Bar v\(updater.currentVersion)"]
        if let snapshot {
            if let serverVersion = snapshot.serverVersion {
                parts.append("EasyCLIProxyAPI v\(serverVersion)")
            }
            parts.append(snapshot.coreStatus)
            if let modelCount = snapshot.modelCount {
                parts.append("\(modelCount) models")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func scheduleRebuild() {
        guard !rebuildScheduled else { return }
        rebuildScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.rebuildScheduled = false
            self.rebuild(updateVisiblePanel: self.trackingMenu)
        }
    }

    private func rebuild(updateVisiblePanel: Bool = false) {
        let preferences = store.preferences
        let desiredAppearance: NSAppearance? = switch preferences.theme {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if NSApp.appearance?.name != desiredAppearance?.name {
            NSApp.appearance = desiredAppearance
        }
        VisualStyle.intensity = preferences.brightness
        let snapshot = store.snapshot
        if let snapshot { evaluateAlerts(snapshot, accounts: snapshot.credentials) }
        updateStatusItem(snapshot)

        let previousMenu = statusItem.menu
        let newContent = content()
        if updateVisiblePanel,
           let visibleItem = previousMenu?.items.first,
           let container = visibleItem.view as? MenuContentContainerView {
            container.replaceContent(with: newContent)
            if let footer = previousMenu?.items.first(where: { $0.identifier == Self.versionFooterIdentifier }) {
                footer.view = VersionFooterView(text: versionFooterText(snapshot))
            }
            previousMenu?.update()
            return
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.appearance = NSApp.appearance
        let panelItem = NSMenuItem()
        panelItem.view = MenuContentContainerView(content: newContent)
        menu.addItem(panelItem)
        menu.addItem(.separator())
        if let availableUpdate {
            menu.addItem(action("Update to v\(availableUpdate.version)...", "arrow.down.circle.fill", #selector(installAvailableUpdate)))
        }
        menu.addItem(action("Refresh", "arrow.clockwise", #selector(refreshNow)))
        menu.addItem(action("Open Dashboard", "safari", #selector(openDashboard)))
        menu.addItem(action("Settings...", "gearshape", #selector(openSettings), key: ","))
        menu.addItem(action("Check for Updates...", "arrow.triangle.2.circlepath", #selector(checkForUpdatesManually)))
        menu.addItem(.separator())
        menu.addItem(action("Quit", "power", #selector(quit), key: "q"))
        let footer = NSMenuItem()
        footer.identifier = Self.versionFooterIdentifier
        footer.view = VersionFooterView(text: versionFooterText(snapshot))
        menu.addItem(footer)
        statusItem.menu = menu
    }

    private func menuBarImage(width: CGFloat, height: CGFloat, draw: () -> Void) -> NSImage {
        let size = NSSize(width: max(1, width.rounded()), height: max(1, height.rounded()))
        let image = NSImage(size: size)
        let appearance = statusItem.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        for scale in 1...2 {
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(size.width) * scale,
                pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { continue }
            rep.size = size
            image.addRepresentation(rep)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            appearance.performAsCurrentDrawingAppearance {
                draw()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        return image
    }

    private func statusBarColor(for value: Double?, mode: MeterColors) -> NSColor? {
        guard let value else { return nil }
        switch mode {
        case .mono: return nil
        case .warnings: return value < 30 ? quotaColor(value) : nil
        case .full, .usage: return quotaColor(value)
        }
    }

    private func availableProviders(in credentials: [CredentialSummary]) -> [ProviderKind] {
        var seen: Set<ProviderKind> = []
        var result: [ProviderKind] = []
        for credential in credentials {
            if seen.insert(credential.providerKind).inserted {
                result.append(credential.providerKind)
            }
        }
        return result
    }

    private func quotaMeterImage(
        values: [Double?],
        meterStyle: MeterStyle,
        colorMode: MeterColors,
        overflowCount: Int = 0,
        groups: [StatusBarProviderGroup] = []
    ) -> NSImage {
        let allValues: [Double] = {
            if meterStyle == .accounts || meterStyle == .named {
                let win = groups.flatMap(\.cells).flatMap(\.windows).compactMap { $0 }
                return win.isEmpty ? groups.flatMap(\.cells).compactMap(\.value) : win
            }
            return values.compactMap { $0 }
        }()
        let hasColoredBrandIcon = groups.contains { group in
            group.provider.map(providerHasBrandColor) ?? false
        }
        let coloredIcons = (meterStyle == .accounts || meterStyle == .named) && colorMode == .full && hasColoredBrandIcon
        let isTemplate = !coloredIcons && allValues.allSatisfy { statusBarColor(for: $0, mode: colorMode) == nil }
        let image: NSImage
        switch meterStyle {
        case .combined, .percent:
            let height: CGFloat = 19
            let barHeight = AccountMeterMetrics.barHeight
            let gap: CGFloat = 3
            let barWidth: CGFloat = 34
            let drawValues = values.isEmpty ? [nil] : values
            let count = drawValues.count
            let percentText = meterStyle == .percent
                ? (drawValues.first ?? nil).map(formatQuotaPercent) ?? ""
                : ""
            let percentWidth = percentText.isEmpty
                ? 0
                : AccountMeterMetrics.percentGap + (percentText as NSString).size(withAttributes: [.font: AccountMeterMetrics.percentFont]).width.rounded(.up)
            image = menuBarImage(width: barWidth + percentWidth, height: height) { [weak self] in
                let total = CGFloat(count) * barHeight + CGFloat(count - 1) * gap
                var y = ((height - total) / 2).rounded() + total - barHeight
                for value in drawValues {
                    let track = NSRect(x: 0, y: y, width: barWidth, height: barHeight)
                    menuBarInk().withAlphaComponent(0.25).setFill()
                    NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
                    if let value {
                        let fraction = CGFloat(min(max(value, 0), 100) / 100)
                        var fill = track
                        fill.size.width = max(fraction > 0 ? barHeight : 0, track.width * fraction)
                        let color = self?.statusBarColor(for: value, mode: colorMode) ?? menuBarInk()
                        color.setFill()
                        NSBezierPath(roundedRect: fill, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
                    }
                    y -= barHeight + gap
                }
                if !percentText.isEmpty {
                    let size = (percentText as NSString).size(withAttributes: [.font: AccountMeterMetrics.percentFont])
                    (percentText as NSString).draw(
                        at: NSPoint(x: barWidth + AccountMeterMetrics.percentGap, y: ((height - size.height) / 2).rounded()),
                        withAttributes: [.font: AccountMeterMetrics.percentFont, .foregroundColor: menuBarInk()]
                    )
                }
            }
        case .accounts, .named:
            let showsLabel = meterStyle == .named
            let height: CGFloat = showsLabel ? 20 : 18
            let barHeight = AccountMeterMetrics.barHeight
            let barWidth = AccountMeterMetrics.barWidth
            let percentGap = AccountMeterMetrics.percentGap
            let layout = AccountMeterMetrics.groupedLayout(groups: groups, overflow: overflowCount)
            image = menuBarImage(width: layout.width, height: height) { [weak self] in
                let barY: CGFloat = showsLabel ? 2 : (height - barHeight) / 2
                let percentFont = AccountMeterMetrics.percentFont
                var x: CGFloat = 0
                func drawBar(in track: NSRect, value: Double?, color: NSColor) {
                    menuBarInk().withAlphaComponent(0.25).setFill()
                    NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
                    guard let value else { return }
                    let fraction = CGFloat(min(max(value, 0), 100) / 100)
                    var fill = track
                    fill.size.width = max(fraction > 0 ? track.height : 0, track.width * fraction)
                    color.setFill()
                    NSBezierPath(roundedRect: fill, xRadius: track.height / 2, yRadius: track.height / 2).fill()
                }
                for (groupIndex, group) in groups.enumerated() {
                    if groupIndex > 0 {
                        x += AccountMeterMetrics.dividerGap
                        menuBarInk().withAlphaComponent(0.24).setFill()
                        NSRect(x: x, y: ((height - 14) / 2).rounded(), width: AccountMeterMetrics.dividerWidth, height: 14).fill()
                        x += AccountMeterMetrics.dividerWidth + AccountMeterMetrics.dividerGap
                    }
                    if let kind = group.provider {
                        let iconY = ((height - AccountMeterMetrics.iconSize) / 2).rounded()
                        let iconRect = NSRect(x: x, y: iconY, width: AccountMeterMetrics.iconSize, height: AccountMeterMetrics.iconSize)
                        drawProviderIcon(kind, in: iconRect, color: menuBarProviderColor(kind, mode: colorMode))
                        x += AccountMeterMetrics.iconSize + AccountMeterMetrics.iconGap
                    }
                    for (cellIndex, cell) in group.cells.enumerated() {
                        if cellIndex > 0 {
                            x += AccountMeterMetrics.intraGroupGap
                        }
                        let cellWindows = cell.windows.compactMap { $0 }
                        if cellWindows.count > 1 {
                            let half = ((barWidth - 2) / 2).rounded(.down)
                            for (slot, windowValue) in cellWindows.prefix(2).enumerated() {
                                drawBar(
                                    in: NSRect(x: x + CGFloat(slot) * (half + 2), y: barY, width: half, height: barHeight),
                                    value: windowValue,
                                    color: self?.statusBarColor(for: windowValue, mode: colorMode) ?? menuBarInk()
                                )
                            }
                        } else {
                            drawBar(
                                in: NSRect(x: x, y: barY, width: barWidth, height: barHeight),
                                value: cell.value,
                                color: self?.statusBarColor(for: cell.value, mode: colorMode) ?? menuBarInk()
                            )
                        }
                        if let value = cell.value {
                            let percent = formatQuotaPercent(value) as NSString
                            let textX = x + barWidth + percentGap
                            if let tagText = cell.bottleneckLabel {
                                let tag = tagText as NSString
                                let tagSize = tag.size(withAttributes: [.font: AccountMeterMetrics.windowTagFont])
                                let pctSize = percent.size(withAttributes: [.font: AccountMeterMetrics.stackedPercentFont])
                                let colW = max(tagSize.width, pctSize.width).rounded(.up)
                                let tagColor = menuBarInk().withAlphaComponent(0.75)
                                tag.draw(
                                    at: NSPoint(x: textX + ((colW - tagSize.width) / 2).rounded(), y: (height - tagSize.height - 1).rounded()),
                                    withAttributes: [.font: AccountMeterMetrics.windowTagFont, .foregroundColor: tagColor]
                                )
                                percent.draw(
                                    at: NSPoint(x: textX + ((colW - pctSize.width) / 2).rounded(), y: 1),
                                    withAttributes: [.font: AccountMeterMetrics.stackedPercentFont, .foregroundColor: menuBarInk()]
                                )
                            } else {
                                let size = percent.size(withAttributes: [.font: percentFont])
                                percent.draw(
                                    at: NSPoint(x: textX, y: ((height - size.height) / 2).rounded()),
                                    withAttributes: [.font: percentFont, .foregroundColor: menuBarInk()]
                                )
                            }
                        }
                        if showsLabel, let label = cell.label, !label.isEmpty {
                            let size = (label as NSString).size(withAttributes: [.font: AccountMeterMetrics.labelFont])
                            let labelY = (height - size.height - 1).rounded()
                            (label as NSString).draw(
                                at: NSPoint(x: x, y: labelY),
                                withAttributes: [.font: AccountMeterMetrics.labelFont, .foregroundColor: menuBarInk()]
                            )
                        }
                        x += AccountMeterMetrics.cellWidth(for: cell)
                    }
                }
                if overflowCount > 0 {
                    let text = "+\(overflowCount)" as NSString
                    let font = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .semibold)
                    let size = text.size(withAttributes: [.font: font])
                    text.draw(
                        at: NSPoint(x: x + 4, y: ((height - size.height) / 2).rounded()),
                        withAttributes: [.font: font, .foregroundColor: menuBarInk()]
                    )
                }
            }
        }
        image.isTemplate = isTemplate
        image.accessibilityDescription = "CLI Proxy API quota"
        return image
    }

    private func usageGraphImage(_ points: [Double], chartStyle: UsageChartStyle) -> NSImage {
        let width: CGFloat = 26
        let height: CGFloat = 12
        let sampleCount = chartStyle == .bars ? 9 : 26
        let sampled: [Double]
        if points.count <= sampleCount {
            sampled = points
        } else {
            sampled = (0..<sampleCount).map { points[($0 * (points.count - 1)) / (sampleCount - 1)] }
        }
        let peak = max(sampled.max() ?? 0, 1)
        let image = menuBarImage(width: width, height: height) {
            switch chartStyle {
            case .bars:
                let gap: CGFloat = 1
                let barWidth = max(1, (width - gap * CGFloat(sampled.count - 1)) / CGFloat(sampled.count))
                for (index, value) in sampled.enumerated() {
                    let x = CGFloat(index) * (barWidth + gap)
                    if value <= 0 {
                        menuBarInk().withAlphaComponent(0.35).setFill()
                        NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: barWidth, height: 2), xRadius: 1, yRadius: 1).fill()
                        continue
                    }
                    let barHeight = max(2, (height - 1) * CGFloat(value / peak))
                    menuBarInk().setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: barWidth, height: barHeight),
                                 xRadius: min(1, barWidth / 2), yRadius: min(1, barWidth / 2)).fill()
                }
            case .line, .area:
                let path = NSBezierPath()
                for (index, value) in sampled.enumerated() {
                    let x = CGFloat(index) / CGFloat(max(sampled.count - 1, 1)) * (width - 1)
                    let y = CGFloat(value / peak) * (height - 2) + 1
                    if index == 0 { path.move(to: NSPoint(x: x, y: y)) }
                    else { path.line(to: NSPoint(x: x, y: y)) }
                }
                if chartStyle == .area, let area = path.copy() as? NSBezierPath {
                    area.line(to: NSPoint(x: width - 1, y: 0))
                    area.line(to: NSPoint(x: 0, y: 0))
                    area.close()
                    menuBarInk().withAlphaComponent(0.18).setFill()
                    area.fill()
                }
                path.lineWidth = 1
                path.lineJoinStyle = .round
                menuBarInk().setStroke()
                path.stroke()
            }
        }
        image.isTemplate = true
        image.accessibilityDescription = "Usage"
        return image
    }

    private func statusBarImage(
        meterValues: [Double?],
        meterStyle: MeterStyle,
        graphPoints: [Double]?,
        chartStyle: UsageChartStyle,
        colorMode: MeterColors,
        overflowCount: Int = 0,
        groups: [StatusBarProviderGroup] = []
    ) -> NSImage? {
        var images: [NSImage] = []
        let hasMeter = (meterStyle == .accounts || meterStyle == .named) ? !groups.isEmpty : !meterValues.isEmpty
        if hasMeter {
            images.append(quotaMeterImage(values: meterValues, meterStyle: meterStyle, colorMode: colorMode,
                                          overflowCount: overflowCount, groups: groups))
        }
        if let graphPoints, graphPoints.count >= 2 {
            images.append(usageGraphImage(graphPoints, chartStyle: chartStyle))
        }
        guard !images.isEmpty else { return nil }
        let gap: CGFloat = images.count > 1 ? 8 : 0
        let trailing: CGFloat = graphPoints == nil ? 0 : 4
        let height = images.map(\.size.height).max() ?? 0
        let width = images.reduce(0) { $0 + $1.size.width } + gap * CGFloat(images.count - 1) + trailing
        let composite = menuBarImage(width: width, height: height) {
            var x: CGFloat = 0
            for image in images {
                let y = (height - image.size.height) / 2
                image.draw(in: NSRect(x: x, y: y, width: image.size.width, height: image.size.height))
                x += image.size.width + gap
            }
        }
        composite.isTemplate = images.allSatisfy(\.isTemplate)
        return composite
    }

    private func statusBarAccountId(at point: NSPoint, in button: NSButton) -> String? {
        let style = store.preferences.meter
        guard store.preferences.showMeter,
              style == .accounts || style == .named,
              !statusBarAccountHitRanges.isEmpty,
              let cell = button.cell else {
            return nil
        }
        let imageRect = cell.imageRect(forBounds: button.bounds)
        guard imageRect.contains(point) else { return nil }
        let x = point.x - imageRect.minX
        guard x < statusBarMeterWidth else { return nil }
        return statusBarAccountHitRanges.first { $0.range.contains(x) }?.accountId
    }

    private func updateStatusItem(_ snapshot: ProxySnapshot?) {
        guard let button = statusItem.button else { return }
        let preferences = store.preferences
        let accounts = snapshot.map { sorted($0.credentials) } ?? []
        let counted = accounts.filter(isCountedForQuota)
        let perAccount = preferences.meter == .accounts || preferences.meter == .named
        let enabledLabels = [(preferences.showFiveHours, "5h"), (preferences.showWeekly, "Weekly")].filter(\.0).map(\.1)

        var meterValues: [Double?] = []
        var providerGroups: [StatusBarProviderGroup] = []
        var accountOverflow = 0

        if preferences.showMeter {
            if perAccount {
                let visible = Array(counted.prefix(10))
                accountOverflow = max(0, counted.count - visible.count)
                if visible.isEmpty {
                    providerGroups = [StatusBarProviderGroup(provider: nil, cells: [
                        StatusBarAccountCell(accountId: "", value: nil, windows: [], label: nil, bottleneckLabel: nil)
                    ])]
                } else {
                    providerGroups = groupAccountsByProvider(visible).map { group in
                        let cells = group.accounts.map { account -> StatusBarAccountCell in
                            let quotaWindows = store.quotas[account.id]?.windows ?? []
                            var labeledWindows: [(String, Double)] = enabledLabels.compactMap { label in
                                guard let remaining = quotaWindows.first(where: { $0.label == label })?.remaining else { return nil }
                                return (label == "Weekly" ? "W" : label, remaining)
                            }
                            if labeledWindows.isEmpty {
                                labeledWindows = Array(quotaWindows.compactMap { w in
                                    w.remaining.map { (w.label == "Weekly" ? "W" : w.label, $0) }
                                }.prefix(2))
                            }
                            let tightest = labeledWindows.min { $0.1 < $1.1 }
                            let bottleneckLabel = labeledWindows.count > 1 ? tightest?.0 : nil
                            let rawLabel = account.note ?? accountEmailPrefix(account.displayName) ?? account.displayName
                            let truncated = accountMeterLabel(rawLabel, maxWidth: AccountMeterMetrics.barWidth, width: AccountMeterMetrics.labelWidth)
                            return StatusBarAccountCell(
                                accountId: account.id,
                                value: tightest?.1,
                                windows: labeledWindows.map { Optional($0.1) },
                                label: truncated,
                                bottleneckLabel: bottleneckLabel
                            )
                        }
                        return StatusBarProviderGroup(provider: group.provider, cells: cells)
                    }
                }
                let layout = AccountMeterMetrics.groupedLayout(groups: providerGroups, overflow: accountOverflow)
                statusBarAccountHitRanges = layout.hitRanges
                statusBarMeterWidth = layout.width
            } else {
                statusBarAccountHitRanges = []
                statusBarMeterWidth = 0
                let aggregates = aggregateQuota(accounts)
                meterValues = aggregates.compactMap { $0 }
                if meterValues.isEmpty {
                    let fallback = counted.compactMap { remaining($0) }
                    meterValues = fallback.isEmpty ? [nil] : [fallback.reduce(0, +) / Double(fallback.count)]
                }
            }
        } else {
            statusBarAccountHitRanges = []
            statusBarMeterWidth = 0
        }

        let points = preferences.showSparkline ? snapshot.flatMap {
            $0.usage?.tokenSeries(period: $0.period, now: $0.fetchedAt)
        } : nil
        let graphPoints = (points?.count ?? 0) >= 2 ? points : nil

        let statusImage = statusBarImage(
            meterValues: meterValues,
            meterStyle: preferences.meter,
            graphPoints: graphPoints,
            chartStyle: preferences.chart,
            colorMode: preferences.colors,
            overflowCount: accountOverflow,
            groups: perAccount ? providerGroups : []
        )

        button.setAccessibilityLabel("CLI Proxy API Status")
        if let statusImage {
            button.title = ""
            button.image = statusImage
            button.imagePosition = .imageOnly
        } else {
            button.title = ""
            let fallback = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: "CLI Proxy API Status")
            fallback?.isTemplate = true
            button.image = fallback
            button.imagePosition = .imageOnly
        }
        button.alphaValue = store.error == nil ? 1 : 0.55

        var tooltip: [String] = []
        let aggregates = aggregateQuota(accounts)
        if !enabledLabels.isEmpty {
            let summaryLine = zip(enabledLabels, aggregates).map { label, value in
                "\(label) \(value.map(formatQuotaPercent) ?? "--")"
            }.joined(separator: " · ")
            tooltip.append(summaryLine)
        }
        tooltip.append("Average remaining across \(counted.count) active account(s).")
        if perAccount && !counted.isEmpty {
            let details = counted.compactMap { account -> String? in
                let wins = store.quotas[account.id]?.windows ?? []
                let shown = wins.filter { $0.label == "5h" || $0.label == "Weekly" || $0.label == "Fable / Mythos" }
                let parts = (shown.isEmpty ? Array(wins.prefix(3)) : shown).compactMap { w -> String? in
                    let shortLabel = w.label == "Weekly" ? "W" : (w.label == "Fable / Mythos" ? "Fable" : w.label)
                    return w.remaining.map { "\(shortLabel) \(formatQuotaPercent($0))" }
                }
                guard !parts.isEmpty else { return nil }
                let label = account.note ?? accountEmailPrefix(account.displayName) ?? account.displayName
                let plan = resolvedPlan(credential: account, quota: store.quotas[account.id])
                let tag = [account.providerKind.displayName, plan].compactMap { $0 }.joined(separator: " ")
                return "[\(tag)] \(label) \(parts.joined(separator: " "))"
            }
            if !details.isEmpty {
                tooltip.append("Accounts: \(details.joined(separator: " · "))")
                tooltip.append("Right-click an account's bar for its actions.")
            }
        }
        if let err = store.error {
            tooltip.insert("Offline: \(err)", at: 0)
        }
        button.toolTip = tooltip.joined(separator: "\n")
    }

    private func action(_ title: String, _ symbol: String, _ selector: Selector, key: String = "", payload: Any? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: enabled ? selector : nil, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.representedObject = payload
        item.isEnabled = enabled
        return item
    }

    private func accountMenu(_ account: CredentialSummary) -> NSMenu {
        let menu = NSMenu()
        let header = NSMenuItem(title: account.displayName, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(action("Account Details", "list.bullet.rectangle", #selector(accountDetails(_:)), payload: account))
        menu.addItem(action("Open Dashboard", "safari", #selector(openDashboard)))
        menu.addItem(action("Copy Account", "doc.on.doc", #selector(copyAccount(_:)), payload: account.displayName))
        if let index = account.authIndex {
            menu.addItem(action("Copy Auth Index", "doc.on.doc", #selector(copyAccount(_:)), payload: index))
        }
        let canWrite = store.error == nil && store.mutatingAccounts[account.id] == nil
        menu.addItem(.separator())
        menu.addItem(action(account.disabled ? "Resume" : "Pause", account.disabled ? "play" : "pause",
                            #selector(toggleAccount(_:)), payload: account, enabled: canWrite))
        menu.addItem(action("Refresh Token", "arrow.clockwise", #selector(refreshCredential(_:)),
                            payload: account, enabled: canWrite && !account.disabled))
        if account.authIndex != nil {
            menu.addItem(action(account.inCooldown ? "Clear Cooldown" : "Reset Cooldown", "clock.arrow.circlepath",
                                #selector(resetCooldown(_:)), payload: account, enabled: canWrite))
        }
        let resetOptions = account.disabled ? [] : (store.quotas[account.id]?.resetOptions ?? [])
        if !resetOptions.isEmpty {
            menu.addItem(.separator())
            for option in resetOptions {
                menu.addItem(action("\(option.buttonTitle)…", "arrow.counterclockwise",
                                    #selector(triggerQuotaResetFromMenu(_:)),
                                    payload: (account, option), enabled: canWrite))
            }
        }
        menu.addItem(.separator())
        menu.addItem(action("Edit Account Note…", "pencil", #selector(editNote(_:)), payload: account, enabled: canWrite))
        menu.addItem(action("Set Routing Priority…", "arrow.up.arrow.down", #selector(editPriority(_:)), payload: account, enabled: canWrite))
        if ["claude", "anthropic", "codex", "openai", "copilot"].contains(account.provider.lowercased()) {
            menu.addItem(action("Sign In Again…", "person.badge.key", #selector(signInAgain(_:)), payload: account, enabled: canWrite))
        }
        return menu
    }

    private func showAccountMenu(_ accountId: String) {
        afterMenuCloses { [weak self] in
            guard let self, let account = self.credential(withId: accountId), let button = self.statusItem.button else { return }
            let menu = self.accountMenu(account)
            menu.appearance = NSApp.appearance
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    @objc private func cyclePriority(_ sender: BadgeView) {
        guard let accountId = sender.accountId, let account = credential(withId: accountId) else { return }
        let next = nextRoutingPriority(after: account.priority)
        mutate(account, kind: .priority, path: "/credentials/fields", fields: ["priority": next])
    }

    @objc private func toggleStatus(_ sender: BadgeView) {
        guard let accountId = sender.accountId,
              let account = credential(withId: accountId),
              let actionKind = sender.currentValue else { return }
        switch actionKind {
        case "pause":
            mutate(account, kind: .status, path: "/credentials/status", fields: ["disabled": true])
        case "resume":
            mutate(account, kind: .status, path: "/credentials/status", fields: ["disabled": false])
        case "cooldown":
            Task {
                do { try await store.resetCooldown(account) }
                catch { showMessage("Cooldown reset failed", error.localizedDescription) }
            }
        case "reauth":
            afterMenuCloses { [weak self] in
                self?.startSignInFlow(for: account)
            }
        default:
            break
        }
    }

    @objc private func cycleProviderFilter() {
        let providers = availableProviders(in: store.snapshot?.credentials ?? [])
        guard providers.count > 1 else {
            selectedProviderFilter = nil
            return
        }
        if let current = selectedProviderFilter, let index = providers.firstIndex(of: current) {
            selectedProviderFilter = index + 1 < providers.count ? providers[index + 1] : nil
        } else {
            selectedProviderFilter = providers.first
        }
        rebuild(updateVisiblePanel: trackingMenu)
    }

    @objc private func cycleAccountSort() {
        store.preferences.sortRaw = store.preferences.sort.next.rawValue
    }

    @objc private func toggleAccountFilter() {
        store.preferences.attentionOnly.toggle()
    }

    @objc private func accountDetails(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        let quota = store.quotas[account.id]
        let windows: [String] = (quota?.windows ?? []).map { window in
            let percent = window.remaining.map { "\(Int($0.rounded()))% remaining" } ?? "Unavailable"
            let reset: String? = window.reset.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) }
            let details: [String?] = [window.label, percent, reset, window.pace()?.text]
            return details.compactMap { $0 }.joined(separator: " · ")
        }
        let usage: String? = account.authIndex.flatMap { store.snapshot?.accountUsage[$0] }.map {
            "\(compactNumber($0.requests)) requests · \(compactNumber($0.tokens)) tokens · \(compactNumber($0.failures)) errors"
        }
        let creditExpiry: String? = quota?.creditExpiry.map { "Credit expires \(DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short))" }
        let priorityLine = "Routing priority: \(account.priority ?? 0)"
        let cooldownLine = account.inCooldown ? "Cooldown active (\(account.cooldownCount))" : nil
        let facts: [String?] = [account.name, priorityLine, cooldownLine, usage, quota?.balance, creditExpiry]
        let summary = facts.compactMap { $0 } + windows
        showMessage(account.displayName, summary.joined(separator: "\n"))
    }

    @objc private func copyAccount(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    @objc private func toggleAccount(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        mutate(account, kind: .status, path: "/credentials/status", fields: ["disabled": !account.disabled])
    }

    @objc private func refreshCredential(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        Task {
            do { try await store.refreshCredential(account) }
            catch { showMessage("Token refresh failed", error.localizedDescription) }
        }
    }

    @objc private func resetCooldown(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        Task {
            do { try await store.resetCooldown(account) }
            catch { showMessage("Cooldown reset failed", error.localizedDescription) }
        }
    }

    @objc private func triggerQuotaReset(_ sender: ResetCreditButton) {
        guard let account = credential(withId: sender.accountId) else { return }
        let option = sender.resetOption
        afterMenuCloses { [weak self] in
            self?.confirmAndConsumeQuotaReset(account: account, option: option)
        }
    }

    @objc private func triggerQuotaResetFromMenu(_ sender: NSMenuItem) {
        guard let (account, option) = sender.representedObject as? (CredentialSummary, QuotaResetOption) else { return }
        afterMenuCloses { [weak self] in
            self?.confirmAndConsumeQuotaReset(account: account, option: option)
        }
    }

    private func confirmAndConsumeQuotaReset(account: CredentialSummary, option: QuotaResetOption) {
        var lines = [
            option.detailText,
            "Remaining: \(option.remainingCount) credit\(option.remainingCount == 1 ? "" : "s")",
        ]
        if let exp = option.expiresAt {
            lines.append("Expires: \(DateFormatter.localizedString(from: exp, dateStyle: .medium, timeStyle: .short))")
        }
        if case .claudeGrant(_, _, _, let label) = option.kind, !label.isEmpty {
            lines.append("\n\(label)")
        }
        lines.append("\nSpending a reset credit cannot be undone.")
        guard confirmAction(
            title: "\(option.shortTitle) for \(account.displayName)?",
            detail: lines.joined(separator: "\n"),
            confirmTitle: option.shortTitle
        ) else { return }
        let requestID = UUID().uuidString
        Task {
            await redeemQuotaReset(account: account, option: option, requestID: requestID)
        }
    }

    private func redeemQuotaReset(account: CredentialSummary, option: QuotaResetOption, requestID: String) async {
        do {
            let summary = try await store.consumeQuotaReset(account, option: option, requestID: requestID)
            showMessage("\(option.shortTitle) complete", "\(account.displayName)\n\(summary)")
        } catch {
            if confirmAction(
                title: "\(option.shortTitle) failed",
                detail: "\(error.localizedDescription)\n\nRetry safely with the same request ID?",
                confirmTitle: "Retry"
            ) {
                await redeemQuotaReset(account: account, option: option, requestID: requestID)
            }
        }
    }

    private func confirmAction(title: String, detail: String, confirmTitle: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.alertStyle = .informational
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func editNote(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        afterMenuCloses { [weak self] in
            guard let self, let value = self.prompt("Account Note", detail: account.displayName, value: account.note ?? "") else { return }
            self.mutate(account, kind: .note, path: "/credentials/fields", fields: ["note": value])
        }
    }

    @objc private func editPriority(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        afterMenuCloses { [weak self] in
            guard let self,
                  let value = self.prompt("Routing Priority", detail: "Higher numbers route first.", value: String(account.priority ?? 0)) else { return }
            guard let priority = Int32(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                self.showMessage("Invalid priority", "Enter a whole number.")
                return
            }
            self.mutate(account, kind: .priority, path: "/credentials/fields", fields: ["priority": Int(priority)])
        }
    }

    private func mutate(_ account: CredentialSummary, kind: AccountMutationKind, path: String, fields: [String: Any]) {
        Task {
            do { try await store.modifyCredential(account, kind: kind, path: path, fields: fields) }
            catch { showMessage("Account update failed", error.localizedDescription) }
        }
    }

    private func prompt(_ title: String, detail: String, value: String = "", save: String = "Save") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 345, height: 24))
        field.stringValue = value
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: save)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    private func showMessage(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func refresh(manual: Bool = false) async {
        await store.refresh(includeQuotas: manual)
        if store.snapshot == nil, store.error?.contains("비밀번호") == true, !promptedForLogin {
            promptedForLogin = true
            openSettings()
        }
    }

    @objc private func refreshNow() {
        Task { await refresh(manual: true) }
    }

    @objc private func openDashboard() {
        if let url = store.dashboardLink { NSWorkspace.shared.open(url) }
    }

    @objc private func openSettings() {
        store.showingSettings = true
        if settingsWindow == nil {
            let height = min(700, (NSScreen.main?.visibleFrame.height ?? 760) - 50)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: height),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "CLI Proxy API Settings"
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(rootView: ScrollView { SettingsView(store: store) })
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func checkForUpdatesManually() {
        afterMenuCloses { [weak self] in
            Task { await self?.checkAppUpdates(userInitiated: true) }
        }
    }

    @objc private func installAvailableUpdate() {
        afterMenuCloses { [weak self] in
            guard let self, let update = self.availableUpdate else { return }
            self.promptForUpdate(update, userInitiated: true)
        }
    }

    private func checkAppUpdates(userInitiated: Bool) async {
        guard userInitiated || store.preferences.checkUpdates, !isInstallingUpdate else { return }
        do {
            let update = try await updater.checkForUpdate()
            availableUpdate = update
            rebuild(updateVisiblePanel: trackingMenu)
            guard let update else {
                if userInitiated {
                    showMessage("You're up to date", "CLI Proxy API Status v\(updater.currentVersion) is the latest version.")
                }
                return
            }
            let skipped = UserDefaults.standard.string(forKey: Self.skippedAppVersionKey)
            if userInitiated || skipped != update.version {
                promptForUpdate(update, userInitiated: userInitiated)
            }
        } catch {
            if userInitiated {
                showMessage("Could not check for updates", error.localizedDescription)
            }
        }
    }

    private func promptForUpdate(_ update: AppUpdater.Update, userInitiated: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "CLI Proxy API Status v\(update.version) is available"
        var notes = (update.release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if notes.count > 900 {
            notes = String(notes.prefix(900)) + "..."
        }
        let blocker = updater.installBlocker()
        alert.informativeText = [
            "You have v\(updater.currentVersion).",
            notes.isEmpty ? nil : notes,
            blocker,
        ].compactMap { $0 }.joined(separator: "\n\n")
        alert.addButton(withTitle: blocker == nil ? "Install and Relaunch" : "Open Download Page")
        alert.addButton(withTitle: "Later")
        if !userInitiated {
            alert.addButton(withTitle: "Skip This Version")
        }
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if blocker == nil {
                Task { await installUpdate(update) }
            } else {
                NSWorkspace.shared.open(update.release.htmlUrl)
            }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(update.version, forKey: Self.skippedAppVersionKey)
        default:
            break
        }
    }

    private func installUpdate(_ update: AppUpdater.Update) async {
        guard !isInstallingUpdate else { return }
        isInstallingUpdate = true
        let progress = UpdateProgressWindow(title: "Updating CLI Proxy API Status")
        progress.show()
        do {
            try await updater.install(update) { step in
                progress.update(step.message, fraction: step.fraction, detail: step.detail)
            }
        } catch {
            progress.close()
            isInstallingUpdate = false
            let alert = NSAlert()
            alert.messageText = "Update failed"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Open Download Page")
            alert.addButton(withTitle: "Close")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(update.release.htmlUrl)
            }
        }
    }

    @objc private func signInAgain(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        afterMenuCloses { [weak self] in
            self?.startSignInFlow(for: account)
        }
    }

    private func startSignInFlow(for account: CredentialSummary) {
        store.setMutating(.reauth, for: account.id)
        Task {
            defer { store.setMutating(nil, for: account.id) }
            do {
                let login = try await store.startOAuth(account)
                NSWorkspace.shared.open(login.url)
                guard let callback = prompt("Sign In Again", detail: login.userCode.map {
                    "Enter code \($0) in the browser, then continue here."
                } ?? "Complete sign-in in the browser. Paste the final callback URL if the remote callback does not open.",
                save: "Continue") else { return }
                try await store.finishOAuth(login, callback: callback.trimmingCharacters(in: .whitespacesAndNewlines))
                await refresh(manual: true)
                showMessage("Sign-in complete", account.displayName)
            } catch { showMessage("Sign-in could not finish", error.localizedDescription) }
        }
    }
}

@main
private enum CLIProxyAPIStatusBarMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = ProxyAppDelegate()
        app.delegate = delegate
        app.run()
    }
}


