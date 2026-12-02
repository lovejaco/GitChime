import GitChimeCore
import SwiftUI

struct UndoToastView: View {
    let action: PendingAction
    let onUndo: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(GCColor.accent)

                Text(action.message)
                    .font(GCTypography.rowTitle)
                    .foregroundStyle(GCColor.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: GCSpacing.sm)

                Button("실행 취소", action: onUndo)
                    .buttonStyle(GCCompactActionButtonStyle(role: .accent))
            }
            .padding(.horizontal, GCSpacing.lg)
            .padding(.vertical, GCSpacing.md)

            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let total = max(0.1, action.expiresAt.timeIntervalSince(action.createdAt))
                let remaining = max(0, action.expiresAt.timeIntervalSince(context.date))
                let progress = min(1, max(0, remaining / total))

                GeometryReader { geo in
                    Rectangle()
                        .fill(GCColor.accent.opacity(0.8))
                        .frame(width: geo.size.width * progress, height: 2)
                }
                .frame(height: 2)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: GCRadius.card - 1, style: .continuous)
                .fill(GCColor.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GCRadius.card - 1, style: .continuous)
                .strokeBorder(GCColor.borderStrong, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: GCRadius.card - 1, style: .continuous))
        .shadow(color: GCColor.toastShadow, radius: 10, y: 4)
    }
}
