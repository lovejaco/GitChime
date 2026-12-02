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

            if isHovered {
                HStack(spacing: 3) {
                    actionButton(
                        symbol: "envelope.open",
                        helpText: "읽음 처리",
                        action: onRead
                    )
                    actionButton(
                        symbol: "checkmark",
                        helpText: "완료 처리 (인박스에서 제거)",
                        action: onDone
                    )
                    actionButton(
                        symbol: "bell.slash",
                        helpText: "이 스레드 무시 (음소거 + 완료)",
                        action: onIgnore
                    )
                }
                .padding(.top, 1)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, GCSpacing.md)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                .fill(isHovered ? GCColor.hoverFill : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private func actionButton(symbol: String, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GCColor.textSecondary)
                .frame(width: GCSize.actionButton, height: GCSize.actionButton)
                .background(
                    RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                        .fill(GCColor.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: GCRadius.sm, style: .continuous)
                        .strokeBorder(GCColor.borderSubtle, lineWidth: 1)
                )
                .shadow(color: GCColor.cardShadow, radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private var relativeTimestamp: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: notification.updatedAt, relativeTo: Date())
    }
}
