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
        VStack(spacing: GCSpacing.xl) {
            HStack {
                Spacer()
                GCHoverIconButton(
                    systemImage: "power",
                    helpText: "GitChime 종료"
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }

            Spacer(minLength: GCSpacing.xs)

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [GCColor.accentGradientTop, GCColor.accentGradientBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: GCColor.accent.opacity(0.32), radius: 8, y: 4)

                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 52, height: 52)

            VStack(spacing: GCSpacing.sm) {
                Text("GitChime 시작하기")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(GCColor.textPrimary)
                Text("GitHub 알림을 메뉴바에서 가볍게 확인하고 정리하려면\nnotifications 권한만 가진 Personal Access Token이 필요합니다.")
                    .font(GCTypography.meta)
                    .foregroundStyle(GCColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }

            VStack(spacing: GCSpacing.md + 2) {
                Button {
                    NSWorkspace.shared.open(tokenCreateURL)
                } label: {
                    Label("GitHub에서 토큰 발급받기", systemImage: "arrow.up.right.square")
                        .font(GCTypography.controlStrong)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .neutral))

                VStack(alignment: .leading, spacing: GCSpacing.sm) {
                    SecureField("ghp_... 토큰 붙여넣기", text: $tokenInput)
                        .textFieldStyle(.roundedBorder)
                        .font(GCTypography.body)
                        .onSubmit(submitToken)

                    if let errorMessage = store.errorMessage {
                        Text(errorMessage)
                            .font(GCTypography.meta)
                            .foregroundStyle(GCColor.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button(action: submitToken) {
                    HStack(spacing: GCSpacing.sm) {
                        if store.isValidatingToken {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(store.isValidatingToken ? "토큰 확인 중..." : "연결하기")
                            .font(GCTypography.controlStrong)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2)
                    }
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .accent))
                .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isValidatingToken)
            }
            .padding(GCSpacing.lg)
            .gcSurfaceCard(cornerRadius: GCRadius.card)

            Text("토큰은 macOS 키체인에 안전하게 저장됩니다.")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textTertiary)

            Spacer(minLength: GCSpacing.md)
        }
        .padding(GCSpacing.xxl)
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
