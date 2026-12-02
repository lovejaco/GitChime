import AppKit
import GitChimeCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: NotificationStore
    @State private var tokenInput = ""

    private let tokenCreateURL = URL(
        string: "https://github.com/settings/tokens/new?scopes=notifications&description=GitChime"
    )!

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("GitChime 종료")
            }

            Spacer(minLength: 4)

            Image(systemName: "bell.badge.fill")
                .font(.system(size: 36))
                .foregroundStyle(.tint)

            VStack(spacing: 6) {
                Text("GitChime 시작하기")
                    .font(.title3.weight(.semibold))
                Text("GitHub 알림을 메뉴바에서 가볍게 확인하고 정리하려면\n`notifications` 권한만 가진 Personal Access Token이 필요합니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }

            Button {
                NSWorkspace.shared.open(tokenCreateURL)
            } label: {
                Label("GitHub에서 토큰 발급받기", systemImage: "arrow.up.right.square")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            VStack(alignment: .leading, spacing: 6) {
                SecureField("ghp_... 토큰 붙여넣기", text: $tokenInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submitToken)

                if let errorMessage = store.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: submitToken) {
                HStack(spacing: 6) {
                    if store.isValidatingToken {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(store.isValidatingToken ? "토큰 확인 중..." : "연결하기")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isValidatingToken)

            Text("토큰은 macOS 키체인에 안전하게 저장됩니다.")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            Spacer(minLength: 8)
        }
        .padding(20)
    }

    private func submitToken() {
        Task {
            let success = await store.saveToken(tokenInput)
            if success {
                tokenInput = ""
            }
        }
    }
}
