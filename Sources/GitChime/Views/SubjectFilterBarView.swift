import GitChimeCore
import SwiftUI

struct SubjectFilterBarView: View {
    @Binding var selectedFilter: NotificationSubjectFilter?
    let counts: [SubjectFilterCount]

    var body: some View {
        if !counts.isEmpty || selectedFilter != nil {
            GCFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                chipButton(
                    title: "전체",
                    count: nil,
                    isSelected: selectedFilter == nil
                ) {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selectedFilter = nil
                    }
                }

                ForEach(counts) { item in
                    chipButton(
                        title: item.filter.label,
                        count: item.count,
                        isSelected: selectedFilter == item.filter
                    ) {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            selectedFilter = (selectedFilter == item.filter) ? nil : item.filter
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, GCSpacing.lg)
            .padding(.bottom, 10)
        }
    }

    private func chipButton(
        title: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: GCSpacing.xs) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? GCColor.accentSoftForeground : GCColor.textSecondary)

                if let count {
                    Text("\(count)")
                        .font(GCTypography.monoCount)
                        .monospacedDigit()
                        .foregroundStyle(
                            isSelected
                            ? GCColor.accentSoftForeground.opacity(0.85)
                            : GCColor.textTertiary
                        )
                }
            }
            .fixedSize()
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(isSelected ? GCColor.accentSoftBackground : GCColor.surface)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Color.clear : GCColor.borderSubtle, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .gcPointingHandCursor()
    }
}
