import SwiftUI

/// Navigation value for pushing a category's detail screen - see
/// CommunityGoalNavigationTarget's doc comment (Models/CommunityGoal.swift) for why this
/// wrapper + top-level .navigationDestination(for:) pattern is required instead of
/// NavigationLink(destination:): CategoryDetailView owns substantial @State (timers,
/// photo picker, goal editing), so it must never be eagerly reconstructed on re-render.
struct CategoryNavigationTarget: Hashable {
    let categoryId: CategoryId
}

/// Dashboard — all XP/rank/streak values sourced from the server.
/// Nothing is computed or guessed client-side.
struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var viewModel = DashboardViewModel()

    var body: some View {
        ScrollView(showsIndicators: false) {
            if viewModel.isLoading && viewModel.user == nil {
                HomeSkeletonView()
            } else {
                VStack(spacing: 28) {
                    header
                    heroCard
                    weekStrip
                    if isFirstWinPending {
                        firstWinCard
                    }
                    questsSection
                    achievementsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 36 + Theme.tabBarClearance)
            }
        }
        .lmBackground()
        .navigationDestination(for: CategoryNavigationTarget.self) { target in
            let stat = viewModel.categories.first { $0.categoryId == target.categoryId }
            CategoryDetailView(categoryId: target.categoryId, initialStat: stat) {
                Task { await viewModel.load() }
            }
        }
        .navigationDestination(for: PersonalGoalNavigationTarget.self) { target in
            PersonalGoalDetailView(goal: target.goal)
        }
        .refreshable { await viewModel.load() }
        .task {
            // Registering here (not in an initializer - @Environment isn't
            // readable until the view's body/task runs) is what lets
            // AppState.clearSessionCaches() reach this view model the
            // instant sign-out happens, instead of only ever being reset by
            // the next sign-in's reload below.
            appState.registerSessionCache(viewModel)
            Analytics.shared.logOnce(.homeFirstView)
            await viewModel.load()
            appState.completedTodayIds = Set(viewModel.categories.filter { viewModel.isCompletedToday($0) }.map(\.categoryId))
            // Fire-and-forget: warms appState.cachedPersonalGoals so that by
            // the time someone actually taps into the category, it's
            // already instant like every other category's dashboard-sourced
            // stats are - see CategoryDetailView's use of this cache.
            if appState.cachedPersonalGoals == nil {
                Task { appState.cachedPersonalGoals = try? await PersonalGoalsAPI.shared.listGoals() }
            }
        }
        .onAppear {
            if viewModel.user != nil {
                Task {
                    await viewModel.load()
                    appState.completedTodayIds = Set(viewModel.categories.filter { viewModel.isCompletedToday($0) }.map(\.categoryId))
                }
            }
        }
        // All 4 tabs stay mounted at once (see MainTabView) with a constant
        // offset, not actually removed/re-added to the hierarchy - .onAppear
        // above never fires again just from switching tabs, so signing out
        // of one account and into another in the same app session (no
        // relaunch) left this dashboard showing the PREVIOUS account's
        // user/categories/streak under the new account's chrome. Reacting
        // to isSignedIn becoming true - which every sign-in path flips
        // fresh after a sign-out sets it false - is what actually catches
        // an account switch, regardless of which tab happens to be mounted.
        .onChange(of: appState.isSignedIn) { _, isSignedIn in
            guard isSignedIn else { return }
            Task {
                await viewModel.load()
                appState.completedTodayIds = Set(viewModel.categories.filter { viewModel.isCompletedToday($0) }.map(\.categoryId))
            }
        }
        // Bumped by every XP-awarding success anywhere in the app, including
        // community goal completions (not one of the fixed categories
        // completedTodayIds above can represent) - without this, completing
        // a community goal on another tab left this dashboard's totalXP
        // stale until a manual pull-to-refresh.
        .onChange(of: appState.xpDidChange) { _, _ in
            Task {
                await viewModel.load()
                appState.completedTodayIds = Set(viewModel.categories.filter { viewModel.isCompletedToday($0) }.map(\.categoryId))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let error = viewModel.errorMessage {
                ErrorBanner(message: error)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
        }
    }

    // MARK: - First Win

    /// True until the account has its first server-confirmed completion.
    /// Read entirely from server state (total XP and per-category completion
    /// dates) - nothing here is inferred from a local flag, so it clears the
    /// moment the backend confirms the first goal and never reappears.
    private var isFirstWinPending: Bool {
        guard let user = viewModel.user else { return false }
        guard user.totalXP == 0 else { return false }
        return viewModel.categories.allSatisfy { $0.lastCompletedDate == nil }
    }

    private var firstWinCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your first level starts now")
                    .font(Theme.font(21))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Complete one goal to earn your first XP and start building momentum.")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Points at the category they picked during onboarding, and opens
            // the ordinary detail screen - the same one every existing user
            // completes goals from. No shortcut, no separate task system.
            if let focus = viewModel.user?.primaryFocusCategory {
                NavigationLink(value: CategoryNavigationTarget(categoryId: focus)) {
                    HStack(spacing: 10) {
                        Image(systemName: focus.systemImageName)
                            .font(Theme.font(15, .regular))
                        Text("Start with \(focus.displayName)")
                            .font(Theme.font(15))
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(Theme.font(13, .regular))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(Theme.ink)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens \(focus.displayName) so you can complete today's goal")
            } else {
                Text("Pick any goal below to get started.")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: - Header

    private var headerInitialsCircle: some View {
        ZStack {
            Circle()
                .fill(Theme.surfaceSecondary)
                .frame(width: 46, height: 46)
            Text(String((viewModel.user?.username ?? "?").prefix(1)).uppercased())
                .font(Theme.font(19))
                .foregroundStyle(Theme.ink)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            // Avatar
            Group {
                if let urlString = viewModel.user?.avatarUrl, let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable()
                                .scaledToFill()
                                .frame(width: 46, height: 46)
                                .clipShape(Circle())
                        default:
                            headerInitialsCircle
                        }
                    }
                } else {
                    headerInitialsCircle
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Hello, \(viewModel.user?.username ?? "there")")
                    .font(Theme.font(15))
                    .foregroundStyle(Theme.textPrimary)
                Text(Self.todayLabel)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.leading, 10)

            Spacer()

            // Streak pill
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.accent)
                Text("\(viewModel.bestCurrentStreak)")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textPrimary)
            }
            .frame(width: 46, height: 46)
            .background(Theme.accent.opacity(0.12))
            .clipShape(Circle())
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        let rank    = viewModel.user?.rank ?? .lowTierNormie1
        let totalXP = viewModel.user?.totalXP ?? 0
        let next    = rank.next

        let progress: Double = {
            guard let next else { return 1.0 }
            let span = max(next.xpRequired - rank.xpRequired, 1)
            return Double(min(max(totalXP - rank.xpRequired, 0), span)) / Double(span)
        }()

        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Theme.surface)

            // Mountain illustration (top-right) - stays behind the mascot
            // for every rank, Chud tier included, rather than being
            // replaced by it.
            GeometryReader { geo in
                ZStack(alignment: .topTrailing) {
                    // Mountain canvas
                    Canvas { ctx, size in
                        var far = Path()
                        far.move(to: CGPoint(x: 0, y: size.height))
                        far.addLine(to: CGPoint(x: size.width * 0.28, y: size.height * 0.30))
                        far.addLine(to: CGPoint(x: size.width * 0.55, y: size.height * 0.54))
                        far.addLine(to: CGPoint(x: size.width * 0.78, y: size.height * 0.28))
                        far.addLine(to: CGPoint(x: size.width, y: size.height * 0.52))
                        far.addLine(to: CGPoint(x: size.width, y: size.height))
                        far.closeSubpath()
                        ctx.fill(far, with: .color(.black.opacity(0.04)))
                        ctx.stroke(far, with: .color(.black.opacity(0.09)), lineWidth: 1.2)

                        var near = Path()
                        near.move(to: CGPoint(x: 0, y: size.height))
                        near.addLine(to: CGPoint(x: size.width * 0.35, y: size.height * 0.55))
                        near.addLine(to: CGPoint(x: size.width * 0.6, y: size.height * 0.72))
                        near.addLine(to: CGPoint(x: size.width, y: size.height * 0.62))
                        near.addLine(to: CGPoint(x: size.width, y: size.height))
                        near.closeSubpath()
                        ctx.fill(near, with: .color(Color(hex: "E8916A").opacity(0.10)))
                    }
                    .frame(width: geo.size.width * 0.62, height: 114)
                    .offset(y: geo.size.height - 114)
                }
            }
            .allowsHitTesting(false)

            // Mascot (top-right, in front of the mountains) - every rank
            // tier now has its own pose, sized and placed identically so
            // ranking up never shifts the layout, just the character.
            ZStack(alignment: .bottom) {
                // Soft ground shadow, matching the reference art's
                // flattened ellipse under the mascot's feet. Only the Chud
                // pose needs this drawn in code - every other pose's source
                // art already has its own shadow baked in. Wider and taller
                // than the mascot's own footprint so its curve still has
                // real height out where the body's rounded sides lift away
                // from the feet - a same-width ellipse tapers to ~0 height
                // at exactly that point, which is what read as a gap
                // (floating) before.
                if rank.mascotNeedsCodeDrawnShadow {
                    Ellipse()
                        .fill(Color(hex: "C9A98A").opacity(0.35))
                        .frame(width: 104, height: 24)
                        .offset(y: 4)
                }
                Image(rank.mascotImageName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: rank.mascotNeedsCodeDrawnShadow ? 88 : 104)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, 34)
            .padding(.trailing, 32)
            .allowsHitTesting(false)

            // Content
            VStack(alignment: .leading, spacing: 14) {
                // Rank badge
                HStack(spacing: 5) {
                    Image(systemName: "trophy.fill")
                        .font(Theme.font(11, .regular))
                    Text(rank.displayName.uppercased())
                        .font(Theme.font(11))
                        .tracking(0.4)
                        .lineLimit(1)
                }
                .foregroundStyle(Color(hex: "7A3C10"))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.accent.opacity(0.18))
                .clipShape(Capsule())

                // Title
                Text("Daily Goals")
                    .font(Theme.font(33))
                    .foregroundStyle(Theme.textPrimary)

                // XP bar
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("\(totalXP) XP total")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if let next {
                            HStack(spacing: 3) {
                                Text("→").foregroundStyle(Theme.accent)
                                Text(next.displayName).foregroundStyle(Theme.textSecondary)
                            }
                            .font(Theme.font(12))
                            .lineLimit(1)
                        } else {
                            Text("Max rank ✦")
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.surfaceSecondary).frame(height: 6)
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: max(geo.size.width * CGFloat(progress), 8), height: 6)
                        }
                    }
                    .frame(height: 6)
                }
            }
            .padding(24)
        }
        .frame(height: 252)
        .shadow(color: .black.opacity(0.05), radius: 14, x: 0, y: 5)
    }

    // MARK: - Week Strip

    private var weekStrip: some View {
        let days = Self.currentWeek()
        let cal  = Calendar.current
        let today = cal.startOfDay(for: Date())

        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                let num = cal.component(.day, from: day)
                let abbr = Self.dayAbbr(day)

                VStack(spacing: 6) {
                    Text(abbr)
                        .font(Theme.font(12, .regular))
                        .foregroundStyle(isToday ? Theme.accent : Theme.textSecondary)

                    ZStack {
                        Circle()
                            .fill(isToday ? Theme.accent : Color.clear)
                            .frame(width: 34, height: 34)
                        Text("\(num)")
                            .font(.system(size: 14, weight: isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? .white : Theme.textPrimary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 3)
    }

    // MARK: - Quests (bento grid)

    private var questsSection: some View {
        // localCategoryIds is always the authoritative list of which categories
        // to show (required always included). API stats enrich cards with
        // streak/completion info when available.
        let ids = appState.localCategoryIds

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Today's Quests")
                    .font(Theme.font(17))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            .overlay(alignment: .bottomLeading) {
                Rectangle()
                    .fill(Theme.accent)
                    .frame(width: 32, height: 2)
                    .offset(y: 4)
            }

            if let first = ids.first {
                NavigationLink(value: CategoryNavigationTarget(categoryId: first)) {
                    questCard(first, large: true)
                }
                .buttonStyle(.plain)
            }

            let rest = ids.dropFirst()
            if !rest.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(Array(rest), id: \.id) { cat in
                        NavigationLink(value: CategoryNavigationTarget(categoryId: cat)) {
                            questCard(cat, large: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func questCard(_ categoryId: CategoryId, large: Bool) -> some View {
        let done = appState.completedTodayIds.contains(categoryId)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ZStack {
                    Circle()
                        .fill(Theme.surface)
                        .frame(width: 38, height: 38)
                    Image(systemName: categoryId.systemImageName)
                        .font(.system(size: 14, weight: .light))
                        .foregroundStyle(Theme.ink.opacity(0.75))
                }

                Spacer()

                if done {
                    Image(systemName: "checkmark")
                        .font(Theme.font(13, .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Spacer(minLength: 10)

            Text(categoryId.displayName)
                .font(.system(size: large ? 20 : 17, weight: .light))
                .foregroundStyle(Theme.textPrimary)
                .opacity(done ? 0.5 : 1)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: large ? 120 : 96)
        .background(categoryId.color.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var emptyQuestState: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.surface)
                .frame(height: 130)
            VStack(spacing: 8) {
                Image(systemName: "moon.zzz.fill")
                    .font(Theme.font(29))
                    .foregroundStyle(Theme.textSecondary)
                Text("No quests loaded")
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Achievements

    private var achievementsSection: some View {
        let unlockedCount = viewModel.achievements.filter(\.isUnlocked).count

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Achievements")
                    .font(Theme.font(17))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(unlockedCount)/\(viewModel.achievements.count)")
                    .font(Theme.font(12, .regular))
                    .foregroundStyle(Theme.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.achievements) { achievement in
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(achievement.isUnlocked
                                          ? Theme.accent.opacity(0.18)
                                          : Theme.surface)
                                    .frame(width: 52, height: 52)
                                    .shadow(color: .black.opacity(achievement.isUnlocked ? 0.07 : 0.03),
                                            radius: 6, x: 0, y: 2)
                                Image(systemName: achievement.iconName)
                                    .font(Theme.font(21, .regular))
                                    .foregroundStyle(achievement.isUnlocked
                                                     ? Color(hex: "7A5C00")
                                                     : Theme.textSecondary)
                            }
                            .opacity(achievement.isUnlocked ? 1 : 0.38)

                            Text(achievement.title)
                                .font(Theme.font(10, .regular))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(width: 52)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: - Helpers

    private static var todayLabel: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMM."
        return f.string(from: Date())
    }

    private static func currentWeek() -> [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today)
        guard let start = cal.date(byAdding: .day, value: -(weekday - 1), to: today) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private static func dayAbbr(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return String(f.string(from: date).prefix(2))
    }
}