import GitChimeCore
import SwiftUI

struct FilterTabsView: View {
    @Binding var selectedTab: NotificationFilterTab
    let allCount: Int
    let directCount: Int

    var body: some View {
        HStack(spacing: GCSpacing.xxs) {
            segmentButton(tab: .all, count: allCount)
            segmentButton(tab: .mentionsAndReviews, count: directCount)
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: GCRadius.segmented, style: .continuous)
                .fill(GCColor.segmentedTrack)
        )
        .padding(.horizontal, GCSpacing.lg)
        .padding(.bottom, 10)
    }

    private func segmentButton(tab: NotificationFilterTab, count: Int) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: GCSpacing.sm) {
                Text(tab.label)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? GCColor.textPrimary : GCColor.textSecondary)
                GCCountPill(count: count, isEmphasized: isSelected)
            }
            .frame(maxWidth: .infinity)
            .frame(height: GCSize.segmentedHeight)
            .background(
                RoundedRectangle(cornerRadius: GCRadius.md - 1, style: .continuous)
                    .fill(isSelected ? GCColor.segmentedActive : Color.clear)
                    .shadow(
                        color: isSelected ? GCColor.segmentedShadow : Color.clear,
                        radius: isSelected ? 2 : 0,
                        y: isSelected ? 1 : 0
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gcPointingHandCursor()
    }
}
