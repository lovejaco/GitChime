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
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    accountSection
                    Divider()
                    pollingSection
                    Divider()
                    systemSection
                    Divider()
                    hiddenReposSection
                }
                .padding(14)
            }

            Divider()
            footerBar
        }
        .onAppear {
            launchAtLoginEnabled = launchAtLoginService.isEnabled
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text("뒤로")
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(.borderless)

            Spacer()

            Text("설정")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            // Balance spacing
            Color.clear.frame(width: 40, height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GitHub 연결")
                .font(.system(size: 12, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.username.map { "@\($0)" } ?? "GitHub 연결됨")
                        .font(.system(size: 12, weight: .medium))
                    Text(store.isAuthError ? "토큰 재설정이 필요합니다" : "PAT (macOS 키체인 저장)")
                        .font(.caption)
                        .foregroundStyle(store.isAuthError ? .red : .secondary)
                }

                Spacer()

                Button(showTokenEditor ? "취소" : "토큰 변경") {
                    showTokenEditor.toggle()
                    newTokenInput = ""
                }
                .controlSize(.small)

                Button("로그아웃", role: .destructive) {
                    store.signOut()
                }
                .controlSize(.small)
            }

            if showTokenEditor {
                HStack(spacing: 6) {
                    SecureField("새 PAT 입력", text: $newTokenInput)
                        .textFieldStyle(.roundedBorder)
                    Button("저장") {
                        Task {
                            if await store.saveToken(newTokenInput) {
                                newTokenInput = ""
                                showTokenEditor = false
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(newTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isValidatingToken)
                }
            }
        }
    }

    private var pollingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("폴링 주기")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker("폴링 주기", selection: $store.settings.pollingInterval) {
                    ForEach(PollingIntervalOption.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            if let serverInterval = store.serverPollInterval,
               serverInterval > store.settings.pollingInterval.rawValue {
                Text("GitHub 서버 권장 하한선(\(serverInterval)초)에 맞춰 자동으로 \(serverInterval)초 간격으로 동작합니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("변경이 없으면 304 응답으로 API Rate Limit을 소모하지 않습니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("시스템 연동")
                .font(.system(size: 12, weight: .semibold))

            Toggle("새 알림 도착 시 macOS 배너 표시 (무음)", isOn: $store.settings.systemNotificationsEnabled)
                .font(.system(size: 12))

            VStack(alignment: .leading, spacing: 4) {
                Toggle(
                    "로그인 시 자동 실행",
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
                .font(.system(size: 12))
                .disabled(!launchAtLoginService.isAvailable)

                if !launchAtLoginService.isAvailable {
                    Text(".app 번들로 실행할 때만 로그인 자동 실행을 설정할 수 있습니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var hiddenReposSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("숨긴 레포지토리")
                .font(.system(size: 12, weight: .semibold))

            if store.settings.hiddenRepositories.isEmpty {
                Text("숨긴 레포지토리가 없습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.settings.hiddenRepositories, id: \.self) { repo in
                        HStack {
                            Text(repo)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("숨김 해제") {
                                store.unhideRepository(repo)
                            }
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Text("GitChime v1.0.0")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Button("GitChime 종료") {
                NSApplication.shared.terminate(nil)
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
