import SwiftUI

/// The entire Personal Goals category screen - pulled out of
/// CategoryDetailView (which still owns Fitness/Focus/Screen Discipline)
/// so this feature's state is isolated and reasoned about on its own.
/// CategoryDetailView skips its shared hero/stats UI for this category and
/// renders this instead, replacing both with the compact header below.
///
/// `goals` reads and writes straight through to `appState.cachedPersonalGoals`
/// rather than a separate local array - that's what lets PersonalGoalDetailView
/// (archiving/achieving/editing/toggling milestones) reflect back here
/// instantly: both views observe the same `@Observable` property, so there's
/// nothing to propagate manually and no network round trip to wait on. A
/// background refresh still happens on appear, purely to reconcile with the
/// server (e.g. a stale cache after being signed out on another device).
struct PersonalGoalsSectionView: View {
    let categoryId: CategoryId
    var initialStat: CategoryStat?
    var onComplete: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @State private var stat: CategoryStat?
    @State private var pendingGoalIds: Set<String> = []
    @State private var showingCreateGoal = false
    @State private var loggingGoal: PersonalGoal?
    @State private var showingOtherGoals = false
    @State private var showingInfoPopover = false
    @State private var reward: CompleteTaskResult?
    @State private var errorMessage: String?

    private var goals: [PersonalGoal] {
        get { appState.cachedPersonalGoals ?? [] }
        nonmutating set { appState.cachedPersonalGoals = newValue }
    }

    private var activeGoals: [PersonalGoal] {
        goals.filter { $0.status == .active }.sorted { $0.order < $1.order }
    }
    private var otherGoals: [PersonalGoal] {
        goals.filter { $0.status != .active }.sorted { $0.updatedAt > $1.updatedAt }
    }
    private var atGoalLimit: Bool { activeGoals.count >= 5 }

    private var isCompletedToday: Bool {
        stat?.lastCompletedDate == Date().localDayString
    }
    private var progressedTodayCount: Int {
        activeGoals.filter(\.checkedInToday).count
    }

