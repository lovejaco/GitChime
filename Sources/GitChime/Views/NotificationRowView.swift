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
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: notification.subjectKind.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 18, height: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(notification.subject.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    reasonBadge
                    Text(relativeTimestamp)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isHovered {
                HStack(spacing: 2) {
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
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.accentColor.opacity(0.1) : Color.clear)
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
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private var reasonBadge: some View {
        let isDirect = notification.notificationReason.isDirectAttention
        return Text(notification.notificationReason.displayLabel)
            .font(.system(size: 10, weight: isDirect ? .semibold : .medium))
            .foregroundStyle(isDirect ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                Capsule()
                    .fill(isDirect ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12))
            )
    }

    private var iconColor: Color {
        switch notification.subjectKind {
        case .pullRequest:
            return .indigo
        case .issue:
            return .orange
        case .release:
            return .blue
        case .discussion:
            return .teal
        case .commit:
            return .secondary
        case .checkSuite, .repositoryVulnerabilityAlert:
            return .red
        case .repositoryInvitation:
            return .purple
        case .other:
            return .secondary
        }
    }

    private var relativeTimestamp: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: notification.updatedAt, relativeTo: Date())
    }
}
