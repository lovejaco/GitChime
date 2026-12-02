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
                    .foregroundStyle(Color.accentColor)

                Text(action.message)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Spacer(minLength: 6)

                Button("실행 취소", action: onUndo)
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let total = max(0.1, action.expiresAt.timeIntervalSince(action.createdAt))
                let remaining = max(0, action.expiresAt.timeIntervalSince(context.date))
                let progress = min(1, max(0, remaining / total))

                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(width: geo.size.width * progress, height: 2)
                }
                .frame(height: 2)
            }
        }
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 8, y: 4)
    }
}
