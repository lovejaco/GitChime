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

public struct PopoverDimensions: Equatable, Hashable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct PopoverCustomSize: Equatable, Hashable, Sendable {
    public var width: Double?
    public var height: Double?

    public init(width: Double? = nil, height: Double? = nil) {
        self.width = width
        self.height = height
    }
}

public enum PopoverResizeAxis: Sendable {
    case leading
    case trailing
    case bottom
    case bottomLeading
    case bottomTrailing

    public var adjustsLeading: Bool { self == .leading || self == .bottomLeading }
    public var adjustsTrailing: Bool { self == .trailing || self == .bottomTrailing }
    public var adjustsWidth: Bool { adjustsLeading || adjustsTrailing }
    public var adjustsHeight: Bool { self == .bottom || self == .bottomLeading || self == .bottomTrailing }
}

public enum PopoverSizePolicy {
    public static let minWidth: Double = 390
    public static let maxWidth: Double = 760
    public static let minDefaultWidth: Double = 410
    public static let maxDefaultWidth: Double = 460

    public static let minHeight: Double = 400
    public static let maxHeight: Double = 860
    public static let minDefaultHeight: Double = 460
    public static let maxDefaultHeight: Double = 560

    public static let defaultWidthRatio: Double = 0.245
    public static let defaultHeightRatio: Double = 0.48
    public static let screenMaxWidthRatio: Double = 0.85
    public static let screenMaxHeightRatio: Double = 0.80

    public static func recommendedDefaultSize(
        visibleScreenWidth: Double,
        visibleScreenHeight: Double
    ) -> PopoverDimensions {
        guard visibleScreenWidth.isFinite, visibleScreenWidth > 0,
              visibleScreenHeight.isFinite, visibleScreenHeight > 0 else {
            return PopoverDimensions(width: maxDefaultWidth, height: maxDefaultHeight)
        }

        let rawWidth = (visibleScreenWidth * defaultWidthRatio).rounded()
        let rawHeight = (visibleScreenHeight * defaultHeightRatio).rounded()

        let width = min(max(rawWidth, minDefaultWidth), maxDefaultWidth)
        let height = min(max(rawHeight, minDefaultHeight), maxDefaultHeight)
        return clampToScreen(
            width: width,
            height: height,
            visibleScreenWidth: visibleScreenWidth,
            visibleScreenHeight: visibleScreenHeight
        )
    }

    public static func clampToScreen(
        width: Double,
        height: Double,
        visibleScreenWidth: Double?,
        visibleScreenHeight: Double?
    ) -> PopoverDimensions {
        let safeWidth = width.isFinite ? width : maxDefaultWidth
        let safeHeight = height.isFinite ? height : maxDefaultHeight

        let effectiveMaxWidth: Double
        if let screenW = visibleScreenWidth, screenW.isFinite, screenW > 0 {
            effectiveMaxWidth = max(minWidth, min(maxWidth, (screenW * screenMaxWidthRatio).rounded()))
        } else {
            effectiveMaxWidth = maxWidth
        }

        let effectiveMaxHeight: Double
        if let screenH = visibleScreenHeight, screenH.isFinite, screenH > 0 {
            effectiveMaxHeight = max(minHeight, min(maxHeight, (screenH * screenMaxHeightRatio).rounded()))
        } else {
            effectiveMaxHeight = maxHeight
        }

        let clampedW = min(max(safeWidth, minWidth), effectiveMaxWidth)
        let clampedH = min(max(safeHeight, minHeight), effectiveMaxHeight)
        return PopoverDimensions(width: clampedW, height: clampedH)
    }

    public static func resolvedSize(
        customWidth: Double?,
        customHeight: Double?,
        visibleScreenWidth: Double?,
        visibleScreenHeight: Double?
    ) -> PopoverDimensions {
        let fallback: PopoverDimensions
        if let screenW = visibleScreenWidth, let screenH = visibleScreenHeight,
           screenW.isFinite, screenH.isFinite, screenW > 0, screenH > 0 {
            fallback = recommendedDefaultSize(
                visibleScreenWidth: screenW,
                visibleScreenHeight: screenH
            )
        } else {
            fallback = PopoverDimensions(
                width: maxDefaultWidth,
                height: maxDefaultHeight
            )
        }

        let targetW = (customWidth?.isFinite == true) ? customWidth! : fallback.width
        let targetH = (customHeight?.isFinite == true) ? customHeight! : fallback.height

        return clampToScreen(
            width: targetW,
            height: targetH,
            visibleScreenWidth: visibleScreenWidth,
            visibleScreenHeight: visibleScreenHeight
        )
    }

