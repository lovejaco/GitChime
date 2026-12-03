import GitChimeCore
import SwiftUI

struct RepositoryFilterSettingsSection: View {
    @ObservedObject var store: NotificationStore

    @State private var expandedRepositories: Set<String> = []
    @State private var isInfoHovered = false
    @State private var showManualInput = false
    @State private var manualRepoInput = ""
    @State private var manualInputError: String?

    private static let defaultPresetFilters: Set<NotificationSubjectFilter> = [
        .pullRequest,
        .issue
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: GCSpacing.sm) {
            headerRow

            VStack(spacing: 0) {
                if showManualInput {
                    manualInputBar
                    if !store.sortedRepositoryFilterEntries.isEmpty {
                        divider
                    }
                }

                let entries = store.sortedRepositoryFilterEntries
                if entries.isEmpty && !showManualInput {
                    emptyRow
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.key) { index, entry in
                        if index > 0 {
                            divider
                        }
                        filterRuleRow(key: entry.key, repository: entry.repository, rule: entry.rule)
                    }

                    if !entries.isEmpty {
                        divider
                        whitelistModeRow
                    }
                }
            }
            .gcSurfaceCard(cornerRadius: GCRadius.card - 1)
        }
        .zIndex(isInfoHovered ? 50 : 0)
    }

    private var headerRow: some View {
        HStack {
            HStack(spacing: GCSpacing.xs) {
                Text("레포별 이벤트 필터")
                    .font(GCTypography.groupCaption)
                    .foregroundStyle(GCColor.textSecondary)
                GCInfoTooltipIcon(
                    text: "기본은 GitHub 설정의 모든 레포를 표시하며, 등록한 레포는 선택한 타입만 표시합니다. '등록된 레포만 표시'를 켜면 위 레포만 모아볼 수 있습니다.",
                    isHovered: $isInfoHovered
                )
            }
            .padding(.leading, GCSpacing.xs)

            Spacer()

            addRepositoryMenu(label: "레포 추가")
        }
        .zIndex(isInfoHovered ? 20 : 0)
    }

    private var emptyRow: some View {
        HStack(spacing: GCSpacing.md) {
            Text("특정 레포에서 보고 싶은 PR·Issue 등 이벤트 타입만 선택할 수 있습니다.")
                .font(GCTypography.meta)
                .foregroundStyle(GCColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: GCSpacing.xs)
        }
        .padding(.horizontal, GCSpacing.lg)
        .padding(.vertical, 10)
    }

    private var manualInputBar: some View {
        VStack(alignment: .leading, spacing: GCSpacing.xs) {
            HStack(spacing: GCSpacing.sm) {
                TextField("owner/repo 입력 (예: org/web-client)", text: $manualRepoInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                    .onSubmit(submitManualRepo)

                Button("추가", action: submitManualRepo)
                    .buttonStyle(GCCompactActionButtonStyle(role: .accent))
                    .disabled(manualRepoInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("취소") {
                    dismissManualInput()
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .neutral))
            }

            if let manualInputError {
                Text(manualInputError)
                    .font(GCTypography.meta)
                    .foregroundStyle(GCColor.danger)
            }
        }
        .padding(.horizontal, GCSpacing.lg)
        .padding(.vertical, GCSpacing.md)
    }

    @ViewBuilder
    private func addRepositoryMenu(label: String) -> some View {
        let candidates = store.filterableCandidateRepositories
        if candidates.isEmpty {
            Button {
                showManualInput = true
                manualInputError = nil
            } label: {
                Label(label, systemImage: "plus")
                    .font(GCTypography.groupCaption)
                    .foregroundStyle(GCColor.accent)
            }
            .buttonStyle(.plain)
            .gcPointingHandCursor()
        } else {
            Menu {
                ForEach(candidates, id: \.self) { repo in
                    Button(repo) {
                        addFilterRule(for: repo)
                    }
                }
                Divider()
                Button("직접 입력 (owner/repo)...") {
                    showManualInput = true
                    manualInputError = nil
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text(label)
                        .font(GCTypography.groupCaption)
                }
                .foregroundStyle(GCColor.accent)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .gcPointingHandCursor()
        }
    }

    private func filterRuleRow(key: String, repository: String, rule: RepositoryFilterRule) -> some View {
        let isExpanded = expandedRepositories.contains(key)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: GCSpacing.sm) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        toggleExpanded(key)
                    }
                } label: {
                    HStack(spacing: GCSpacing.sm) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(GCColor.textTertiary)
                            .frame(width: 11)

                        Text(repository)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(GCColor.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if !isExpanded {
                            GCSemanticBadge(text: rule.summaryLabel, tone: .mention)
                        }

                        Spacer(minLength: GCSpacing.xs)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .gcPointingHandCursor()

                Button("제거") {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        expandedRepositories.remove(key)
                        store.resetRepositoryFilter(for: repository)
                    }
                }
                .buttonStyle(GCCompactActionButtonStyle(role: .danger))
            }
            .padding(.horizontal, GCSpacing.lg)
            .padding(.vertical, GCSpacing.md)

            if isExpanded {
                GCFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach(NotificationSubjectFilter.repositoryFilterCases) { filter in
                        let isAllowed = rule.allows(filter)
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.toggleAllowedSubjectFilter(filter, for: repository)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if isAllowed {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                }
                                Text(filter.label)
                                    .font(.system(size: 10.5, weight: isAllowed ? .semibold : .medium))
                            }
                            .fixedSize()
                            .foregroundStyle(isAllowed ? GCColor.accentSoftForeground : GCColor.textTertiary)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(isAllowed ? GCColor.accentSoftBackground : GCColor.subtleFill)
                            )
                        }
                        .buttonStyle(.plain)
                        .gcPointingHandCursor()
                    }
                }
                .padding(.leading, GCSpacing.lg + 17)
                .padding(.trailing, GCSpacing.lg)
                .padding(.bottom, 10)
            }
        }
    }

    private var whitelistModeRow: some View {
        HStack(spacing: GCSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("등록된 레포만 표시")
                    .font(GCTypography.body)
                    .foregroundStyle(GCColor.textPrimary)
                Text("꺼짐: GitHub 알림 전체 · 켜짐: 위 레포만 목록·배너에 표시")
                    .font(GCTypography.meta)
                    .foregroundStyle(GCColor.textSecondary)
            }
            Spacer()
            Toggle("", isOn: $store.settings.onlyShowFilteredRepositories)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .gcPointingHandCursor()
        }
        .padding(.horizontal, GCSpacing.lg)
        .padding(.vertical, 9)
        .background(GCColor.subtleFill.opacity(0.45))
    }

    private var divider: some View {
        Rectangle()
            .fill(GCColor.borderSubtle)
            .frame(height: 1)
    }

    private func toggleExpanded(_ key: String) {
        if expandedRepositories.contains(key) {
            expandedRepositories.remove(key)
        } else {
            expandedRepositories.insert(key)
        }
    }

    private func addFilterRule(for repository: String) {
        let key = NotificationFilterEngine.normalizedRepositoryKey(repository)
        withAnimation(.easeInOut(duration: 0.15)) {
            if !store.isRepositoryFilterRegistered(repository) {
                store.setAllowedSubjectFilters(Self.defaultPresetFilters, for: repository)
            }
            expandedRepositories.insert(key)
        }
    }

    private func submitManualRepo() {
        let trimmed = manualRepoInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[0].isEmpty,
              !parts[1].isEmpty,
              !trimmed.contains(where: \.isWhitespace) else {
            manualInputError = "owner/repo 형식으로 입력해 주세요."
            return
        }

        addFilterRule(for: trimmed)
        dismissManualInput()
    }

    private func dismissManualInput() {
        showManualInput = false
        manualRepoInput = ""
        manualInputError = nil
    }
}
