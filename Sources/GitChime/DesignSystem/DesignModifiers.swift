import AppKit
import SwiftUI

// MARK: - AppKit Cursor Tracking (Key & Non-Key Popover Safe)

private final class GCCursorTrackingNSView: NSView {
    @MainActor private static var activeStack: [(id: ObjectIdentifier, cursor: NSCursor)] = []

    var cursor: NSCursor = .pointingHand {
        didSet {
            guard oldValue != cursor else { return }
            window?.invalidateCursorRects(for: self)
            let key = ObjectIdentifier(self)
            if let idx = Self.activeStack.firstIndex(where: { $0.id == key }) {
                Self.activeStack[idx].cursor = cursor
                Self.applyTopCursor(in: window)
            }
        }
    }

    private var trackingArea: NSTrackingArea?
    private var lastLayoutBounds: NSRect = .zero
    private weak var observedWindow: NSWindow?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        guard bounds != lastLayoutBounds else { return }
        lastLayoutBounds = bounds
        window?.invalidateCursorRects(for: self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let previous = observedWindow {
            NotificationCenter.default.removeObserver(
                self,
                name: NSWindow.didResignKeyNotification,
                object: previous
            )
            NotificationCenter.default.removeObserver(
                self,
                name: NSWindow.willCloseNotification,
                object: previous
            )
            observedWindow = nil
        }

        if let window {
            observedWindow = window
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowInactive(_:)),
                name: NSWindow.didResignKeyNotification,
                object: window
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowInactive(_:)),
                name: NSWindow.willCloseNotification,
                object: window
            )
            window.invalidateCursorRects(for: self)
        } else {
            leaveCursor(restoreWindow: nil)
        }
    }

    @objc private func handleWindowInactive(_ notification: Notification) {
        leaveCursor(restoreWindow: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [
                .cursorUpdate,
                .mouseEnteredAndExited,
                .mouseMoved,
                .activeAlways,
                .inVisibleRect
            ],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        addCursorRect(bounds, cursor: cursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        enterCursor()
    }

    override func mouseEntered(with event: NSEvent) {
        enterCursor()
    }

    override func mouseMoved(with event: NSEvent) {
        enterCursor()
    }

    override func mouseExited(with event: NSEvent) {
        leaveCursor(restoreWindow: window)
    }

    private func enterCursor() {
        let key = ObjectIdentifier(self)
        if let idx = Self.activeStack.firstIndex(where: { $0.id == key }) {
            Self.activeStack[idx].cursor = cursor
        } else {
            Self.activeStack.append((id: key, cursor: cursor))
        }
        Self.applyTopCursor(in: window)
    }

    private func leaveCursor(restoreWindow: NSWindow?) {
        let key = ObjectIdentifier(self)
        guard let idx = Self.activeStack.firstIndex(where: { $0.id == key }) else { return }
        Self.activeStack.remove(at: idx)
        Self.applyTopCursor(in: restoreWindow)
    }

    @MainActor
    private static func applyTopCursor(in window: NSWindow?) {
        if let target = activeStack.last?.cursor {
            if NSCursor.current != target {
                target.set()
            }
        } else if let window {
            // Let AppKit re-evaluate cursor rects (e.g. I-beam on adjacent text fields) before defaulting.
            window.invalidateCursorRects(for: window.contentView ?? NSView())
            NSCursor.arrow.set()
        }
    }
}

struct GCCursorOverlay: NSViewRepresentable {
    let cursor: NSCursor

    func makeNSView(context: Context) -> NSView {
        let view = GCCursorTrackingNSView()
        view.cursor = cursor
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let trackingView = nsView as? GCCursorTrackingNSView {
            trackingView.cursor = cursor
        }
    }
}

extension View {
    func gcCursor(_ cursor: NSCursor, isEnabled: Bool = true) -> some View {
        overlay {
            if isEnabled {
                GCCursorOverlay(cursor: cursor)
                    .allowsHitTesting(false)
            }
        }
    }

    func gcPointingHandCursor(_ isEnabled: Bool = true) -> some View {
        gcCursor(.pointingHand, isEnabled: isEnabled)
    }
}

// MARK: - Surface Card Modifier

struct GCSurfaceCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(GCColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(GCColor.borderSubtle, lineWidth: 1)
            )
            .shadow(color: GCColor.cardShadow, radius: 2, y: 1)
    }
}

