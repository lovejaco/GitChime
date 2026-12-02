import AppKit
import Foundation
import Network

@MainActor
public final class EnvironmentMonitor {
    private let onWakeOrReconnect: @MainActor () -> Void
    private var wakeObserver: NSObjectProtocol?
    private let pathMonitor: NWPathMonitor
    private let monitorQueue = DispatchQueue(label: "com.gitchime.network-monitor")
    private var lastSatisfied: Bool?
    private var isStarted = false

    public init(onWakeOrReconnect: @escaping @MainActor () -> Void) {
        self.onWakeOrReconnect = onWakeOrReconnect
        self.pathMonitor = NWPathMonitor()
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onWakeOrReconnect()
            }
        }

        pathMonitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasUnsatisfied = self.lastSatisfied == false
                self.lastSatisfied = isSatisfied
                if isSatisfied && wasUnsatisfied {
                    self.onWakeOrReconnect()
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false

        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        pathMonitor.cancel()
    }
}
