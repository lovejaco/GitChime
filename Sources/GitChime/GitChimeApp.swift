import AppKit
import GitChimeCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let store: NotificationStore
    let launchAtLoginService: LaunchAtLoginService
    private var environmentMonitor: EnvironmentMonitor?

    override init() {
        let store = NotificationStore()
        self.store = store
        self.launchAtLoginService = LaunchAtLoginService()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let monitor = EnvironmentMonitor { [weak store] in
            store?.handleWakeOrReconnect()
        }
        monitor.start()
        self.environmentMonitor = monitor
        store.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !store.undoQueue.pendingActions.isEmpty else {
            environmentMonitor?.stop()
            store.stop()
            return .terminateNow
        }

        Task { @MainActor [weak self] in
            await self?.store.flushPendingActions()
            self?.environmentMonitor?.stop()
            self?.store.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct GitChimeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(
                store: appDelegate.store,
                launchAtLoginService: appDelegate.launchAtLoginService
            )
            .frame(width: GCSize.popoverWidth)
            .frame(minHeight: GCSize.popoverMinHeight, maxHeight: GCSize.popoverMaxHeight)
        } label: {
            MenuBarLabelView(store: appDelegate.store)
        }
        .menuBarExtraStyle(.window)
    }
}
