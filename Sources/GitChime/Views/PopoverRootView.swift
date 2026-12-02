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
        } else if store.repositoryGroups.isEmpty {
            emptyStateView
        } else {
            ScrollView {
                LazyVStack(spacing: GCSpacing.md + 2) {
                    ForEach(store.repositoryGroups) { group in
                        RepositoryGroupView(
                            group: group,
                            isCollapsed: store.collapsedRepositories.contains(group.id),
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
                            onHideRepository: {
                                store.hideRepository(group.repositoryFullName)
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
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: GCSpacing.md) {
            Spacer()
            Image(systemName: store.selectedTab == .mentionsAndReviews ? "checkmark.seal" : "tray")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(GCColor.textTertiary)
            Text(store.selectedTab == .mentionsAndReviews
                 ? "리뷰 요청이나 멘션 알림이 없습니다"
                 : "읽지 않은 알림이 없습니다")
                .font(GCTypography.sectionTitle)
                .foregroundStyle(GCColor.textPrimary)
            Text("새 알림이 도착하면 여기에 레포지토리별로 표시됩니다.")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, GCSpacing.xxl)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
