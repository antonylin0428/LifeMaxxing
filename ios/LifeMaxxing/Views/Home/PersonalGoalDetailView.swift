import SwiftUI

/// Navigation value for pushing a Personal Goal's detail/history screen -
/// see CategoryNavigationTarget's doc comment (HomeView.swift) for why this
/// wrapper + top-level .navigationDestination(for:) pattern is required
/// instead of NavigationLink(destination:).
struct PersonalGoalNavigationTarget: Hashable {
    let goal: PersonalGoal
}

/// The goal's progress dashboard - overview, activity heatmap, goal-specific
/// stats, milestones, and the full progress history. Every mutation here
/// writes through to `appState.cachedPersonalGoals` (find this goal by id,
/// replace it) immediately after it writes to the local `goal` state, so
/// PersonalGoalsSectionView reflects the change the instant this view does -
/// no callback is threaded back through the push, since `.navigationDestination(for:)`
/// resolves at the tab root with no reference to whichever view did the
/// pushing; the shared `@Observable` AppState property is what actually
/// closes that loop.
struct PersonalGoalDetailView: View {
    @State private var goal: PersonalGoal

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var checkIns: [PersonalGoalCheckIn] = []
    @State private var historyHasMore = false
    @State private var historyNextBefore: String?
    @State private var isLoadingHistory = false
    @State private var isLoadingMoreHistory = false

    @State private var heatmap: PersonalGoalHeatmapResponse?

    @State private var showingEdit = false
    @State private var showingCelebration = false
    @State private var newMilestoneTitle = ""
    @State private var errorMessage: String?

    // Milestones are a full-replace PATCH built from this view's current
    // `goal.milestones` snapshot - without this guard, two taps in quick
    // succession (toggle, then remove, before the first request's response
    // has patched `goal` locally) would both build their request from the
    // same stale snapshot, and whichever response lands second would
    // silently overwrite the first tap's change. One in-flight save at a
    // time serializes them against the same local state the UI shows.
    @State private var isSavingMilestones = false

    private let accentColor = CategoryId.personalGoals.color

