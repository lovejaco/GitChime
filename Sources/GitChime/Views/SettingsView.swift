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
                    RepositoryFilterSettingsSection(store: store)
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
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gcPointingHandCursor()

            Spacer()

            Text("설정")
                .font(GCTypography.sectionTitle)
                .foregroundStyle(GCColor.textPrimary)

            Spacer()

            Color.clear.frame(width: 54, height: 1)
        }
        .padding(.leading, GCSpacing.md)
        .padding(.trailing, GCSpacing.lg + 2)
        .padding(.vertical, 7)
    }

    private var accountSection: some View {
        GCSettingsSection(
            title: "GitHub 연결",
            infoText: "연결된 계정의 모든 조직·개인 레포 알림을 불러옵니다. 수신할 레포·조직 설정은 GitHub 알림 설정에서 확인해 주세요."
        ) {
            VStack(spacing: 0) {
                HStack(spacing: GCSpacing.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.username.map { "@\($0)" } ?? "GitHub 연결됨")
                            .font(GCTypography.groupHeader)
                            .foregroundStyle(GCColor.textPrimary)
                        Text(accountStatusText)
                            .font(GCTypography.meta)
                            .foregroundStyle(store.isAuthError ? GCColor.danger : GCColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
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

                    VStack(alignment: .leading, spacing: GCSpacing.sm) {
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

                        if let errorMessage = store.errorMessage {
                            Text(errorMessage)
                                .font(GCTypography.meta)
                                .foregroundStyle(GCColor.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button {
                            NSWorkspace.shared.open(GitHubTokenLinks.createTokenURL)
                        } label: {
                            Label("GitHub에서 토큰 발급받기 (notifications, repo)", systemImage: "arrow.up.right.square")
                                .font(GCTypography.meta)
                                .foregroundStyle(GCColor.accent)
                        }
                        .buttonStyle(.plain)
                        .gcPointingHandCursor()
                    }
                    .padding(.horizontal, GCSpacing.lg)
                    .padding(.vertical, GCSpacing.md)
                }
            }
        }
    }

    private var accountStatusText: String {
        if store.isAuthError {
            return "토큰 재설정이 필요합니다"
        }
        switch store.hasRepoScope {
        case true:
            return "PAT · 코멘트 위치 이동 지원 · 키체인 저장"
        case false:
            return "PAT · 비공개 레포 댓글 위치 이동은 repo 권한 필요"
        case nil:
            return "PAT · macOS 키체인 저장"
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
                .gcPointingHandCursor()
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
                        .gcPointingHandCursor()
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 9)

                sectionDivider

                HStack(spacing: GCSpacing.md) {
                    Text("클릭 시 자동 읽음 처리")
                        .font(GCTypography.body)
                        .foregroundStyle(GCColor.textPrimary)
                    Spacer()
                    Toggle("", isOn: $store.settings.markAsReadOnOpen)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .gcPointingHandCursor()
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
                        .gcPointingHandCursor(launchAtLoginService.isAvailable)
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

                sectionDivider

                HStack(spacing: GCSpacing.md) {
                    let resolved = currentDisplayedPopoverSize
                    VStack(alignment: .leading, spacing: 2) {
                        Text("창 크기")
                            .font(GCTypography.body)
                            .foregroundStyle(GCColor.textPrimary)
                        Text(
                            store.settings.hasCustomPopoverSize
                                ? "사용자 지정 (\(Int(resolved.width)) × \(Int(resolved.height))) · 가장자리 드래그로 조절"
                                : "모니터 맞춤 자동 (\(Int(resolved.width)) × \(Int(resolved.height))) · 가장자리 드래그로 조절"
                        )
                        .font(GCTypography.meta)
                        .foregroundStyle(GCColor.textSecondary)
                    }
                    Spacer()
                    if store.settings.hasCustomPopoverSize {
                        Button("자동 크기") {
                            store.resetPopoverSize()
                        }
                        .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
                    }
                }
                .padding(.horizontal, GCSpacing.lg)
                .padding(.vertical, 9)
            }
        }
    }

    private var currentDisplayedPopoverSize: PopoverDimensions {
        let visibleSize = GCScreenMetrics.fallbackVisibleSize()
        return PopoverSizePolicy.resolvedSize(
            customWidth: store.settings.customPopoverWidth,
            customHeight: store.settings.customPopoverHeight,
            visibleScreenWidth: visibleSize.map { Double($0.width) },
            visibleScreenHeight: visibleSize.map { Double($0.height) }
        )
    }

    private var footerBar: some View {
        HStack {
            Text("GitChime v1.0.0")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("앱 종료")
                    .font(GCTypography.control)
                    .foregroundStyle(GCColor.textPrimary)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gcPointingHandCursor()
        }
        .padding(.leading, GCSpacing.lg + 2)
        .padding(.trailing, GCSpacing.lg + 6)
        .padding(.vertical, 7)
    }
}
