import Foundation

public enum PollingIntervalOption: Int, CaseIterable, Identifiable, Codable, Sendable {
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .oneMinute: return "1분"
        case .twoMinutes: return "2분"
        case .fiveMinutes: return "5분"
        }
    }
}

public enum NotificationFilterTab: String, CaseIterable, Identifiable, Sendable {
    case all
    case mentionsAndReviews

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "전체"
        case .mentionsAndReviews: return "리뷰·멘션"
        }
    }
}

public struct AppSettings: Equatable, Codable, Sendable {
    public var pollingInterval: PollingIntervalOption
    public var systemNotificationsEnabled: Bool
    public var hiddenRepositories: [String]
    public var isPaused: Bool

    public init(
        pollingInterval: PollingIntervalOption = .oneMinute,
        systemNotificationsEnabled: Bool = true,
        hiddenRepositories: [String] = [],
        isPaused: Bool = false
    ) {
        self.pollingInterval = pollingInterval
        self.systemNotificationsEnabled = systemNotificationsEnabled
        self.hiddenRepositories = hiddenRepositories
        self.isPaused = isPaused
    }
}

public protocol SettingsStoreProtocol: Sendable {
    func load() -> AppSettings
    func save(_ settings: AppSettings)
}

public final class UserDefaultsSettingsStore: SettingsStoreProtocol, @unchecked Sendable {
    private let defaults: UserDefaults
    private let keyPrefix: String

    private var pollingIntervalKey: String { "\(keyPrefix)pollingInterval" }
    private var systemNotificationsKey: String { "\(keyPrefix)systemNotificationsEnabled" }
    private var hiddenRepositoriesKey: String { "\(keyPrefix)hiddenRepositories" }
    private var isPausedKey: String { "\(keyPrefix)isPaused" }

    public init(
        defaults: UserDefaults = .standard,
        keyPrefix: String = "com.gitchime.settings."
    ) {
        self.defaults = defaults
        self.keyPrefix = keyPrefix
    }

    public func load() -> AppSettings {
        let rawInterval = defaults.object(forKey: pollingIntervalKey) as? Int
        let pollingInterval = rawInterval.flatMap(PollingIntervalOption.init(rawValue:)) ?? .oneMinute

        let systemNotificationsEnabled: Bool
        if defaults.object(forKey: systemNotificationsKey) == nil {
            systemNotificationsEnabled = true
        } else {
            systemNotificationsEnabled = defaults.bool(forKey: systemNotificationsKey)
        }

        let hiddenRepositories = defaults.stringArray(forKey: hiddenRepositoriesKey) ?? []
        let isPaused = defaults.bool(forKey: isPausedKey)

        return AppSettings(
            pollingInterval: pollingInterval,
            systemNotificationsEnabled: systemNotificationsEnabled,
            hiddenRepositories: hiddenRepositories,
            isPaused: isPaused
        )
    }

    public func save(_ settings: AppSettings) {
        defaults.set(settings.pollingInterval.rawValue, forKey: pollingIntervalKey)
        defaults.set(settings.systemNotificationsEnabled, forKey: systemNotificationsKey)
        defaults.set(settings.hiddenRepositories, forKey: hiddenRepositoriesKey)
        defaults.set(settings.isPaused, forKey: isPausedKey)
    }
}
