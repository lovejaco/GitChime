import AppKit
import GitChimeCore
import SwiftUI

struct HeaderBarView: View {
    @ObservedObject var store: NotificationStore
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: GCSpacing.md) {
            HStack(spacing: 9) {
                appIconBadge
                VStack(alignment: .leading, spacing: 1) {
                    Text("GitChime")
                        .font(GCTypography.appTitle)
                        .foregroundStyle(GCColor.textPrimary)
                    Text(statusSubtitle)
                        .font(GCTypography.meta)
                        .foregroundStyle(GCColor.textSecondary)
                }
            }

            Spacer()

            HStack(spacing: 3) {
                GCHoverIconButton(
                    systemImage: store.settings.isPaused ? "play.fill" : "pause.fill",
                    helpText: store.settings.isPaused ? "동기화 재개" : "동기화 일시정지",
                    isActive: store.settings.isPaused,
                    activeForeground: GCColor.warning,
                    activeBackground: GCColor.warningSoftBackground,
                    hoverForeground: GCColor.textPrimary,
                    hoverBackground: GCColor.subtleFill,
                    tooltipPlacement: .bottomTrailing
                ) {
                    store.togglePause()
                }

                if store.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: GCSize.headerIconButton, height: GCSize.headerIconButton)
                } else {
                    GCHoverIconButton(
                        systemImage: "arrow.clockwise",
                        helpText: "새로고침",
                        hoverForeground: GCColor.accent,
                        hoverBackground: GCColor.accentSoftBackground,
                        tooltipPlacement: .bottomTrailing
                    ) {
                        Task {
                            await store.refreshNow(forceFullFetch: true)
                        }
                    }
                }

                GCHoverIconButton(
                    systemImage: "gearshape",
                    helpText: "설정",
                    tooltipPlacement: .bottomTrailing,
                    action: onOpenSettings
                )

                GCHoverIconButton(
                    systemImage: "power",
                    helpText: "종료",
                    hoverForeground: GCColor.danger,
                    hoverBackground: GCColor.dangerSoftBackground,
                    tooltipPlacement: .bottomTrailing
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding(.horizontal, GCSpacing.lg + 2)
        .padding(.top, GCSpacing.lg)
        .padding(.bottom, 10)
        .zIndex(30)
    }

    private var appIconBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: GCRadius.md, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [GCColor.accentGradientTop, GCColor.accentGradientBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: GCColor.accent.opacity(0.28), radius: 4, y: 2)

            Image(systemName: "bell.badge.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: GCSize.appBadgeIcon, height: GCSize.appBadgeIcon)
    }

    private var statusSubtitle: String {
        if store.settings.isPaused {
            return "일시정지됨"
        }
        if store.isLoading {
            return "동기화 중..."
        }
        if let lastSyncedAt = store.lastSyncedAt {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = Locale(identifier: "ko_KR")
            formatter.unitsStyle = .abbreviated
            return "동기화 · \(formatter.localizedString(for: lastSyncedAt, relativeTo: Date()))"
        }
        return "대기 중"
    }
}
