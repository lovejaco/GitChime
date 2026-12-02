import GitChimeCore
import SwiftUI

struct FilterTabsView: View {
    @Binding var selectedTab: NotificationFilterTab
    let allCount: Int
    let directCount: Int

    var body: some View {
        HStack(spacing: 6) {
            tabButton(tab: .all, count: allCount)
            tabButton(tab: .mentionsAndReviews, count: directCount)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func tabButton(tab: NotificationFilterTab, count: Int) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 5) {
                Text(tab.label)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.15))
                    )
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
