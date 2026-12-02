import AppKit
import GitChimeCore
import SwiftUI

// MARK: - Dynamic Color Helper

private extension Color {
    static func gcDynamic(
        light: NSColor,
        dark: NSColor
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }

    static func gcHex(
        light lightHex: UInt32,
        lightAlpha: CGFloat = 1.0,
        dark darkHex: UInt32,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        gcDynamic(
            light: NSColor.gcFromHex(lightHex, alpha: lightAlpha),
            dark: NSColor.gcFromHex(darkHex, alpha: darkAlpha)
        )
    }
}

private extension NSColor {
    static func gcFromHex(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - Color Tokens (macOS Native + GitHub Primer Hybrid)

enum GCColor {
    // Surfaces
    static let windowBackground = Color.gcHex(light: 0xF3F4F6, dark: 0x1E1F22)
    static let surface = Color.gcHex(light: 0xFFFFFF, dark: 0x282A2F)
    static let surfaceElevated = Color.gcHex(light: 0xFFFFFF, dark: 0x32353C)
    static let subtleFill = Color.gcHex(light: 0x000000, lightAlpha: 0.045, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// Opaque equivalent of `surface` + subtle blue hover tint for seamless floating-action fade scrims.
    static let rowHoverOpaque = Color.gcHex(light: 0xEFF5FD, dark: 0x2E3948)
    static let segmentedTrack = Color.gcHex(light: 0x000000, lightAlpha: 0.065, dark: 0xFFFFFF, darkAlpha: 0.08)
    static let segmentedActive = Color.gcHex(light: 0xFFFFFF, dark: 0x3A3D45)

    // Borders
    static let borderSubtle = Color.gcHex(light: 0x000000, lightAlpha: 0.08, dark: 0xFFFFFF, darkAlpha: 0.09)
    static let borderStrong = Color.gcHex(light: 0x000000, lightAlpha: 0.14, dark: 0xFFFFFF, darkAlpha: 0.15)

    // Typography
    static let textPrimary = Color.gcHex(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let textSecondary = Color.gcHex(light: 0x6E6E73, dark: 0xA1A1A6)
    static let textTertiary = Color.gcHex(light: 0x8E8E93, dark: 0x7C7C82)

    // Accent / Brand
    static let accent = Color.gcHex(light: 0x007AFF, dark: 0x0A84FF)
    static let accentGradientTop = Color.gcHex(light: 0x2D8CFF, dark: 0x2E96FF)
    static let accentGradientBottom = Color.gcHex(light: 0x0066E5, dark: 0x0068E8)
    static let accentSoftBackground = Color.gcHex(light: 0x007AFF, lightAlpha: 0.12, dark: 0x0A84FF, darkAlpha: 0.22)
    static let accentSoftForeground = Color.gcHex(light: 0x0066D6, dark: 0x64B5FF)

    // GitHub Primer Semantic Status
    static let prOpen = Color.gcHex(light: 0x1A7F37, dark: 0x3FB950)
    static let prOpenSoftBackground = Color.gcHex(light: 0x1A7F37, lightAlpha: 0.12, dark: 0x3FB950, darkAlpha: 0.18)
    static let issue = Color.gcHex(light: 0x8250DF, dark: 0xA371F7)
    static let release = Color.gcHex(light: 0x0969DA, dark: 0x58A6FF)
    static let discussion = Color.gcHex(light: 0x0E8A78, dark: 0x2DD4BF)
    static let invitation = Color.gcHex(light: 0x8250DF, dark: 0xA371F7)
    static let danger = Color.gcHex(light: 0xCF222E, dark: 0xF85149)
    static let dangerSoftBackground = Color.gcHex(light: 0xCF222E, lightAlpha: 0.11, dark: 0xF85149, darkAlpha: 0.18)
    static let warning = Color.gcHex(light: 0xBF8700, dark: 0xD29922)
    static let warningSoftBackground = Color.gcHex(light: 0xBF8700, lightAlpha: 0.12, dark: 0xD29922, darkAlpha: 0.18)

    // Shadows & Tooltips
    static let cardShadow = Color.gcHex(light: 0x000000, lightAlpha: 0.04, dark: 0x000000, darkAlpha: 0.22)
    static let segmentedShadow = Color.gcHex(light: 0x000000, lightAlpha: 0.10, dark: 0x000000, darkAlpha: 0.32)
    static let toastShadow = Color.gcHex(light: 0x000000, lightAlpha: 0.16, dark: 0x000000, darkAlpha: 0.45)
    static let tooltipBackground = Color.gcHex(light: 0x1F2328, dark: 0x3A3D45)
    static let tooltipForeground = Color.gcHex(light: 0xFFFFFF, dark: 0xF5F5F7)
    static let tooltipBorder = Color.gcHex(light: 0xFFFFFF, lightAlpha: 0.10, dark: 0xFFFFFF, darkAlpha: 0.16)
}

// MARK: - Badge Semantic Tones

enum GCBadgeTone {
    case review
    case mention
    case assign
    case neutral
    case danger
    case warning

    var foreground: Color {
        switch self {
        case .review:
            return Color.gcHex(light: 0x6639BA, dark: 0xD2A8FF)
        case .mention:
            return Color.gcHex(light: 0x0969DA, dark: 0x79C0FF)
        case .assign:
            return Color.gcHex(light: 0x1A7F37, dark: 0x56D364)
        case .neutral:
            return Color.gcHex(light: 0x59636E, dark: 0xB1BAC4)
        case .danger:
            return Color.gcHex(light: 0xCF222E, dark: 0xFFA198)
        case .warning:
            return Color.gcHex(light: 0x9A6700, dark: 0xE3B341)
        }
    }

    var background: Color {
        switch self {
        case .review:
            return Color.gcHex(light: 0x8250DF, lightAlpha: 0.12, dark: 0xA371F7, darkAlpha: 0.18)
        case .mention:
            return Color.gcHex(light: 0x0969DA, lightAlpha: 0.11, dark: 0x388BFD, darkAlpha: 0.18)
        case .assign:
            return Color.gcHex(light: 0x1A7F37, lightAlpha: 0.11, dark: 0x3FB950, darkAlpha: 0.18)
        case .neutral:
            return Color.gcHex(light: 0x59636E, lightAlpha: 0.10, dark: 0x8B949E, darkAlpha: 0.18)
        case .danger:
            return Color.gcHex(light: 0xCF222E, lightAlpha: 0.11, dark: 0xF85149, darkAlpha: 0.18)
        case .warning:
            return Color.gcHex(light: 0xBF8700, lightAlpha: 0.12, dark: 0xD29922, darkAlpha: 0.18)
        }
    }
}

// MARK: - Spacing, Radius, Typography & Sizing

enum GCSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20
}

enum GCRadius {
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let segmented: CGFloat = 9
    static let card: CGFloat = 11
}

enum GCTypography {
    static let appTitle = Font.system(size: 13.5, weight: .bold)
    static let sectionTitle = Font.system(size: 13, weight: .bold)
    static let groupHeader = Font.system(size: 12, weight: .semibold)
    static let groupCaption = Font.system(size: 11, weight: .semibold)
    static let rowTitle = Font.system(size: 12, weight: .medium)
    static let body = Font.system(size: 12, weight: .regular)
    static let control = Font.system(size: 11.5, weight: .medium)
    static let controlStrong = Font.system(size: 11.5, weight: .semibold)
    static let meta = Font.system(size: 10.5, weight: .regular)
    static let badge = Font.system(size: 10, weight: .semibold)
    static let monoCount = Font.system(size: 10, weight: .semibold, design: .monospaced)
}

enum GCSize {
    static let appBadgeIcon: CGFloat = 28
    static let headerIconButton: CGFloat = 26
    static let actionButton: CGFloat = 24
    static let segmentedHeight: CGFloat = 26
}

// MARK: - Domain Token Mappings

extension NotificationReason {
    var badgeTone: GCBadgeTone {
        switch self {
        case .reviewRequested:
            return .review
        case .mention, .teamMention:
            return .mention
        case .assign:
            return .assign
        case .ciActivity, .securityAlert:
            return .danger
        case .invitation:
            return .warning
        case .author, .comment, .stateChange, .subscribed, .other:
            return .neutral
        }
    }
}

extension SubjectKind {
    var semanticColor: Color {
        switch self {
        case .pullRequest:
            return GCColor.prOpen
        case .issue:
            return GCColor.issue
        case .release:
            return GCColor.release
        case .discussion:
            return GCColor.discussion
        case .commit:
            return GCColor.textSecondary
        case .checkSuite, .repositoryVulnerabilityAlert:
            return GCColor.danger
        case .repositoryInvitation:
            return GCColor.invitation
        case .other:
            return GCColor.textSecondary
        }
    }
}
