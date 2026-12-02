import AppKit
import GitChimeCore
import SwiftUI

struct PopoverRootView: View {
    @ObservedObject var store: NotificationStore
    let launchAtLoginService: LaunchAtLoginService

    @State private var showingSettings = false

    var body: some View {
        Group {
            if !store.hasToken {
                OnboardingView(store: store)
            } else if showingSettings {
                SettingsView(
                    store: store,
                    launchAtLoginService: launchAtLoginService,
                    onBack: { showingSettings = false }
                )
            } else {
                mainInboxView
            }
        }
        .background(GCColor.windowBackground)
        .gcResizablePopover(
            width: $store.settings.customPopoverWidth,
            height: $store.settings.customPopoverHeight
        )
    }

    private var mainInboxView: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HeaderBarView(
                    store: store,
                    onOpenSettings: { showingSettings = true }
                )

                FilterTabsView(
                    selectedTab: $store.selectedTab,
                    allCount: store.unreadCount,
                    directCount: store.directAttentionCount
                )

                SubjectFilterBarView(
                    selectedFilter: $store.selectedSubjectFilter,
                    counts: store.subjectFilterCounts
                )

                if let errorMessage = store.errorMessage {
                    errorBanner(message: errorMessage)
                }

                if store.settings.isPaused {
                    pausedBanner
                }

                notificationContent
            }

            if let toast = store.pendingToast {
                UndoToastView(action: toast) {
                    store.undoLatest()
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.bottom, GCSpacing.lg)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.pendingToast?.id)
    }

    @ViewBuilder
    private var notificationContent: some View {
        let groups = store.repositoryGroups
        if store.isLoading && store.notifications.isEmpty {
            VStack(spacing: GCSpacing.md + 2) {
                Spacer()
                ProgressView()
                    .controlSize(.regular)
                Text("알림을 불러오는 중...")
                    .font(GCTypography.body)
                    .foregroundStyle(GCColor.textSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if groups.isEmpty {
            emptyStateView
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: GCSpacing.md + 2) {
                        Color.clear
                            .frame(height: 0)
                            .id("notification-list-top")

                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            RepositoryGroupView(
                                group: group,
                                isCollapsed: store.collapsedRepositories.contains(group.id),
                                isFirstGroup: index == 0,
                                activeFilterRule: store.settings.filterRule(for: group.repositoryFullName),
                                onToggleCollapse: {
                                    store.toggleCollapseRepository(group.id)
                                },
                                onMarkAllRead: {
                                    store.markRepositoryAsRead(group)
                                },
                                onMarkAllDone: {
                                    store.markRepositoryAsDone(group)
                                },
                                onOpenRepository: {
                                    store.openRepository(group.repositoryHtmlUrl)
                                },
                                onToggleMuteRepository: {
                                    store.toggleMuteRepository(group.repositoryFullName)
                                },
                                onSetAllowedSubjectFilters: { filters in
                                    store.setAllowedSubjectFilters(filters, for: group.repositoryFullName)
                                },
                                onToggleAllowedSubjectFilter: { filter in
                                    store.toggleAllowedSubjectFilter(filter, for: group.repositoryFullName)
                                },
                                onOpenNotification: { notification in
                                    store.openNotification(notification)
                                },
                                onReadNotification: { notification in
                                    store.markAsRead(notification)
                                },
                                onDoneNotification: { notification in
                                    store.markAsDone(notification)
                                },
                                onIgnoreNotification: { notification in
                                    store.ignore(notification)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, GCSpacing.lg)
                    .padding(.top, GCSpacing.xs)
                    .padding(.bottom, store.pendingToast == nil ? GCSpacing.lg + 2 : 64)
                }
                .id(store.currentFilterCriteria)
                .onChange(of: store.settings.repositoryFilters) { _ in
                    proxy.scrollTo("notification-list-top", anchor: .top)
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: GCSpacing.md) {
            Spacer()
            Image(systemName: emptyStateSymbolName)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(GCColor.textTertiary)
            Text(emptyStateTitle)
                .font(GCTypography.sectionTitle)
                .foregroundStyle(GCColor.textPrimary)
            Text(emptyStateSubtitle)
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, GCSpacing.xxl)
            if !store.currentFilterCriteria.isDefault {
                Button("필터 초기화") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        store.clearActiveFilters()
                    }
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
                .padding(.top, GCSpacing.xs)
            } else if store.hiddenByRepositoryFiltersCount > 0 {
                Button("필터 설정 열기") {
                    showingSettings = true
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
                .padding(.top, GCSpacing.xs)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateSymbolName: String {
        if let subjectFilter = store.selectedSubjectFilter {
            return subjectFilter.symbolName
        }
        if store.hiddenByRepositoryFiltersCount > 0 && store.currentFilterCriteria.isDefault {
            return "line.3.horizontal.decrease.circle"
        }
        return store.selectedTab == .mentionsAndReviews ? "checkmark.seal" : "tray"
    }

    private var emptyStateTitle: String {
        if let subjectFilter = store.selectedSubjectFilter {
            return "\(subjectFilter.label) 알림이 없습니다"
        }
        if store.currentFilterCriteria.isDefault, store.hiddenByRepositoryFiltersCount > 0 {
            return "레포 필터로 \(store.hiddenByRepositoryFiltersCount)건이 숨겨져 있습니다"
        }
        return store.selectedTab == .mentionsAndReviews
            ? "리뷰 요청이나 멘션 알림이 없습니다"
            : "읽지 않은 알림이 없습니다"
    }

    private var emptyStateSubtitle: String {
        if store.selectedSubjectFilter != nil {
            return "다른 이벤트 타입을 선택하거나 필터를 초기화해 보세요."
        }
        if store.currentFilterCriteria.isDefault, store.hiddenByRepositoryFiltersCount > 0 {
            return "설정의 레포별 이벤트 필터에서 허용 타입이나 표시 범위를 조정할 수 있습니다."
        }
        return "새 알림이 도착하면 여기에 레포지토리별로 표시됩니다."
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: GCSpacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(store.isAuthError ? GCColor.danger : GCColor.warning)
                .font(.system(size: 12))
            Text(message)
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textPrimary)
                .lineLimit(2)
            Spacer(minLength: GCSpacing.xs)
            if store.isAuthError {
                Button("토큰 설정") {
                    showingSettings = true
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .danger))
            }
        }
        .padding(.horizontal, GCSpacing.lg)
        .padding(.vertical, GCSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                .fill(store.isAuthError ? GCColor.dangerSoftBackground : GCColor.warningSoftBackground)
        )
        .padding(.horizontal, GCSpacing.lg)
        .padding(.bottom, GCSpacing.md)
    }

    private var pausedBanner: some View {
        HStack(spacing: GCSpacing.md) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(GCColor.textSecondary)
                .font(.system(size: 12))
            Text("자동 폴링이 일시정지되어 있습니다.")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
            Spacer()
            Button("재개") {
                store.togglePause()
            }
            .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
        }
        .padding(.horizontal, GCSpacing.lg)
        .padding(.vertical, GCSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                .fill(GCColor.subtleFill)
        )
        .padding(.horizontal, GCSpacing.lg)
        .padding(.bottom, GCSpacing.md)
    }
}