    /// Computes updated persisted custom dimensions after dragging one edge or corner,
    /// modifying only the dragged axis so untouched axes retain their original auto/custom values.
    public static func applyDrag(
        axis: PopoverResizeAxis,
        deltaX: Double,
        deltaY: Double,
        startDisplaySize: PopoverDimensions,
        existingCustom: PopoverCustomSize,
        visibleScreenWidth: Double?,
        visibleScreenHeight: Double?
    ) -> PopoverCustomSize {
        var next = existingCustom
        let safeDX = deltaX.isFinite ? deltaX : 0
        let safeDY = deltaY.isFinite ? deltaY : 0

        let rawW: Double = {
            if axis.adjustsTrailing { return startDisplaySize.width + safeDX }
            if axis.adjustsLeading { return startDisplaySize.width - safeDX }
            return startDisplaySize.width
        }()
        let rawH: Double = axis.adjustsHeight ? (startDisplaySize.height + safeDY) : startDisplaySize.height

        let clamped = clampToScreen(
            width: rawW,
            height: rawH,
            visibleScreenWidth: visibleScreenWidth,
            visibleScreenHeight: visibleScreenHeight
        )

        if axis.adjustsWidth {
            next.width = clamped.width
        }
        if axis.adjustsHeight {
            next.height = clamped.height
        }
        return next
    }
}

public struct AppSettings: Equatable, Codable, Sendable {
    public static let minPopoverWidth: Double = PopoverSizePolicy.minWidth
    public static let maxPopoverWidth: Double = PopoverSizePolicy.maxWidth
    public static let minPopoverHeight: Double = PopoverSizePolicy.minHeight
    public static let maxPopoverHeight: Double = PopoverSizePolicy.maxHeight

    public var pollingInterval: PollingIntervalOption
    public var systemNotificationsEnabled: Bool
    public var markAsReadOnOpen: Bool
    public var hiddenRepositories: [String]
    public var isPaused: Bool
    public var repositoryFilters: [String: RepositoryFilterRule]
    public var onlyShowFilteredRepositories: Bool
    public var customPopoverWidth: Double?
    public var customPopoverHeight: Double?

    public init(
        pollingInterval: PollingIntervalOption = .oneMinute,
        systemNotificationsEnabled: Bool = true,
        markAsReadOnOpen: Bool = true,
        hiddenRepositories: [String] = [],
        isPaused: Bool = false,
        repositoryFilters: [String: RepositoryFilterRule] = [:],
        onlyShowFilteredRepositories: Bool = false,
        customPopoverWidth: Double? = nil,
        customPopoverHeight: Double? = nil
    ) {
        self.pollingInterval = pollingInterval
        self.systemNotificationsEnabled = systemNotificationsEnabled
        self.markAsReadOnOpen = markAsReadOnOpen
        self.hiddenRepositories = hiddenRepositories
        self.isPaused = isPaused
        self.repositoryFilters = NotificationFilterEngine.normalizedRepositoryFilterMap(from: repositoryFilters)
        self.onlyShowFilteredRepositories = !self.repositoryFilters.isEmpty && onlyShowFilteredRepositories
        self.customPopoverWidth = customPopoverWidth.flatMap(Self.clampPopoverWidth)
        self.customPopoverHeight = customPopoverHeight.flatMap(Self.clampPopoverHeight)
    }

    public static func clampPopoverWidth(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return min(max(value, minPopoverWidth), maxPopoverWidth)
    }

    public static func clampPopoverHeight(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return min(max(value, minPopoverHeight), maxPopoverHeight)
    }

    public var hasCustomPopoverSize: Bool {
        customPopoverWidth != nil || customPopoverHeight != nil
    }

    public func filterRule(for repositoryFullName: String) -> RepositoryFilterRule? {
        let key = NotificationFilterEngine.normalizedRepositoryKey(repositoryFullName)
        return repositoryFilters[key]?.normalized()
    }
}

public protocol SettingsStoreProtocol: Sendable {
    func load() -> AppSettings
    func save(_ settings: AppSettings)
}

/// Lossy per-entry JSON decoding helper so a single malformed repository rule
/// never wipes out the rest of the user's persisted repository filters.
private struct LossyRepositoryFilterDictionary: Decodable {
    let entries: [String: RepositoryFilterRule]

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        var parsed: [String: RepositoryFilterRule] = [:]
        for key in container.allKeys {
            if let rule = try? container.decode(RepositoryFilterRule.self, forKey: key) {
                parsed[key.stringValue] = rule
            }
        }
        self.entries = parsed
    }
}

