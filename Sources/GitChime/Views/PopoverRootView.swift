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
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var mainInboxView: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HeaderBarView(
                    store: store,
                    onOpenSettings: { showingSettings = true }
                )

                Divider()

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
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.pendingToast?.id)
    }

    @ViewBuilder
    private var notificationContent: some View {
        if store.isLoading && store.notifications.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                    .controlSize(.regular)
                Text("알림을 불러오는 중...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.repositoryGroups.isEmpty {
            emptyStateView
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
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
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, store.pendingToast == nil ? 12 : 64)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: store.selectedTab == .mentionsAndReviews ? "checkmark.seal" : "tray")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text(store.selectedTab == .mentionsAndReviews
                 ? "리뷰 요청이나 멘션 알림이 없습니다"
                 : "읽지 않은 알림이 없습니다")
                .font(.headline)
            Text("새 알림이 도착하면 여기에 레포지토리별로 표시됩니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(store.isAuthError ? .red : .orange)
                .font(.caption)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer(minLength: 4)
            if store.isAuthError {
                Button("토큰 설정") {
                    showingSettings = true
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background((store.isAuthError ? Color.red : Color.orange).opacity(0.12))
    }

    private var pausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.secondary)
                .font(.caption)
            Text("자동 폴링이 일시정지되어 있습니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("재개") {
                store.togglePause()
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08))
    }
}
