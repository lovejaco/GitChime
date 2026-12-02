import GitChimeCore
import SwiftUI

struct NotificationRowView: View {
    let notification: GitHubNotification
    let onOpen: () -> Void
    let onRead: () -> Void
    let onDone: () -> Void
    let onIgnore: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: GCSpacing.md) {
            Image(systemName: notification.subjectKind.symbolName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(notification.subjectKind.semanticColor)
                .frame(width: 18, height: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: GCSpacing.xs) {
                Text(notification.subject.title)
                    .font(GCTypography.rowTitle)
                    .foregroundStyle(GCColor.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: GCSpacing.sm) {
                    GCSemanticBadge(
                        text: notification.notificationReason.displayLabel,
                        tone: notification.notificationReason.badgeTone
                    )
                    Text(relativeTimestamp)
                        .font(GCTypography.meta)
                        .foregroundStyle(GCColor.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, GCSpacing.md)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                .fill(isHovered ? GCColor.rowHoverOpaque : Color.clear)
        )
        .overlay(alignment: .trailing) {
            floatingActionTray
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .gcPointingHandCursor()
        .zIndex(isHovered ? 20 : 0)
    }

    private var floatingActionTray: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [
                    GCColor.rowHoverOpaque.opacity(0),
                    GCColor.rowHoverOpaque.opacity(0.92),
                    GCColor.rowHoverOpaque
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 28)
            .allowsHitTesting(false)

            HStack(spacing: 2) {
                GCHoverIconButton(
                    systemImage: "checkmark",
                    helpText: "읽음",
                    size: GCSize.actionButton,
                    iconSize: 11,
                    hoverForeground: GCColor.accent,
                    hoverBackground: GCColor.accentSoftBackground,
                    tooltipPlacement: .topTrailing,
                    action: onRead
                )
                GCHoverIconButton(
                    systemImage: "tray.and.arrow.down",
                    helpText: "보관",
                    size: GCSize.actionButton,
                    iconSize: 11,
                    hoverForeground: GCColor.prOpen,
                    hoverBackground: GCColor.prOpenSoftBackground,
                    tooltipPlacement: .topTrailing,
                    action: onDone
                )
                GCHoverIconButton(
                    systemImage: "bell.slash",
                    helpText: "스레드 음소거",
                    size: GCSize.actionButton,
                    iconSize: 11,
                    hoverForeground: GCColor.danger,
                    hoverBackground: GCColor.dangerSoftBackground,
                    tooltipPlacement: .topTrailing,
                    action: onIgnore
                )
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                    .fill(GCColor.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                    .strokeBorder(GCColor.borderStrong, lineWidth: 1)
            )
            .shadow(color: GCColor.segmentedShadow, radius: 4, y: 1.5)
            .padding(.trailing, GCSpacing.sm)
            .background(
                RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                    .fill(GCColor.rowHoverOpaque)
            )
        }
        .frame(maxHeight: .infinity)
    }

    private var relativeTimestamp: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: notification.updatedAt, relativeTo: Date())
    }
}
