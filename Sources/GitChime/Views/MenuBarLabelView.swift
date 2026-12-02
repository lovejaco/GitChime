import GitChimeCore
import SwiftUI

struct MenuBarLabelView: View {
    @ObservedObject var store: NotificationStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbolName)
                .symbolRenderingMode(.hierarchical)
            if store.hasToken && !store.settings.isPaused && store.unreadCount > 0 {
                Text(formattedCount)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
        }
    }

    private var symbolName: String {
        if store.isAuthError {
            return "exclamationmark.circle"
        }
        if store.settings.isPaused {
            return "bell.slash"
        }
        return store.unreadCount > 0 ? "bell.fill" : "bell"
    }

    private var formattedCount: String {
        store.unreadCount > 99 ? "99+" : "\(store.unreadCount)"
    }
}
