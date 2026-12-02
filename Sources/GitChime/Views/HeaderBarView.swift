import AppKit
import GitChimeCore
import SwiftUI

struct HeaderBarView: View {
    @ObservedObject var store: NotificationStore
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("GitChime")
                        .font(.system(size: 13, weight: .semibold))
                    Text(statusSubtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    store.togglePause()
                } label: {
                    Image(systemName: store.settings.isPaused ? "play.fill" : "pause.fill")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help(store.settings.isPaused ? "폴링 재개" : "폴링 일시정지")

                Button {
                    Task {
                        await store.refreshNow(forceFullFetch: true)
                    }
                } label: {
                    if store.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(store.isLoading)
                .help("지금 새로고침")

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("설정")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("GitChime 종료")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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
            return "동기화: \(formatter.localizedString(for: lastSyncedAt, relativeTo: Date()))"
        }
        return "대기 중"
    }
}
