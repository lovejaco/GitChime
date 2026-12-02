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
                Divider()
                    .opacity(0.6)

                VStack(spacing: 2) {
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
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.16), lineWidth: 1)
        )
    }

    private var headerView: some View {
        HStack(spacing: 6) {
            Button(action: onToggleCollapse) {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)

                    Image(systemName: group.isPrivate ? "lock.fill" : "book.closed")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Text(group.repositoryFullName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text("\(group.notifications.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Button(action: onMarkAllRead) {
                    Image(systemName: "envelope.open")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("이 레포 모두 읽음 처리")

                Button(action: onMarkAllDone) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("이 레포 모두 완료 처리")

                Menu {
                    Button("GitHub에서 열기", action: onOpenRepository)
                    Divider()
                    Button("이 레포 숨기기", action: onHideRepository)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("레포지토리 옵션")
            }
            .opacity(isHeaderHovered ? 1.0 : 0.72)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .onHover { hovering in
            isHeaderHovered = hovering
        }
    }
}
