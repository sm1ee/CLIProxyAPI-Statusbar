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
        isEnabled = enabled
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

/// Reset-credit action in the card footer. Reads as a link at rest and becomes a tinted pill on hover.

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

// The menu panels below use the same AppKit palette, panel dimensions, badge,
// chart, stacking, and native menu presentation as codex-lb-statusbar.
private func quotaColor(_ percent: Double) -> NSColor {
    if percent < 10 { return VisualStyle.red }
    if percent < 30 { return VisualStyle.amber }
    return VisualStyle.green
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

private final class ProxyCredentialCardView: NSView {
    static let height: CGFloat = VisualStyle.accountCardHeight

    init(credential: CredentialSummary, accountUsage: AccountUsage?, accountQuota: AccountQuota?,
         quotaStale: Bool, usagePeriod: UsagePeriod, preferences: ProxyPreferences, actions: NSMenu) {
        super.init(frame: NSRect(x: 0, y: 0, width: VisualStyle.contentWidth, height: Self.height))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = VisualStyle.cardBackground.resolvedCG
        layer?.borderColor = VisualStyle.border.resolvedCG
        layer?.borderWidth = 1
        layer?.cornerRadius = VisualStyle.cardRadius

        menu = actions
        let title = makeLabel(credential.displayName, size: 13, weight: .semibold)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let subtitle = makeLabel(credential.note ?? credential.name, size: 11, color: VisualStyle.textMuted)
        subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let identity = NSStackView(views: [title, subtitle])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = 1
        identity.translatesAutoresizingMaskIntoConstraints = false

        let provider = BadgeView(text: accountQuota?.plan?.capitalized ?? credential.provider.capitalized, tone: .neutral)
        let statusText: String
        let statusTone: BadgeView.Tone
        switch credential.state {
        case _ where credential.disabled: statusText = "Paused"; statusTone = .neutral
        case _ where credential.requiresLogin: statusText = "Re-auth"; statusTone = .danger
        case .available: statusText = "Active"; statusTone = .active
        case .unavailable: statusText = "Unavailable"; statusTone = .danger
        case .unknown: statusText = "Unknown"; statusTone = .warning
        }
        let status = BadgeView(text: statusText, tone: statusTone, dot: credential.state == .available)
        let topRow = NSStackView(views: [identity, provider, status])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6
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
        let windows = (accountQuota?.windows ?? []).filter { window in
            (window.label != "5h" || preferences.showFiveHours) && (window.label != "Weekly" || preferences.showWeekly)
        }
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

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = VisualStyle.border.resolvedCG
        addSubview(divider)
        let requestInfo = accountUsage.map { "\(compactNumber($0.requests)) req · \(compactNumber($0.tokens)) tokens" }
        let extraWindows = windows.count > 2 ? "+\(windows.count - 2) limits" : nil
        let credit = accountQuota?.resetCredits.flatMap { $0 > 0 ? "\($0) reset credits" : nil }
        let footerText = [requestInfo, accountQuota?.balance ?? credit, extraWindows].compactMap { $0 }.joined(separator: " · ")
        let footer = NSStackView(views: [
            makeLabel(footerText.isEmpty ? "Auth file" : footerText, size: 11, color: VisualStyle.textMuted),
            NSView.spacer(),
            makeLabel(quotaStale ? "Stale quota" : credential.provider.capitalized, size: 11, color: VisualStyle.textMuted),
        ])
        footer.orientation = .horizontal
        footer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(footer)
        let pad = VisualStyle.cardPadding
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: VisualStyle.contentWidth),
            heightAnchor.constraint(equalToConstant: Self.height),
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
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class ProxyAccountsPanelView: RoundedPanelView {
    init(cards: [ProxyCredentialCardView], active: Int, total: Int, fetchedAt: Date, offline: Bool, target: AnyObject, refresh: Selector) {
        let gap: CGFloat = 8
        let chrome: CGFloat = 40
        let listHeight = cards.isEmpty ? 56 : CGFloat(cards.count) * ProxyCredentialCardView.height + CGFloat(max(0, cards.count - 1)) * gap
        let visibleHeight = min(listHeight, 4 * ProxyCredentialCardView.height + 3 * gap)
        super.init(width: VisualStyle.menuWidth, height: chrome + visibleHeight)

        let refreshButton = NSButton()
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.target = target
        refreshButton.action = refresh
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        refreshButton.contentTintColor = VisualStyle.textMuted
        refreshButton.widthAnchor.constraint(equalToConstant: 22).isActive = true
        refreshButton.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let age = offline ? "Offline · \(shortDuration(Date().timeIntervalSince(fetchedAt))) ago"
            : "Updated \(DateFormatter.localizedString(from: fetchedAt, dateStyle: .none, timeStyle: .short))"
        let meta = "\(active)/\(total) active · \(age)"
        let header = sectionHeader("Accounts", meta: meta, accessory: refreshButton)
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
    private let store = ProxyStore()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var settingsWindow: NSWindow?
    private var refreshTimer: Timer?
    private var observations: Set<AnyCancellable> = []
    private var hotKey: GlobalHotKey?
    private var trackingMenu = false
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

        store.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.rebuild() }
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
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        Task { await refresh() }
    }

    func applicationWillTerminate(_ notification: Notification) { refreshTimer?.invalidate() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        statusItem.button?.performClick(nil)
        return true
    }
    func menuWillOpen(_ menu: NSMenu) { trackingMenu = true }
    func menuDidClose(_ menu: NSMenu) {
        trackingMenu = false
        DispatchQueue.main.async { [weak self] in self?.rebuild() }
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
            let values = accounts.filter { !$0.disabled && !$0.requiresLogin }.compactMap { account in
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
        let all = snapshot.credentials
        let filtered = preferences.attentionOnly ? all.filter {
            $0.state != .available || (remaining($0).map { $0 < 30 } ?? false) || store.quotaErrors.contains($0.id)
        } : all
        let cards = sorted(filtered).map { account in
            ProxyCredentialCardView(credential: account,
                                    accountUsage: account.authIndex.flatMap { snapshot.accountUsage[$0] },
                                    accountQuota: store.quotas[account.id],
                                    quotaStale: store.quotaErrors.contains(account.id) && store.quotas[account.id] != nil,
                                    usagePeriod: snapshot.period, preferences: preferences, actions: accountMenu(account))
        }
        let accounts = ProxyAccountsPanelView(cards: cards, active: all.filter { $0.state == .available }.count,
            total: all.count, fetchedAt: snapshot.fetchedAt, offline: store.error != nil, target: self, refresh: #selector(refreshNow))
        var panels: [NSView] = [accounts]
        if preferences.showUsage { panels.append(ProxyUsagePanelView(snapshot: snapshot, style: preferences.chart)) }
        let panel = StackedPanelView(panels: panels)
        if store.error != nil { panel.alphaValue = 0.65; panel.toolTip = store.error }
        return panel
    }

    private func rebuild() {
        guard !trackingMenu else { return }
        let preferences = store.preferences
        switch preferences.theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        VisualStyle.intensity = preferences.brightness
        let snapshot = store.snapshot
        if let snapshot { evaluateAlerts(snapshot, accounts: snapshot.credentials) }
        updateStatusItem(snapshot)
        let menu = NSMenu()
        menu.delegate = self
        menu.appearance = NSApp.appearance
        let panelItem = NSMenuItem()
        panelItem.view = MenuContentContainerView(content: content())
        menu.addItem(panelItem)
        menu.addItem(.separator())
        menu.addItem(action("Refresh", "arrow.clockwise", #selector(refreshNow)))
        menu.addItem(action("Open Dashboard", "safari", #selector(openDashboard)))
        menu.addItem(action("Settings...", "gearshape", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(action("Quit", "power", #selector(quit), key: "q"))
        if let snapshot {
            let footer = NSMenuItem()
            footer.view = VersionFooterView(text: [snapshot.serverVersion.map { "EasyCLIProxyAPI v\($0)" },
                snapshot.coreStatus, snapshot.modelCount.map { "\($0) models" }].compactMap { $0 }.joined(separator: " · "))
            menu.addItem(footer)
        }
        statusItem.menu = menu
    }

    private func updateStatusItem(_ snapshot: ProxySnapshot?) {
        guard let button = statusItem.button else { return }
        let preferences = store.preferences
        let accounts = snapshot.map { sorted($0.credentials) } ?? []
        let perAccount = preferences.meter == .accounts || preferences.meter == .named
        let labels = [(preferences.showFiveHours, "5h"), (preferences.showWeekly, "Weekly")].filter(\.0).map(\.1)
        let accountMeters = accounts.prefix(10).map { account in
            labels.map { label in store.quotas[account.id]?.windows.first { $0.label == label }?.remaining }
        }
        let aggregates = aggregateQuota(accounts)
        let points = preferences.showSparkline ? snapshot.flatMap {
            $0.usage?.tokenSeries(period: $0.period, now: $0.fetchedAt)
        } : nil
        let meterWidth = preferences.showMeter && !labels.isEmpty ? CGFloat(perAccount ? accountMeters.count * 18 : 33) : 0
        let hasChart = points?.isEmpty == false
        let showPercent = preferences.showMeter && preferences.meter == .percent
        let tightest = aggregates.compactMap { $0 }.min()
        let text = showPercent ? tightest.map { "\(Int($0.rounded()))%" } ?? "—" : ""
        let overflow = perAccount && meterWidth > 0 && accounts.count > 10 ? "+\(accounts.count-10)" : ""
        button.toolTip = "CLI Proxy API Status"
        button.setAccessibilityLabel("CLI Proxy API Status")
        guard meterWidth > 0 || hasChart else {
            button.title = ""
            button.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: "CLI Proxy API Status")
            return
        }
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ]
        let textWidth = [text, overflow].filter { !$0.isEmpty }.reduce(CGFloat(0)) {
            $0 + ($1 as NSString).size(withAttributes: textAttributes).width + 4
        }
        let chartWidth: CGFloat = hasChart ? 35 : 0
        let image = NSImage(size: NSSize(width: meterWidth + textWidth + chartWidth, height: 18), flipped: false) { _ in
            func drawBar(_ value: Double?, rect: NSRect) {
                NSColor.labelColor.withAlphaComponent(0.25).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
                guard let value else { return }
                let color = switch preferences.colors {
                case .mono: NSColor.labelColor
                case .warnings: value < 30 ? quotaColor(value) : NSColor.labelColor
                case .full, .usage: quotaColor(value)
                }
                color.setFill()
                let fill = NSRect(x: rect.minX, y: rect.minY, width: rect.width * value / 100, height: rect.height)
                NSBezierPath(roundedRect: fill, xRadius: 2, yRadius: 2).fill()
            }
            if meterWidth > 0 && perAccount {
                for (index, values) in accountMeters.enumerated() {
                    let x = CGFloat(index) * 18
                    let named = preferences.meter == .named
                    if named {
                        let name = String(accounts[index].displayName.prefix(2))
                        (name as NSString).draw(at: NSPoint(x: x, y: 8), withAttributes: textAttributes)
                    }
                    let width = 15 / CGFloat(max(1, values.count))
                    for (column, value) in values.enumerated() {
                        drawBar(value, rect: NSRect(x: x + CGFloat(column) * width, y: named ? 3 : 7, width: width - 0.5, height: 4))
                    }
                }
            } else if meterWidth > 0 {
                for (index, value) in aggregates.enumerated() {
                    drawBar(value, rect: NSRect(x: 0, y: aggregates.count == 1 ? 7 : 11 - 8 * CGFloat(index), width: 31, height: 4))
                }
            }
            let label = text.isEmpty ? overflow : text
            if !label.isEmpty { (label as NSString).draw(at: NSPoint(x: meterWidth + 2, y: 3), withAttributes: textAttributes) }
            if let points, !points.isEmpty {
                let left = meterWidth + textWidth + 2
                let peak = max(1, points.max() ?? 0)
                let step = (chartWidth - 4) / CGFloat(max(1, points.count - 1))
                let graph = NSBezierPath()
                for (index, point) in points.enumerated() {
                    let position = NSPoint(x: left + CGFloat(index) * step, y: 3 + 11 * point / peak)
                    if preferences.chart == .bars {
                        graph.move(to: NSPoint(x: position.x, y: 3))
                        graph.line(to: position)
                    } else if index == 0 { graph.move(to: position) }
                    else { graph.line(to: position) }
                }
                if preferences.chart == .area, let first = points.first {
                    let area = graph.copy() as! NSBezierPath
                    area.line(to: NSPoint(x: left + CGFloat(points.count - 1) * step, y: 3))
                    area.line(to: NSPoint(x: left, y: 3))
                    area.line(to: NSPoint(x: left, y: 3 + 11 * first / peak))
                    area.close()
                    NSColor.labelColor.withAlphaComponent(0.20).setFill()
                    area.fill()
                }
                NSColor.labelColor.setStroke()
                graph.stroke()
            }
            return true
        }
        image.accessibilityDescription = "CLI Proxy API quota and usage"
        button.title = ""
        button.image = image
        button.alphaValue = store.error == nil ? 1 : 0.55
    }

    private func action(_ title: String, _ symbol: String, _ selector: Selector, key: String = "", payload: Any? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.representedObject = payload
        return item
    }

    private func accountMenu(_ account: CredentialSummary) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(action("Account Details", "list.bullet.rectangle", #selector(accountDetails(_:)), payload: account))
        menu.addItem(action("Open Dashboard", "safari", #selector(openDashboard)))
        menu.addItem(action("Copy Account", "doc.on.doc", #selector(copyAccount(_:)), payload: account.displayName))
        if let index = account.authIndex {
            menu.addItem(action("Copy Auth Index", "doc.on.doc", #selector(copyAccount(_:)), payload: index))
        }
        menu.addItem(.separator())
        menu.addItem(action(account.disabled ? "Resume" : "Pause", account.disabled ? "play" : "pause",
                            #selector(toggleAccount(_:)), payload: account))
        menu.addItem(action("Edit Account Note…", "pencil", #selector(editNote(_:)), payload: account))
        menu.addItem(action("Set Routing Priority…", "arrow.up.arrow.down", #selector(editPriority(_:)), payload: account))
        if ["claude", "anthropic", "codex", "openai", "copilot"].contains(account.provider.lowercased()) {
            menu.addItem(action("Sign In Again…", "person.badge.key", #selector(signInAgain(_:)), payload: account))
        }
        return menu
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
        let facts: [String?] = [account.name, usage, quota?.balance, creditExpiry]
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
        mutate(account, path: "/credentials/status", fields: ["disabled": !account.disabled])
    }

    @objc private func editNote(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary,
              let value = prompt("Account Note", detail: account.displayName, value: account.note ?? "") else { return }
        mutate(account, path: "/credentials/fields", fields: ["note": value])
    }

    @objc private func editPriority(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary,
              let value = prompt("Routing Priority", detail: "Higher numbers route first.", value: String(account.priority ?? 0)) else { return }
        guard let priority = Int32(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            showMessage("Invalid priority", "Enter a whole number.")
            return
        }
        mutate(account, path: "/credentials/fields", fields: ["priority": Int(priority)])
    }

    private func mutate(_ account: CredentialSummary, path: String, fields: [String: Any]) {
        Task {
            do { try await store.modifyCredential(account, path: path, fields: fields) }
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
        statusItem.menu?.cancelTracking()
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

    @objc private func signInAgain(_ sender: NSMenuItem) {
        guard let account = sender.representedObject as? CredentialSummary else { return }
        Task {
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