public final class UserDefaultsSettingsStore: SettingsStoreProtocol, @unchecked Sendable {
    private let defaults: UserDefaults
    private let keyPrefix: String

    private var pollingIntervalKey: String { "\(keyPrefix)pollingInterval" }
    private var systemNotificationsKey: String { "\(keyPrefix)systemNotificationsEnabled" }
    private var markAsReadOnOpenKey: String { "\(keyPrefix)markAsReadOnOpen" }
    private var hiddenRepositoriesKey: String { "\(keyPrefix)hiddenRepositories" }
    private var isPausedKey: String { "\(keyPrefix)isPaused" }
    private var repositoryFiltersKey: String { "\(keyPrefix)repositoryFilters" }
    private var onlyShowFilteredRepositoriesKey: String { "\(keyPrefix)onlyShowFilteredRepositories" }
    private var customPopoverWidthKey: String { "\(keyPrefix)customPopoverWidth" }
    private var customPopoverHeightKey: String { "\(keyPrefix)customPopoverHeight" }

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

        let markAsReadOnOpen: Bool
        if defaults.object(forKey: markAsReadOnOpenKey) == nil {
            markAsReadOnOpen = true
        } else {
            markAsReadOnOpen = defaults.bool(forKey: markAsReadOnOpenKey)
        }

        let hiddenRepositories = defaults.stringArray(forKey: hiddenRepositoriesKey) ?? []
        let isPaused = defaults.bool(forKey: isPausedKey)

        let repositoryFilters: [String: RepositoryFilterRule]
        if let data = defaults.data(forKey: repositoryFiltersKey),
           let decoded = try? JSONDecoder().decode(LossyRepositoryFilterDictionary.self, from: data) {
            repositoryFilters = NotificationFilterEngine.normalizedRepositoryFilterMap(from: decoded.entries)
        } else {
            repositoryFilters = [:]
        }

        let onlyShowFilteredRepositories = !repositoryFilters.isEmpty
            && defaults.bool(forKey: onlyShowFilteredRepositoriesKey)

        let customPopoverWidth = (defaults.object(forKey: customPopoverWidthKey) as? Double)
            .flatMap(AppSettings.clampPopoverWidth)
        let customPopoverHeight = (defaults.object(forKey: customPopoverHeightKey) as? Double)
            .flatMap(AppSettings.clampPopoverHeight)

        return AppSettings(
            pollingInterval: pollingInterval,
            systemNotificationsEnabled: systemNotificationsEnabled,
            markAsReadOnOpen: markAsReadOnOpen,
            hiddenRepositories: hiddenRepositories,
            isPaused: isPaused,
            repositoryFilters: repositoryFilters,
            onlyShowFilteredRepositories: onlyShowFilteredRepositories,
            customPopoverWidth: customPopoverWidth,
            customPopoverHeight: customPopoverHeight
        )
    }

    public func save(_ settings: AppSettings) {
        defaults.set(settings.pollingInterval.rawValue, forKey: pollingIntervalKey)
        defaults.set(settings.systemNotificationsEnabled, forKey: systemNotificationsKey)
        defaults.set(settings.markAsReadOnOpen, forKey: markAsReadOnOpenKey)
        defaults.set(settings.hiddenRepositories, forKey: hiddenRepositoriesKey)
        defaults.set(settings.isPaused, forKey: isPausedKey)

        if let customW = settings.customPopoverWidth.flatMap(AppSettings.clampPopoverWidth) {
            defaults.set(customW, forKey: customPopoverWidthKey)
        } else {
            defaults.removeObject(forKey: customPopoverWidthKey)
        }
        if let customH = settings.customPopoverHeight.flatMap(AppSettings.clampPopoverHeight) {
            defaults.set(customH, forKey: customPopoverHeightKey)
        } else {
            defaults.removeObject(forKey: customPopoverHeightKey)
        }

        let normalizedFilters = NotificationFilterEngine.normalizedRepositoryFilterMap(from: settings.repositoryFilters)
        defaults.set(
            !normalizedFilters.isEmpty && settings.onlyShowFilteredRepositories,
            forKey: onlyShowFilteredRepositoriesKey
        )

        if normalizedFilters.isEmpty {
            defaults.removeObject(forKey: repositoryFiltersKey)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let encoded = try? encoder.encode(normalizedFilters) {
                defaults.set(encoded, forKey: repositoryFiltersKey)
            }
        }
    }
}