    init(goal: PersonalGoal) {
        _goal = State(initialValue: goal)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let description = goal.description, !description.isEmpty {
                    Text(description)
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(4)
                        .padding(.horizontal, 20)
                }
                actionRow
                statsRow
                heatmapCard
                milestonesSection
                historySection
            }
            .padding(.top, 16)
            .padding(.bottom, 36 + Theme.tabBarClearance)
        }
        .lmBackground()
        .navigationTitle(goal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showingEdit = true }
                    .font(Theme.font(15, .regular))
            }
        }
        .task {
            async let heatmapLoad: Void = loadHeatmap()
            async let historyLoad: Void = loadHistory(reset: true)
            _ = await (heatmapLoad, historyLoad)
        }
        .sheet(isPresented: $showingEdit) {
            CreateEditPersonalGoalSheet(goal: goal) { title, description, _ in
                Task { await updateGoal(title: title, description: description) }
            }
        }
        .overlay {
            if showingCelebration {
                GoalAchievedCelebration { showingCelebration = false }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let err = errorMessage {
                ErrorBanner(message: err)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
        }
    }

    // MARK: - Header / status

    private var header: some View {
        HStack(spacing: 10) {
            statusBadge
            Spacer()
            Text("\(goal.milestones.count > 0 ? "\(goal.milestones.filter(\.completed).count)/\(goal.milestones.count) milestones · " : "")"
                 + "created \(formattedDate(goal.createdAt.isoDatePrefix))")
                .font(Theme.font(12, .regular))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 20)
    }

    private var statusBadge: some View {
        let (icon, label, color): (String, String, Color) = {
            switch goal.status {
            case .active: return ("circle", "Active", Theme.textSecondary)
            case .achieved: return ("star.fill", "Achieved", Color(hex: "E6A800"))
            case .archived: return ("archivebox.fill", "Archived", Theme.textSecondary)
            }
        }()
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(Theme.font(11, .regular))
            Text(label)
                .font(Theme.font(12, .regular))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            if goal.status != .achieved {
                Button("Mark Achieved") {
                    Task { await setStatus(.achieved) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface)
                .clipShape(Capsule())
            }

            if goal.status == .active {
                Button("Archive") {
                    Task { await setStatus(.archived) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface)
                .clipShape(Capsule())
            } else {
                Button("Reactivate") {
                    Task { await setStatus(.active) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.accent.opacity(0.12))
                .clipShape(Capsule())
            }

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Goal-specific stats (distinct from the category-level streak)

    private var statsRow: some View {
        HStack(spacing: 12) {
            statTile(value: "\(heatmap?.totalProgressDays ?? 0)", label: "Total")
            statTile(value: "\(heatmap?.progressDaysThisWeek ?? 0)", label: "This Week")
            statTile(value: "\(heatmap?.progressDaysThisMonth ?? 0)", label: "This Month")
        }
        .padding(.horizontal, 20)
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.font(18))
                .foregroundStyle(Theme.textPrimary)
            Text(label)
                .font(Theme.font(11, .regular))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Activity heatmap

    private var heatmapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Activity")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)

            GoalActivityHeatmap(checkedInDates: Set(heatmap?.dates ?? []), accentColor: accentColor)
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    // MARK: - Milestones

    private var milestonesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Milestones")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                ForEach(Array(goal.milestones.enumerated()), id: \.element.id) { index, milestone in
                    milestoneRow(milestone, index: index)
                    Divider().padding(.leading, 16)
                }
                addMilestoneRow
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(isSavingMilestones ? 0.6 : 1)
            .disabled(isSavingMilestones)
            .padding(.horizontal, 20)
        }
    }

    private func milestoneRow(_ milestone: PersonalGoalMilestone, index: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                Task { await toggleMilestone(id: milestone.id) }
            } label: {
                ZStack {
                    Circle().fill(milestone.completed ? accentColor : Theme.surface)
                    Circle().strokeBorder(milestone.completed ? Color.clear : Theme.border, lineWidth: 1.5)
                    if milestone.completed {
                        Image(systemName: "checkmark")
                            .font(Theme.font(11, .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)

            Text(milestone.title)
                .font(Theme.font(15, .regular))
                .foregroundStyle(milestone.completed ? Theme.textSecondary : Theme.textPrimary)
                .strikethrough(milestone.completed)

            Spacer()

            VStack(spacing: 10) {
                Button {
                    Task { await moveMilestone(index: index, offset: -1) }
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(index == 0)
                Button {
                    Task { await moveMilestone(index: index, offset: 1) }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(index == goal.milestones.count - 1)
            }
            .font(Theme.font(10, .regular))
            .foregroundStyle(Theme.textSecondary.opacity(0.6))

            Button {
                Task { await removeMilestone(id: milestone.id) }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(Theme.textSecondary.opacity(0.4))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var addMilestoneRow: some View {
        HStack(spacing: 10) {
            TextField("Add a milestone", text: $newMilestoneTitle)
                .font(Theme.font(15, .regular))
                .onSubmit { Task { await addMilestone() } }
            Button {
                Task { await addMilestone() }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(newMilestoneTitle.trimmingCharacters(in: .whitespaces).isEmpty
                                      ? Theme.textSecondary.opacity(0.3) : accentColor)
            }
            .buttonStyle(.plain)
            .disabled(newMilestoneTitle.trimmingCharacters(in: .whitespaces).isEmpty || goal.milestones.count >= 10)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Progress history

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Progress History")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)
                .padding(.horizontal, 20)

            if checkIns.isEmpty {
                if !isLoadingHistory {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .font(Theme.font(29))
                            .foregroundStyle(Theme.textSecondary.opacity(0.4))
                        Text("No progress logged yet — it'll show up here once you do.")
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .padding(.horizontal, 20)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(checkIns.enumerated()), id: \.element.id) { index, checkIn in
                        checkInRow(checkIn)
                        if index < checkIns.count - 1 {
                            Divider().padding(.leading, 20)
                        }
                    }
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 20)

                if historyHasMore {
                    Button {
                        Task { await loadHistory(reset: false) }
                    } label: {
                        if isLoadingMoreHistory {
                            ProgressView()
                        } else {
                            Text("Load More")
                        }
                    }
                    .font(Theme.font(14, .regular))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func checkInRow(_ checkIn: PersonalGoalCheckIn) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formattedDate(checkIn.date))
                    .font(Theme.font(14, .regular))
                    .foregroundStyle(Theme.textPrimary)
                if let note = checkIn.note, !note.isEmpty {
                    Text(note)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2)
                } else {
                    Text("Logged, no note")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                        .italic()
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func formattedDate(_ isoDate: String) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: isoDate) else { return isoDate }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }

    // MARK: - Actions

    /// Mirrors this goal's new state both locally and into the shared cache
    /// PersonalGoalsSectionView reads from - see this view's doc comment.
    private func applyUpdate(_ updated: PersonalGoal) {
        goal = updated
        guard var cached = appState.cachedPersonalGoals,
              let idx = cached.firstIndex(where: { $0.goalId == updated.goalId }) else { return }
        cached[idx] = updated
        appState.cachedPersonalGoals = cached
    }

    private func setStatus(_ status: PersonalGoalStatus) async {
        do {
            let updated = try await PersonalGoalsAPI.shared.updateGoal(goalId: goal.goalId, status: status)
            applyUpdate(updated)
            if status == .achieved {
                showingCelebration = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateGoal(title: String, description: String?) async {
        do {
            let updated = try await PersonalGoalsAPI.shared.updateGoal(
                goalId: goal.goalId, title: title, description: description)
            applyUpdate(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveMilestones(_ milestones: [PersonalGoalMilestone]) async {
        guard !isSavingMilestones else { return }
        isSavingMilestones = true
        defer { isSavingMilestones = false }
        do {
            let updated = try await PersonalGoalsAPI.shared.updateGoal(goalId: goal.goalId, milestones: milestones)
            applyUpdate(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleMilestone(id: String) async {
        var milestones = goal.milestones
        guard let idx = milestones.firstIndex(where: { $0.id == id }) else { return }
        milestones[idx].completed.toggle()
        await saveMilestones(milestones)
    }

    private func removeMilestone(id: String) async {
        let milestones = goal.milestones.filter { $0.id != id }
        await saveMilestones(milestones)
    }

    private func moveMilestone(index: Int, offset: Int) async {
        var milestones = goal.milestones
        let target = index + offset
        guard milestones.indices.contains(index), milestones.indices.contains(target) else { return }
        milestones.swapAt(index, target)
        await saveMilestones(milestones)
    }

    private func addMilestone() async {
        let trimmed = newMilestoneTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, goal.milestones.count < 10 else { return }
        var milestones = goal.milestones
        milestones.append(PersonalGoalMilestone(id: UUID().uuidString, title: trimmed, completed: false))
        newMilestoneTitle = ""
        await saveMilestones(milestones)
    }

    private func loadHeatmap() async {
        if let fresh = try? await PersonalGoalsAPI.shared.getHeatmap(goalId: goal.goalId) {
            heatmap = fresh
        }
    }

    private func loadHistory(reset: Bool) async {
        if reset {
            isLoadingHistory = true
        } else {
            isLoadingMoreHistory = true
        }
        defer {
            isLoadingHistory = false
            isLoadingMoreHistory = false
        }
        let before = reset ? nil : historyNextBefore
        if let response = try? await PersonalGoalsAPI.shared.getHistory(goalId: goal.goalId, before: before) {
            checkIns = reset ? response.checkIns : checkIns + response.checkIns
            historyHasMore = response.hasMore
            historyNextBefore = response.nextBefore
        }
    }
}

private extension String {
    /// Just the "YYYY-MM-DD" portion of an ISO-8601 timestamp.
    var isoDatePrefix: String { String(prefix(10)) }
}
