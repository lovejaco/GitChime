import Foundation
import XCTest
@testable import GitChimeCore

final class NotificationFilterEngineTests: XCTestCase {
    func testSubjectKindFilterCategoryMapping() {
        XCTAssertEqual(SubjectKind.pullRequest.filterCategory, .pullRequest)
        XCTAssertEqual(SubjectKind.issue.filterCategory, .issue)
        XCTAssertEqual(SubjectKind.release.filterCategory, .release)
        XCTAssertEqual(SubjectKind.discussion.filterCategory, .discussion)
        XCTAssertEqual(SubjectKind.commit.filterCategory, .commit)
        XCTAssertEqual(SubjectKind.checkSuite.filterCategory, .other)
        XCTAssertEqual(SubjectKind.repositoryVulnerabilityAlert.filterCategory, .other)
        XCTAssertEqual(SubjectKind.repositoryInvitation.filterCategory, .other)
        XCTAssertEqual(SubjectKind.other("Custom").filterCategory, .other)
    }

    func testRepositoryFilterRuleNormalizationAndSummaryLabels() {
        // H1: Full supported repository filter set normalizes to allow-all (`nil`) while preserving registration.
        let allSupportedRule = RepositoryFilterRule(
            allowedSubjectFilters: Set(NotificationSubjectFilter.repositoryFilterCases)
        )
        XCTAssertTrue(allSupportedRule.isDefault)
        XCTAssertNil(allSupportedRule.allowedSubjectFilters)
        XCTAssertEqual(allSupportedRule.normalized(), allSupportedRule)
        XCTAssertEqual(allSupportedRule.summaryLabel, "모든 타입")
        XCTAssertEqual(
            NotificationSubjectFilter.repositoryFilterCases,
            [.pullRequest, .issue, .release, .discussion]
        )

        // Excluded types (.commit, .other) are stripped from per-repository rules.
        let withExcluded = RepositoryFilterRule(allowedSubjectFilters: [.pullRequest, .commit, .other])
        XCTAssertEqual(withExcluded.allowedSubjectFilters, [.pullRequest])
        XCTAssertEqual(withExcluded.summaryLabel, "PR")

        let onlyExcluded = RepositoryFilterRule(allowedSubjectFilters: [.commit, .other])
        XCTAssertTrue(onlyExcluded.isDefault)
        XCTAssertNil(onlyExcluded.allowedSubjectFilters)

        // L1: Empty set also normalizes to allow-all (`nil`) so in-memory and persisted semantics match.
        let emptyRule = RepositoryFilterRule(allowedSubjectFilters: [])
        XCTAssertTrue(emptyRule.isDefault)
        XCTAssertNil(emptyRule.allowedSubjectFilters)
        XCTAssertEqual(emptyRule.summaryLabel, "모든 타입")

        let singleRule = RepositoryFilterRule(allowedSubjectFilters: [.pullRequest])
        XCTAssertFalse(singleRule.isDefault)
        XCTAssertEqual(singleRule.normalized(), singleRule)
        XCTAssertEqual(singleRule.summaryLabel, "PR")

        let pairRule = RepositoryFilterRule(allowedSubjectFilters: [.issue, .pullRequest])
        XCTAssertEqual(pairRule.summaryLabel, "PR · Issue")

        let tripleRule = RepositoryFilterRule(allowedSubjectFilters: [.release, .issue, .pullRequest])
        XCTAssertEqual(tripleRule.summaryLabel, "PR · Issue +1")
    }

