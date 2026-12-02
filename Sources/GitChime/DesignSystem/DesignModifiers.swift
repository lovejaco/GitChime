import SwiftUI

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

struct GCHoverIconButton: View {
    let systemImage: String
    let helpText: String
    var size: CGFloat = GCSize.headerIconButton
    var iconSize: CGFloat = 12
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: GCRadius.sm + 1, style: .continuous)
                        .fill(backgroundColor)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(helpText)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var foregroundColor: Color {
        if isDisabled {
            return GCColor.textTertiary
        }
        return (isActive || isHovered) ? GCColor.textPrimary : GCColor.textSecondary
    }

    private var backgroundColor: Color {
        if isActive || (isHovered && !isDisabled) {
            return GCColor.subtleFill
        }
        return .clear
    }
}

struct GCSettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: GCSpacing.sm) {
            Text(title)
                .font(GCTypography.groupCaption)
                .foregroundStyle(GCColor.textSecondary)
                .padding(.leading, GCSpacing.xs)

            VStack(spacing: 0) {
                content()
            }
            .gcSurfaceCard(cornerRadius: GCRadius.card - 1)
        }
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
        configuration.label
            .font(GCTypography.control)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                    .fill(backgroundColor.opacity(configuration.isPressed ? 0.72 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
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
