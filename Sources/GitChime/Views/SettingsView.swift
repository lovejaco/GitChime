import AppKit
import GitChimeCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: NotificationStore
    let launchAtLoginService: LaunchAtLoginService
    let onBack: () -> Void

    @State private var newTokenInput = ""
    @State private var showTokenEditor = false
    @State private var launchAtLoginEnabled = false
    @State private var launchAtLoginError: String?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            sectionDivider

            ScrollView {
                VStack(alignment: .leading, spacing: GCSpacing.lg) {
                    accountSection
                    pollingSection
                    systemSection
                    hiddenReposSection
                }
                .padding(GCSpacing.lg)
            }

            sectionDivider
            footerBar
        }
        .background(GCColor.windowBackground)
        .onAppear {
            launchAtLoginEnabled = launchAtLoginService.isEnabled
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(GCColor.borderSubtle)
            .frame(height: 1)
    }

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text("뒤로")
                        .font(GCTypography.rowTitle)
                }
                .foregroundStyle(GCColor.accent)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("설정")
                .font(GCTypography.sectionTitle)
                .foregroundStyle(GCColor.textPrimary)

            Spacer()

            Color.clear.frame(width: 42, height: 1)
        }
        .padding(.horizontal, GCSpacing.lg + 2)
        .padding(.vertical, 11)
    }

    private var accountSection: some View {
        GCSettingsSection(title: "GitHub 연결") {
            VStack(spacing: 0) {
                HStack(spacing: GCSpacing.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.username.map { "@\($0)" } ?? "GitHub 연결됨")
                            .font(GCTypography.groupHeader)
                            .foregroundStyle(GCColor.textPrimary)
                        Text(store.isAuthError ? "토큰 재설정이 필요합니다" : "PAT · macOS 키체인 저장")
                            .font(GCTypography.meta)
                            .foregroundStyle(store.isAuthError ? GCColor.danger : GCColor.textSecondary)
                    }

                    Spacer()

                    HStack(spacing: GCSpacing.sm - 1) {
                        Button(showTokenEditor ? "취소" : "토큰 변경") {
                            showTokenEditor.toggle()
                            newTokenInput = ""
                        }
                        .buttonStyle(GCCompactActionButtonStyle(role: .neutral))

                        Button("로그아웃") {
                            store.signOut()
                        }
                        .buttonStyle(GCCompactActionButtonStyle(role: .danger))
                    }
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 10)

                if showTokenEditor {
                    sectionDivider

                    HStack(spacing: GCSpacing.sm) {
                        SecureField("새 PAT 입력", text: $newTokenInput)
                            .textFieldStyle(.roundedBorder)
                            .font(GCTypography.body)
                        Button("저장") {
                            Task {
                                if await store.saveToken(newTokenInput) {
                                    newTokenInput = ""
                                    showTokenEditor = false
                                }
                            }
                        }
                        .buttonStyle(GCCompactActionButtonStyle(role: .accent))
                        .disabled(newTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isValidatingToken)
                    }
                    .padding(.horizontal, GCSpacing.lg)
                    .padding(.vertical, GCSpacing.md)
                }
            }
        }
    }

    private var pollingSection: some View {
        GCSettingsSection(title: "동기화") {
            HStack(spacing: GCSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("폴링 주기")
                        .font(GCTypography.rowTitle)
                        .foregroundStyle(GCColor.textPrimary)

                    if let serverInterval = store.serverPollInterval,
                       serverInterval > store.settings.pollingInterval.rawValue {
                        Text("서버 권장 하한(\(serverInterval)초) 적용 중")
                            .font(GCTypography.meta)
                            .foregroundStyle(GCColor.textSecondary)
                    } else {
                        Text("변경 없으면 304로 Rate Limit 미소모")
                            .font(GCTypography.meta)
                            .foregroundStyle(GCColor.textSecondary)
                    }
                }

                Spacer(minLength: GCSpacing.sm)

                pollingSegmentedControl
            }
            .padding(.horizontal, GCSpacing.lg)
            .padding(.vertical, 10)
        }
    }

    private var pollingSegmentedControl: some View {
        HStack(spacing: GCSpacing.xxs) {
            ForEach(PollingIntervalOption.allCases) { option in
                let isSelected = store.settings.pollingInterval == option
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        store.settings.pollingInterval = option
                    }
                } label: {
                    Text(option.label)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? GCColor.textPrimary : GCColor.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: GCRadius.sm - 1, style: .continuous)
                                .fill(isSelected ? GCColor.segmentedActive : Color.clear)
                                .shadow(
                                    color: isSelected ? GCColor.segmentedShadow : Color.clear,
                                    radius: isSelected ? 1.5 : 0,
                                    y: isSelected ? 1 : 0
                                )
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.sm + 1, style: .continuous)
                .fill(GCColor.segmentedTrack)
        )
    }

    private var systemSection: some View {
        GCSettingsSection(title: "시스템 연동") {
            VStack(spacing: 0) {
                HStack(spacing: GCSpacing.md) {
                    Text("새 알림 macOS 배너 표시 (무음)")
                        .font(GCTypography.body)
                        .foregroundStyle(GCColor.textPrimary)
                    Spacer()
                    Toggle("", isOn: $store.settings.systemNotificationsEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 9)

                sectionDivider

                VStack(alignment: .leading, spacing: GCSpacing.xs) {
                    HStack(spacing: GCSpacing.md) {
                        Text("로그인 시 자동 실행")
                            .font(GCTypography.body)
                            .foregroundStyle(launchAtLoginService.isAvailable ? GCColor.textPrimary : GCColor.textSecondary)
                        Spacer()
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { launchAtLoginEnabled },
                                set: { newValue in
                                    do {
                                        try launchAtLoginService.setEnabled(newValue)
                                        launchAtLoginEnabled = launchAtLoginService.isEnabled
                                        launchAtLoginError = nil
                                    } catch {
                                        launchAtLoginError = error.localizedDescription
                                    }
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!launchAtLoginService.isAvailable)
                    }

                    if !launchAtLoginService.isAvailable {
                        Text(".app 번들로 실행할 때만 로그인 자동 실행을 설정할 수 있습니다.")
                            .font(GCTypography.meta)
                            .foregroundStyle(GCColor.textTertiary)
                    } else if let launchAtLoginError {
                        Text(launchAtLoginError)
                            .font(GCTypography.meta)
                            .foregroundStyle(GCColor.danger)
                    }
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 9)
            }
        }
    }

    private var hiddenReposSection: some View {
        GCSettingsSection(title: "숨긴 레포지토리") {
            if store.settings.hiddenRepositories.isEmpty {
                HStack {
                    Text("숨긴 레포지토리가 없습니다.")
                        .font(GCTypography.meta)
                        .foregroundStyle(GCColor.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.settings.hiddenRepositories.enumerated()), id: \.element) { index, repo in
                        if index > 0 {
                            sectionDivider
                        }
                        HStack(spacing: GCSpacing.md) {
                            Text(repo)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(GCColor.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("숨김 해제") {
                                store.unhideRepository(repo)
                            }
                            .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
                        }
                        .padding(.horizontal, GCSpacing.lg)
                        .padding(.vertical, GCSpacing.md)
                    }
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Text("GitChime v1.0.0")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
            Spacer()
            Button("GitChime 종료") {
                NSApplication.shared.terminate(nil)
            }
            .font(GCTypography.control)
            .foregroundStyle(GCColor.danger)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, GCSpacing.lg + 2)
        .padding(.vertical, 9)
    }
}