    var body: some View {
        VStack(spacing: 20) {
            header
            if goals.isEmpty {
                emptyState
            } else {
                goalsList
            }
            if !otherGoals.isEmpty {
                otherGoalsSection
                    .padding(.horizontal, 20)
            }
        }
        .padding(.bottom, 36 + Theme.tabBarClearance)
        .sheet(isPresented: $showingCreateGoal) {
            CreateEditPersonalGoalSheet(goal: nil) { title, description, milestones in
                Task { await createGoal(title: title, description: description, milestones: milestones) }
            }
        }
        .sheet(item: $loggingGoal) { goal in
            LogProgressSheet(
                goal: goal,
                onSave: { note in Task { await logProgress(goal, note: note) } },
                onUndo: goal.checkedInToday ? { Task { await undoProgress(goal) } } : nil
            )
        }
        .task {
            stat = initialStat
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            await loadGoals()
        }
        // Re-fires on every return to this screen, including popping back
        // from PersonalGoalDetailView - a cheap reconciliation pass on top
        // of the instant shared-cache propagation described above, not the
        // primary mechanism for it.
        .onAppear {
            Task { await loadGoals() }
        }
        .overlay {
            if let r = reward {
                XPRewardOverlay(result: r) { reward = nil }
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

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(categoryId.color)

                Image(systemName: categoryId.systemImageName)
                    .font(Theme.font(80))
                    .foregroundStyle(.black.opacity(0.07))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(14)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 3) {
                    Text(categoryId.displayName)
                        .font(Theme.font(22))
                        .foregroundStyle(Theme.ink)
                    Text("Small steps. Meaningful progress.")
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(Theme.ink.opacity(0.65))
                }
                .padding(18)
            }
            .frame(height: 104)

            HStack(spacing: 18) {
                Label("\(stat?.currentStreak ?? 0) day streak", systemImage: "flame.fill")
                    .foregroundStyle(Theme.textSecondary)
                if !activeGoals.isEmpty {
                    Text("\(progressedTodayCount) of \(activeGoals.count) progressed today")
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            .font(Theme.font(13, .regular))

            xpStatusLine
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var xpStatusLine: some View {
        HStack(spacing: 6) {
            Image(systemName: isCompletedToday ? "checkmark.circle.fill" : "circle")
                .font(Theme.font(13, .regular))
                .foregroundStyle(isCompletedToday ? Theme.accentGreen : Theme.textSecondary.opacity(0.5))
            Text(isCompletedToday ? "Today's Personal Goals XP earned!" : "Make progress on any goal to earn today's XP.")
                .font(Theme.font(13, .regular))
                .foregroundStyle(Theme.textSecondary)
            Button {
                showingInfoPopover = true
            } label: {
                Image(systemName: "info.circle")
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(Theme.textSecondary.opacity(0.6))
            }
            .popover(isPresented: $showingInfoPopover) {
                Text("The first goal you make progress on each day earns this category's XP. Checking in on more goals the same day won't earn extra - but different goals can keep the same streak going.")
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(16)
                    .frame(maxWidth: 280)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    // MARK: - Goals list

    private var goalsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("My Goals")
                    .font(Theme.font(17, .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button {
                    showingCreateGoal = true
                } label: {
                    Label("New Goal", systemImage: "plus")
                        .font(Theme.font(14, .regular))
                        .foregroundStyle(atGoalLimit ? Theme.textSecondary.opacity(0.4) : Theme.accent)
                }
                .disabled(atGoalLimit)
            }

            VStack(spacing: 0) {
                ForEach(activeGoals) { goal in
                    goalRow(goal)
                    if goal.id != activeGoals.last?.id {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)

            if atGoalLimit {
                Text("You have 5 active goals, the most at once - archive or mark one achieved to add another.")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 20)
    }

    private func goalRow(_ goal: PersonalGoal) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: PersonalGoalNavigationTarget(goal: goal)) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(goal.title)
                            .font(Theme.font(16, .regular))
                            .foregroundStyle(Theme.textPrimary)
                        statusLine(for: goal)
                        if let progress = goal.milestoneProgress {
                            milestoneIndicator(progress)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(Theme.font(12, .regular))
                        .foregroundStyle(Theme.textSecondary.opacity(0.4))
                }
            }
            .buttonStyle(.plain)

            goalActionButton(goal)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func statusLine(for goal: PersonalGoal) -> some View {
        if goal.checkedInToday {
            Text("✓ Progress logged today")
                .font(Theme.font(12))
                .foregroundStyle(Theme.accentGreen)
        } else if let label = PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: goal.lastCheckInDate, checkedInToday: goal.checkedInToday, today: Date().localDayString
        ) {
            Text(label)
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
        } else {
            Text("No progress logged yet")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary.opacity(0.7))
        }
    }

    private func milestoneIndicator(_ progress: (completed: Int, total: Int)) -> some View {
        HStack(spacing: 6) {
            Text("\(progress.completed) of \(progress.total) milestones")
                .font(Theme.font(11))
                .foregroundStyle(Theme.textSecondary)
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.border)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(categoryId.color)
                            .frame(width: geo.size.width * CGFloat(progress.completed) / CGFloat(max(progress.total, 1)))
                    }
            }
            .frame(width: 50, height: 4)
        }
        .padding(.top, 2)
    }

    private func goalActionButton(_ goal: PersonalGoal) -> some View {
        Button {
            loggingGoal = goal
        } label: {
            if pendingGoalIds.contains(goal.id) {
                ProgressView()
                    .scaleEffect(0.75)
                    .frame(width: 44, height: 28)
            } else if goal.checkedInToday {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Logged")
                }
                .font(Theme.font(12, .regular))
                .foregroundStyle(Theme.accentGreen)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.accentGreen.opacity(0.12))
                .clipShape(Capsule())
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("Log Progress")
                }
                .font(Theme.font(12, .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.accent.opacity(0.12))
                .clipShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .disabled(pendingGoalIds.contains(goal.id))
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "target")
                .font(Theme.font(33))
                .foregroundStyle(Theme.textSecondary.opacity(0.4))
            Text(categoryId.questPrompt)
                .font(Theme.font(15))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                showingCreateGoal = true
            } label: {
                Text("Add Goal")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 20)
    }

    // MARK: - Achieved & Archived

    private var otherGoalsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.spring(duration: 0.25)) { showingOtherGoals.toggle() }
            } label: {
                HStack {
                    Text("Achieved & Archived (\(otherGoals.count))")
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Image(systemName: showingOtherGoals ? "chevron.up" : "chevron.down")
                        .font(Theme.font(11, .regular))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if showingOtherGoals {
                VStack(spacing: 0) {
                    ForEach(otherGoals) { goal in
                        otherGoalRow(goal)
                        if goal.id != otherGoals.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func otherGoalRow(_ goal: PersonalGoal) -> some View {
        NavigationLink(value: PersonalGoalNavigationTarget(goal: goal)) {
            HStack(spacing: 12) {
                Image(systemName: goal.status == .achieved ? "star.fill" : "archivebox.fill")
                    .font(Theme.font(14, .regular))
                    .foregroundStyle(goal.status == .achieved ? Color(hex: "E6A800") : Theme.textSecondary.opacity(0.5))
                Text(goal.title)
                    .font(Theme.font(15, .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(Theme.font(11, .regular))
                    .foregroundStyle(Theme.textSecondary.opacity(0.4))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func loadGoals() async {
        if let fresh = try? await PersonalGoalsAPI.shared.listGoals() {
            goals = fresh
        }
    }

    private func createGoal(title: String, description: String?, milestones: [PersonalGoalMilestone]) async {
        do {
            let goal = try await PersonalGoalsAPI.shared.createGoal(title: title, description: description, milestones: milestones)
            goals.append(goal)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func logProgress(_ goal: PersonalGoal, note: String?) async {
        guard !pendingGoalIds.contains(goal.id) else { return }
        pendingGoalIds.insert(goal.id)
        defer { pendingGoalIds.remove(goal.id) }
        do {
            let response = try await PersonalGoalsAPI.shared.checkIn(goalId: goal.goalId, note: note)
            applyCheckInState(goalId: goal.goalId, checkedIn: response.checkedIn, note: response.note)
            if let newReward = response.reward {
                reward = newReward
                await refreshCategoryCompletionState()
                onComplete?()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func undoProgress(_ goal: PersonalGoal) async {
        guard !pendingGoalIds.contains(goal.id) else { return }
        pendingGoalIds.insert(goal.id)
        defer { pendingGoalIds.remove(goal.id) }
        do {
            let response = try await PersonalGoalsAPI.shared.undoCheckIn(goalId: goal.goalId)
            // Unlike logProgress, a patched-in-place lastCheckInDate can't be
            // reconstructed client-side here: the server may be reverting to
            // an earlier check-in date rather than clearing it, so a full
            // reload is needed to pick up the goal's real post-undo date.
            await loadGoals()
            if response.xpReconciled {
                await refreshCategoryCompletionState()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyCheckInState(goalId: String, checkedIn: Bool, note: String?) {
        guard let idx = goals.firstIndex(where: { $0.goalId == goalId }) else { return }
        let g = goals[idx]
        goals[idx] = PersonalGoal(
            goalId: g.goalId, title: g.title, description: g.description, status: g.status,
            order: g.order, milestones: g.milestones,
            lastCheckInDate: checkedIn ? Date().localDayString : g.lastCheckInDate,
            createdAt: g.createdAt, updatedAt: g.updatedAt,
            checkedInToday: checkedIn, todayNote: checkedIn ? note : nil)
    }

    /// Re-fetches the category's own stat (streak/XP, the "Today" tile) and
    /// keeps appState.completedTodayIds in sync with the real server state -
    /// needed both when logging progress just earned the day's XP and when
    /// an undo just reversed it back to incomplete.
    private func refreshCategoryCompletionState() async {
        if let fresh = try? await ProfileAPI.shared.getCategories()
            .first(where: { $0.categoryId == categoryId }) {
            stat = fresh
        }
        if isCompletedToday {
            appState.completedTodayIds.insert(categoryId)
        } else {
            appState.completedTodayIds.remove(categoryId)
        }
    }
}