extension View {
    func gcSurfaceCard(cornerRadius: CGFloat = GCRadius.card) -> some View {
        modifier(GCSurfaceCardModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Reusable Design System Components

struct GCCountPill: View {
    let count: Int
    var isEmphasized: Bool = false

    var body: some View {
        Text("\(count)")
            .font(GCTypography.monoCount)
            .monospacedDigit()
            .foregroundStyle(isEmphasized ? GCColor.accentSoftForeground : GCColor.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                Capsule()
                    .fill(isEmphasized ? GCColor.accentSoftBackground : GCColor.subtleFill)
            )
    }
}

struct GCSemanticBadge: View {
    let text: String
    let tone: GCBadgeTone

    var body: some View {
        Text(text)
            .font(GCTypography.badge)
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                Capsule()
                    .fill(tone.background)
            )
    }
}

// MARK: - Fast Custom Tooltip (0.22s delay, edge-safe)

enum GCTooltipPlacement {
    case topTrailing
    case bottomTrailing
    case leading

    var overlayAlignment: Alignment {
        switch self {
        case .topTrailing: return .topTrailing
        case .bottomTrailing: return .bottomTrailing
        case .leading: return .trailing
        }
    }

    var offset: CGSize {
        switch self {
        case .topTrailing: return CGSize(width: 0, height: -26)
        case .bottomTrailing: return CGSize(width: 0, height: 26)
        case .leading: return CGSize(width: -28, height: 0)
        }
    }
}

struct GCFastTooltipModifier: ViewModifier {
    let text: String
    let placement: GCTooltipPlacement
    let delayNanoseconds: UInt64

    @State private var showTooltip = false
    @State private var hoverTask: Task<Void, Never>?

    init(
        text: String,
        placement: GCTooltipPlacement = .bottomTrailing,
        delayMilliseconds: UInt64 = 220
    ) {
        self.text = text
        self.placement = placement
        self.delayNanoseconds = delayMilliseconds * 1_000_000
    }

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                hoverTask?.cancel()
                if hovering {
                    hoverTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: delayNanoseconds)
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            showTooltip = true
                        }
                    }
                } else {
                    withAnimation(.easeIn(duration: 0.08)) {
                        showTooltip = false
                    }
                }
            }
            .onDisappear {
                hoverTask?.cancel()
                hoverTask = nil
                showTooltip = false
            }
            .overlay(alignment: placement.overlayAlignment) {
                if showTooltip && !text.isEmpty {
                    Text(text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(GCColor.tooltipForeground)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                                .fill(GCColor.tooltipBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                                .strokeBorder(GCColor.tooltipBorder, lineWidth: 1)
                        )
                        .shadow(color: GCColor.toastShadow, radius: 5, y: 2)
                        .offset(placement.offset)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .zIndex(showTooltip ? 80 : 0)
    }
}

extension View {
    func gcFastTooltip(
        _ text: String,
        placement: GCTooltipPlacement = .bottomTrailing
    ) -> some View {
        modifier(GCFastTooltipModifier(text: text, placement: placement))
    }
}

struct GCHoverIconButton: View {
    let systemImage: String
    let helpText: String
    var size: CGFloat = GCSize.headerIconButton
    var iconSize: CGFloat = 12
    var isActive: Bool = false
    var isDisabled: Bool = false
    var activeForeground: Color = GCColor.accent
    var activeBackground: Color = GCColor.accentSoftBackground
    var hoverForeground: Color = GCColor.textPrimary
    var hoverBackground: Color = GCColor.subtleFill
    var tooltipPlacement: GCTooltipPlacement = .bottomTrailing
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: isActive ? .semibold : .medium))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: GCRadius.sm + 1, style: .continuous)
                        .fill(backgroundColor)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(helpText)
        .gcPointingHandCursor(!isDisabled)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .gcFastTooltip(helpText, placement: tooltipPlacement)
    }

    private var foregroundColor: Color {
        if isDisabled {
            return GCColor.textTertiary.opacity(0.45)
        }
        if isActive {
            return activeForeground
        }
        return isHovered ? hoverForeground : GCColor.textSecondary
    }

    private var backgroundColor: Color {
        if isDisabled {
            return .clear
        }
        if isActive {
            return activeBackground
        }
        return isHovered ? hoverBackground : .clear
    }
}

struct GCInfoTooltipIcon: View {
    let text: String
    @Binding var isHovered: Bool

    init(text: String, isHovered: Binding<Bool>) {
        self.text = text
        self._isHovered = isHovered
    }

    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(isHovered ? GCColor.accent : GCColor.textTertiary)
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
            .overlay(alignment: .topLeading) {
                if isHovered {
                    Text(text)
                        .font(GCTypography.meta)
                        .foregroundStyle(GCColor.textPrimary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 260, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                                .fill(GCColor.surfaceElevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                                .strokeBorder(GCColor.borderStrong, lineWidth: 1)
                        )
                        .shadow(color: GCColor.toastShadow, radius: 8, y: 3)
                        .offset(x: -6, y: 20)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
    }
}

struct GCSettingsSection<Content: View>: View {
    let title: String
    let infoText: String?
    @ViewBuilder let content: () -> Content

    @State private var isInfoHovered = false

    init(
        title: String,
        infoText: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.infoText = infoText
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GCSpacing.sm) {
            HStack(spacing: GCSpacing.xs) {
                Text(title)
                    .font(GCTypography.groupCaption)
                    .foregroundStyle(GCColor.textSecondary)
                if let infoText {
                    GCInfoTooltipIcon(text: infoText, isHovered: $isInfoHovered)
                }
            }
            .padding(.leading, GCSpacing.xs)
            .zIndex(isInfoHovered ? 20 : 0)

            VStack(spacing: 0) {
                content()
            }
            .gcSurfaceCard(cornerRadius: GCRadius.card - 1)
        }
        .zIndex(isInfoHovered ? 50 : 0)
    }
}

struct GCCompactActionButtonStyle: ButtonStyle {
    enum Role {
        case neutral
        case danger
        case accent
    }

    var role: Role = .neutral

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, role: role)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let role: Role

        var body: some View {
            configuration.label
                .font(GCTypography.control)
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                        .fill(backgroundColor.opacity(configuration.isPressed && isEnabled ? 0.72 : 1.0))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
                .opacity(isEnabled ? 1.0 : 0.45)
                .gcPointingHandCursor(isEnabled)
        }

        private var foregroundColor: Color {
            switch role {
            case .neutral: return GCColor.textPrimary
            case .danger: return GCColor.danger
            case .accent: return .white
            }
        }

        private var backgroundColor: Color {
            switch role {
            case .neutral: return GCColor.subtleFill
            case .danger: return GCColor.dangerSoftBackground
            case .accent: return GCColor.accent
            }
        }

        private var borderColor: Color {
            switch role {
            case .neutral: return GCColor.borderSubtle
            case .danger, .accent: return .clear
            }
        }
    }
}
