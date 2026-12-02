import GitChimeCore
import SwiftUI

struct RepositoryGroupView: View {
    let group: RepositoryGroup
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void
    let onMarkAllRead: () -> Void
    let onMarkAllDone: () -> Void
    let onOpenRepository: () -> Void
    let onHideRepository: () -> Void
    let onOpenNotification: (GitHubNotification) -> Void
    let onReadNotification: (GitHubNotification) -> Void
    let onDoneNotification: (GitHubNotification) -> Void
    let onIgnoreNotification: (GitHubNotification) -> Void

    @State private var isHeaderHovered = false

    var body: some View {
        VStack(spacing: 0) {
            headerView

            if !isCollapsed {
                Rectangle()
                    .fill(GCColor.borderSubtle)
                    .frame(height: 1)

                VStack(spacing: GCSpacing.xxs) {
                    ForEach(group.notifications) { notification in
                        NotificationRowView(
                            notification: notification,
                            onOpen: { onOpenNotification(notification) },
                            onRead: { onReadNotification(notification) },
                            onDone: { onDoneNotification(notification) },
                            onIgnore: { onIgnoreNotification(notification) }
                        )
                    }
                }
                .padding(GCSpacing.xs)
            }
        }
        .gcSurfaceCard(cornerRadius: GCRadius.card)
    }

    private var headerView: some View {
        HStack(spacing: GCSpacing.sm) {
            Button(action: onToggleCollapse) {
                HStack(spacing: GCSpacing.sm) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GCColor.textTertiary)
                        .frame(width: 12)

                    Image(systemName: group.isPrivate ? "lock.fill" : "book.closed")
                        .font(.system(size: 11))
                        .foregroundStyle(GCColor.textTertiary)

                    Text(group.repositoryFullName)
                        .font(GCTypography.groupHeader)
                        .foregroundStyle(GCColor.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    GCCountPill(count: group.notifications.count)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: GCSpacing.xs)

            HStack(spacing: GCSpacing.xxs) {
                GCHoverIconButton(
                    systemImage: "envelope.open",
                    helpText: "이 레포 모두 읽음 처리",
                    size: GCSize.actionButton - 2,
                    iconSize: 11,
                    action: onMarkAllRead
                )

                GCHoverIconButton(
                    systemImage: "checkmark.circle",
                    helpText: "이 레포 모두 완료 처리",
                    size: GCSize.actionButton - 2,
                    iconSize: 11,
                    action: onMarkAllDone
                )

                Menu {
                    Button("GitHub에서 열기", action: onOpenRepository)
                    Divider()
                    Button("이 레포 숨기기", action: onHideRepository)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GCColor.textSecondary)
                        .frame(width: GCSize.actionButton - 2, height: GCSize.actionButton - 2)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("레포지토리 옵션")
            }
            .opacity(isHeaderHovered ? 1.0 : 0.72)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, GCSpacing.md)
        .onHover { hovering in
            isHeaderHovered = hovering
        }
    }
}
