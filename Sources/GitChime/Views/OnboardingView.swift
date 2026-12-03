import AppKit
import GitChimeCore
import SwiftUI

enum GitHubTokenLinks {
    static let createTokenURL = URL(
        string: "https://github.com/settings/tokens/new?scopes=notifications,repo&description=GitChime"
    )!
}

struct OnboardingView: View {
    @ObservedObject var store: NotificationStore
    @State private var tokenInput = ""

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
                Text("GitHub 알림 확인에는 notifications 권한(필수)이 필요합니다.\n비공개 레포의 멘션·댓글 위치로 바로 이동하려면 repo 권한도 함께 선택해 주세요.")
                    .font(GCTypography.meta)
                    .foregroundStyle(GCColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }

            VStack(spacing: GCSpacing.md + 2) {
                Button {
                    NSWorkspace.shared.open(GitHubTokenLinks.createTokenURL)
                } label: {
                    Label("GitHub에서 토큰 발급받기 (notifications, repo)", systemImage: "arrow.up.right.square")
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
