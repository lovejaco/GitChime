import GitChimeCore
import SwiftUI

struct RepositoryGroupView: View {
    let group: RepositoryGroup
    let isCollapsed: Bool
    let isFirstGroup: Bool
    let activeFilterRule: RepositoryFilterRule?
    let onToggleCollapse: () -> Void
    let onMarkAllRead: () -> Void
    let onMarkAllDone: () -> Void
    let onOpenRepository: () -> Void
    let onToggleMuteRepository: () -> Void
    let onSetAllowedSubjectFilters: (Set<NotificationSubjectFilter>?) -> Void
    let onToggleAllowedSubjectFilter: (NotificationSubjectFilter) -> Void
    let onOpenNotification: (GitHubNotification) -> Void
    let onReadNotification: (GitHubNotification) -> Void
    let onDoneNotification: (GitHubNotification) -> Void
    let onIgnoreNotification: (GitHubNotification) -> Void

    @State private var isHeaderHovered = false

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .zIndex(10)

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
        .zIndex(isHeaderHovered ? 25 : 0)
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
                        .foregroundStyle(group.isMuted ? GCColor.textSecondary : GCColor.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    GCCountPill(count: group.notifications.count)

                    if group.isMuted {
                        GCSemanticBadge(text: "알림 중지", tone: .warning)
                    }

                    if let activeFilterRule, !activeFilterRule.isDefault {
                        GCSemanticBadge(text: activeFilterRule.summaryLabel, tone: .mention)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gcPointingHandCursor()

            Spacer(minLength: GCSpacing.xs)

            HStack(spacing: GCSpacing.xs) {
                let itemCount = group.notifications.count
                let headerTooltipPlacement: GCTooltipPlacement = isFirstGroup ? .leading : .topTrailing

                GCHoverIconButton(
                    systemImage: group.isMuted ? "bell.slash.fill" : "bell.fill",
                    helpText: group.isMuted ? "알림 켜기" : "알림 끄기",
                    size: GCSize.actionButton - 2,
                    iconSize: 11,
                    isActive: true,
                    activeForeground: group.isMuted ? GCColor.warning : GCColor.accent,
                    activeBackground: group.isMuted ? GCColor.warningSoftBackground : GCColor.accentSoftBackground,
                    tooltipPlacement: headerTooltipPlacement,
                    action: onToggleMuteRepository
                )

                GCHoverIconButton(
                    systemImage: "checkmark",
                    helpText: "모두 읽음 (\(itemCount))",
                    size: GCSize.actionButton - 2,
                    iconSize: 11,
                    hoverForeground: GCColor.accent,
                    hoverBackground: GCColor.accentSoftBackground,
                    tooltipPlacement: headerTooltipPlacement,
                    action: onMarkAllRead
                )

                GCHoverIconButton(
                    systemImage: "tray.and.arrow.down",
                    helpText: "모두 보관 (\(itemCount))",
                    size: GCSize.actionButton - 2,
                    iconSize: 11,
                    hoverForeground: GCColor.prOpen,
                    hoverBackground: GCColor.prOpenSoftBackground,
                    tooltipPlacement: headerTooltipPlacement,
                    action: onMarkAllDone
                )

                Menu {
                    Menu("표시할 이벤트 타입") {
                        Button {
                            onSetAllowedSubjectFilters(nil)
                        } label: {
                            menuChoiceLabel("모든 타입", isSelected: activeFilterRule?.isDefault ?? true)
                        }

                        Button {
                            onSetAllowedSubjectFilters([.pullRequest])
                        } label: {
                            menuChoiceLabel(
                                "PR만 보기",
                                isSelected: activeFilterRule?.allowedSubjectFilters == [.pullRequest]
                            )
                        }

                        Button {
                            onSetAllowedSubjectFilters([.pullRequest, .issue])
                        } label: {
                            menuChoiceLabel(
                                "PR · Issue만 보기",
                                isSelected: activeFilterRule?.allowedSubjectFilters == [.pullRequest, .issue]
                            )
                        }

                        Divider()

                        ForEach(NotificationSubjectFilter.repositoryFilterCases) { filter in
                            Button {
                                onToggleAllowedSubjectFilter(filter)
                            } label: {
                                menuChoiceLabel(
                                    filter.label,
                                    isSelected: activeFilterRule?.allows(filter) ?? true
                                )
                            }
                        }
                    }

                    Divider()
                    Button("GitHub에서 열기", action: onOpenRepository)
                    Divider()
                    Button(
                        group.isMuted ? "알림 켜기" : "알림 끄기",
                        action: onToggleMuteRepository
                    )
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GCColor.textSecondary)
                        .frame(width: GCSize.actionButton - 2, height: GCSize.actionButton - 2)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .gcPointingHandCursor()
                .gcFastTooltip("레포 옵션", placement: headerTooltipPlacement)
            }
            .opacity((isHeaderHovered || group.isMuted) ? 1.0 : 0.88)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, GCSpacing.md)
        .onHover { hovering in
            isHeaderHovered = hovering
        }
    }

    @ViewBuilder
    private func menuChoiceLabel(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}