    func testRepositoryFilterRuleCodableBackwardCompatibilityAndLegacyMapping() throws {
        let emptyJSON = Data("{}".utf8)
        let decodedEmpty = try JSONDecoder().decode(RepositoryFilterRule.self, from: emptyJSON)
        XCTAssertNil(decodedEmpty.allowedSubjectFilters)
        XCTAssertTrue(decodedEmpty.isDefault)

        let original = RepositoryFilterRule(allowedSubjectFilters: [.pullRequest, .release], displayName: "Org/App")
        let encoded = try JSONEncoder().encode(original)
        let roundTripped = try JSONDecoder().decode(RepositoryFilterRule.self, from: encoded)
        XCTAssertEqual(roundTripped, original)

        // Retired/excluded repository filter values ("commit", "other", "ci", "security", "invitation")
        // are stripped cleanly while preserving supported types.
        let legacyJSON = Data(#"{"allowedSubjectFilters":["pull_request","commit","ci","security","invitation"]}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(RepositoryFilterRule.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.allowedSubjectFilters, [.pullRequest])

        // Rule containing only excluded/legacy values falls back safely to allow-all (`nil`) without crashing.
        let allLegacyJSON = Data(#"{"allowedSubjectFilters":["commit","other","ci","security"]}"#.utf8)
        let decodedAllLegacy = try JSONDecoder().decode(RepositoryFilterRule.self, from: allLegacyJSON)
        XCTAssertNil(decodedAllLegacy.allowedSubjectFilters)
        XCTAssertTrue(decodedAllLegacy.isDefault)
    }

    func testEngineVisibilityCaseInsensitiveAndCriteriaAndCounts() {
        let pr = TestFixtures.makeNotification(
            id: "1",
            reason: "review_requested",
            subjectType: "PullRequest",
            repoFullName: "org/app"
        )
        let issue = TestFixtures.makeNotification(
            id: "2",
            reason: "comment",
            subjectType: "Issue",
            repoFullName: "org/app"
        )
        let ci = TestFixtures.makeNotification(
            id: "3",
            reason: "ci_activity",
            subjectType: "CheckSuite",
            repoFullName: "org/infra"
        )
        let hiddenRepoPR = TestFixtures.makeNotification(
            id: "4",
            reason: "mention",
            subjectType: "PullRequest",
            repoFullName: "org/muted"
        )

        // M1: Mixed-case repository keys match notifications case-insensitively.
        let settings = AppSettings(
            hiddenRepositories: ["Org/Muted"],
            repositoryFilters: [
                "Org/App": RepositoryFilterRule(allowedSubjectFilters: [.pullRequest])
            ]
        )

        let visible = NotificationFilterEngine.visibleNotifications(
            from: [pr, issue, ci, hiddenRepoPR],
            settings: settings,
            suppressedIDs: []
        )
        XCTAssertEqual(visible.map(\.id), ["1", "3"])

        let prOnly = NotificationFilterEngine.filter(
            visible,
            criteria: NotificationFilterCriteria(tab: .all, subjectFilter: .pullRequest)
        )
        XCTAssertEqual(prOnly.map(\.id), ["1"])

        let countsWithSelectedZero = NotificationFilterEngine.subjectFilterCounts(
            in: visible,
            selectedFilter: .release
        )
        XCTAssertEqual(
            countsWithSelectedZero,
            [
                SubjectFilterCount(filter: .pullRequest, count: 1),
                SubjectFilterCount(filter: .release, count: 0),
                SubjectFilterCount(filter: .other, count: 1)
            ]
        )
    }

    func testUserDefaultsSettingsStorePersistsFiltersWhitelistAndSurvivesCorruptEntry() {
        let suiteName = "com.gitchime.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsSettingsStore(defaults: defaults, keyPrefix: "test.")
        let saved = AppSettings(
            pollingInterval: .twoMinutes,
            systemNotificationsEnabled: false,
            hiddenRepositories: ["org/muted"],
            isPaused: true,
            repositoryFilters: [
                "Org/App": RepositoryFilterRule(allowedSubjectFilters: [.pullRequest, .issue]),
                "org/all": RepositoryFilterRule(allowedSubjectFilters: nil)
            ],
            onlyShowFilteredRepositories: true
        )
        store.save(saved)

        let loaded = store.load()
        XCTAssertEqual(loaded.pollingInterval, .twoMinutes)
        XCTAssertEqual(loaded.hiddenRepositories, ["org/muted"])
        XCTAssertTrue(loaded.onlyShowFilteredRepositories)
        // Both restricted and allow-all registered entries survive persistence (H1).
        XCTAssertEqual(Set(loaded.repositoryFilters.keys), ["org/app", "org/all"])
        XCTAssertEqual(loaded.filterRule(for: "org/app")?.allowedSubjectFilters, [.pullRequest, .issue])
        XCTAssertTrue(loaded.filterRule(for: "org/all")?.isDefault == true)

        // L2: A single corrupted JSON entry does not wipe out valid sibling entries.
        let partialCorrupt = Data(#"{"org/good":{"allowedSubjectFilters":["pull_request"]},"org/bad":"not-an-object"}"#.utf8)
        defaults.set(partialCorrupt, forKey: "test.repositoryFilters")
        let recovered = store.load()
        XCTAssertEqual(Set(recovered.repositoryFilters.keys), ["org/good"])
        XCTAssertEqual(recovered.filterRule(for: "org/good")?.allowedSubjectFilters, [.pullRequest])

        var cleared = recovered
        cleared.repositoryFilters = [:]
        store.save(cleared)
        let afterClear = store.load()
        XCTAssertTrue(afterClear.repositoryFilters.isEmpty)
        XCTAssertFalse(afterClear.onlyShowFilteredRepositories)
    }

    func testPopoverSizePolicyClampingDragAndPersistence() {
        let ultrawide34 = PopoverSizePolicy.recommendedDefaultSize(
            visibleScreenWidth: 3440,
            visibleScreenHeight: 1380
        )
        XCTAssertEqual(ultrawide34, PopoverDimensions(width: 460, height: 560))

        let macbook16 = PopoverSizePolicy.recommendedDefaultSize(
            visibleScreenWidth: 1728,
            visibleScreenHeight: 1000
        )
        XCTAssertEqual(macbook16, PopoverDimensions(width: 423, height: 480))

        let macbook14 = PopoverSizePolicy.recommendedDefaultSize(
            visibleScreenWidth: 1496,
            visibleScreenHeight: 860
        )
        XCTAssertEqual(macbook14, PopoverDimensions(width: 410, height: 460))

        // Large custom size from external monitor clamps safely on laptop display.
        let clampedOnLaptop = PopoverSizePolicy.resolvedSize(
            customWidth: 740,
            customHeight: 840,
            visibleScreenWidth: 1496,
            visibleScreenHeight: 860
        )
        XCTAssertEqual(clampedOnLaptop.height, 688)

        // M3: Dragging only width on laptop preserves untouched customHeight (840) for external monitor return.
        let afterWidthDrag = PopoverSizePolicy.applyDrag(
            axis: .trailing,
            deltaX: -40,
            deltaY: 0,
            startDisplaySize: clampedOnLaptop,
            existingCustom: PopoverCustomSize(width: 740, height: 840),
            visibleScreenWidth: 1496,
            visibleScreenHeight: 860
        )
        XCTAssertEqual(afterWidthDrag.width, 700)
        XCTAssertEqual(afterWidthDrag.height, 840)

        // M3: Dragging width from auto mode leaves height nil (still auto-adapts per screen).
        let autoWidthDrag = PopoverSizePolicy.applyDrag(
            axis: .leading,
            deltaX: -30,
            deltaY: 0,
            startDisplaySize: macbook16,
            existingCustom: PopoverCustomSize(width: nil, height: nil),
            visibleScreenWidth: 1728,
            visibleScreenHeight: 1000
        )
        XCTAssertEqual(autoWidthDrag.width, 453)
        XCTAssertNil(autoWidthDrag.height)

        // L3: NaN and infinite values are safely rejected rather than passing through clamp.
        let nanSettings = AppSettings(customPopoverWidth: .nan, customPopoverHeight: .infinity)
        XCTAssertNil(nanSettings.customPopoverWidth)
        XCTAssertNil(nanSettings.customPopoverHeight)
        let nanClamp = PopoverSizePolicy.clampToScreen(
            width: .nan,
            height: .nan,
            visibleScreenWidth: .nan,
            visibleScreenHeight: .infinity
        )
        XCTAssertTrue(nanClamp.width.isFinite && nanClamp.height.isFinite)

        let clampedSmall = AppSettings(customPopoverWidth: 100, customPopoverHeight: 100)
        XCTAssertEqual(clampedSmall.customPopoverWidth, AppSettings.minPopoverWidth)
        XCTAssertEqual(clampedSmall.customPopoverHeight, AppSettings.minPopoverHeight)

        let clampedLarge = AppSettings(customPopoverWidth: 2000, customPopoverHeight: 2000)
        XCTAssertEqual(clampedLarge.customPopoverWidth, AppSettings.maxPopoverWidth)
        XCTAssertEqual(clampedLarge.customPopoverHeight, AppSettings.maxPopoverHeight)

        let suiteName = "com.gitchime.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsSettingsStore(defaults: defaults, keyPrefix: "size.")
        XCTAssertFalse(store.load().hasCustomPopoverSize)

        store.save(AppSettings(customPopoverWidth: 540, customPopoverHeight: 640))
        let loaded = store.load()
        XCTAssertEqual(loaded.customPopoverWidth, 540)
        XCTAssertEqual(loaded.customPopoverHeight, 640)
        XCTAssertTrue(loaded.hasCustomPopoverSize)

        store.save(AppSettings(customPopoverWidth: nil, customPopoverHeight: nil))
        XCTAssertFalse(store.load().hasCustomPopoverSize)

        // markAsReadOnOpen defaults to true when absent, and persists false.
        XCTAssertTrue(store.load().markAsReadOnOpen)
        store.save(AppSettings(markAsReadOnOpen: false))
        XCTAssertFalse(store.load().markAsReadOnOpen)
        store.save(AppSettings(markAsReadOnOpen: true))
        XCTAssertTrue(store.load().markAsReadOnOpen)
    }
}
