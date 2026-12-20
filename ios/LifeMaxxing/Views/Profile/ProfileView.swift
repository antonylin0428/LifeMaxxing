import SwiftUI

struct ProfileView: View {
    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(AppState.self) private var appState
    @State private var viewModel = ProfileViewModel()

    @State private var selectedAchievement: Achievement?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                if viewModel.isLoading && viewModel.user == nil {
                    ProfileSkeletonView()
                } else {
                    VStack(spacing: 16) {
                        if let user = viewModel.user {
                            profileHeader(user: user)
                            statsRow(user: user)
                            achievementsSection(user: user)
                            streaksSection
                            settingsSection(user: user)
                        }
                        signOutButton
                        if let error = viewModel.errorMessage {
                            ErrorBanner(message: error)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 16 + Theme.tabBarClearance)
                }
            }
            .refreshable { await viewModel.load() }
        }
        .task {
            // See the matching comment in HomeView - registering here is
            // what lets AppState.clearSessionCaches() reach this view model
            // immediately on sign-out.
            appState.registerSessionCache(viewModel)
            await viewModel.load()
        }
        // Same pattern as LeaderboardView: every completion path
        // (CategoryDetailView's complete/submitFocusSession/submitWorkout/
        // submitScreenTime) already marks appState.completedTodayIds right
        // after a successful save, regardless of which tab it happened on -
        // reacting to that single shared signal is what keeps this screen's
        // XP/streak/rank from showing a stale snapshot from whenever it
        // first loaded. Without this, completing something on Home while
        // Profile sat mounted-but-unvisited in the background left Profile
        // showing the old totalXP until a manual pull-to-refresh.
        .onChange(of: appState.completedTodayIds) { _, _ in
            Task { await viewModel.load() }
        }
        // Separate from the completedTodayIds trigger above: a community
        // goal completion awards real XP but isn't one of the fixed
        // categories completedTodayIds can represent, so it needs its own
        // signal to keep this screen's totalXP from going stale too.
        .onChange(of: appState.xpDidChange) { _, _ in
            Task { await viewModel.load() }
        }
        // See the matching comment in HomeView - all 4 tabs stay mounted at
        // once, so .task never fires again just from switching tabs.
        // Without this, switching accounts in the same app session (no
        // relaunch) left this screen showing the previous account's profile.
        .onChange(of: appState.isSignedIn) { _, isSignedIn in
            guard isSignedIn else { return }
            Task { await viewModel.load() }
        }
        .navigationDestination(for: ShowMyCommunityList.self) { _ in
            MyCommunityListView()
        }
        .sheet(item: $selectedAchievement) { a in
            AchievementDetailSheet(achievement: a)
        }
    }

    // MARK: Header

    private func profileHeader(user: User) -> some View {
        VStack(spacing: 14) {
            avatarView(user: user)

            Text(user.username)
                .font(Theme.font(17))
                .foregroundStyle(Theme.textPrimary)

            HStack(spacing: 6) {
                Image(systemName: "trophy.fill")
                    .font(Theme.font(12, .regular))
                Text(user.rank.displayName)
                    .font(Theme.font(13, .regular))
            }
            .foregroundStyle(Color(hex: "7A3C10"))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.accent.opacity(0.18))
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .cardStyle()
    }

    @ViewBuilder
    private func avatarView(user: User) -> some View {
        if let urlString = user.avatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable()
                        .scaledToFill()
                        .frame(width: 80, height: 80)
                        .clipShape(Circle())
                default:
                    initialsCircle(user: user)
                }
            }
        } else {
            initialsCircle(user: user)
        }
    }

    private func initialsCircle(user: User) -> some View {
        ZStack {
            Circle()
                .fill(Color(hex: "E8E8E4"))
                .frame(width: 80, height: 80)
            Text(String(user.username.prefix(1)).uppercased())
                .font(Theme.font(33))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    // MARK: Achievements

    private func achievementsSection(user: User) -> some View {
        let achievements = Achievement.fromServerGrants(user.achievements)
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Achievements")
            AchievementsGrid(achievements: achievements) { a in
                selectedAchievement = a
            }
            .cardStyle()
        }
    }

    // MARK: Stats

    private func statsRow(user: User) -> some View {
        let bestStreak = viewModel.categories.map(\.currentStreak).max() ?? 0
        let activeCount = viewModel.categories.filter { $0.enabled != false }.count

        return HStack(spacing: 10) {
            StatTile(value: "\(user.totalXP)", label: "Total XP", color: Theme.accent.opacity(0.22))
            StatTile(value: "\(bestStreak)d", label: "Best Streak", color: Color(hex: "C8D8EC").opacity(0.7))
            StatTile(value: "\(activeCount)", label: "Active", color: Theme.surfaceSecondary)
        }
    }

    // MARK: Streaks

    private var streaksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Streaks")
            VStack(spacing: 8) {
                ForEach(viewModel.categories) { category in
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(category.categoryId.color.opacity(0.6))
                                .frame(width: 34, height: 34)
                            Image(systemName: category.categoryId.systemImageName)
                                .font(Theme.font(15, .regular))
                                .foregroundStyle(Theme.ink)
                        }

                        Text(category.categoryId.displayName)
                            .font(Theme.font(14, .regular))
                            .foregroundStyle(Theme.textPrimary)

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 3) {
                                Image(systemName: "flame.fill")
                                    .foregroundStyle(Theme.accent)
                                    .font(Theme.font(10))
                                Text("\(category.currentStreak)d")
                                    .font(Theme.font(13, .regular))
                                    .foregroundStyle(Theme.textPrimary)
                            }
                            Text("best: \(category.longestStreak)d")
                                .font(Theme.font(11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .padding(12)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.03), radius: 6, x: 0, y: 2)
                }
            }
        }
    }

    // MARK: Settings

    private func settingsSection(user: User) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Settings")

            VStack(spacing: 0) {
                NavigationLink {
                    ProfileSettingsView(user: user)
                        .onDisappear { Task { await viewModel.load() } }
                } label: {
                    SettingsRow(icon: "person.crop.circle", label: "Edit Profile")
                }

                Divider()
                    .padding(.horizontal, 16)

                NavigationLink {
                    CategorySetupView()
                } label: {
                    SettingsRow(icon: "slider.horizontal.3", label: "Category Settings")
                }

                Divider()
                    .padding(.horizontal, 16)

                // Joining is always free - only creating a new community
                // checks credits, and only once you actually tap Create
                // (see CreateCommunityView/CreateCommunityViewModel).
                NavigationLink(value: ShowMyCommunityList()) {
                    SettingsRow(icon: "person.3.fill", label: "Communities")
                }

                #if DEBUG
                Divider()
                    .padding(.horizontal, 16)

                Button {
                    Task { await viewModel.setMockCommunityAccess(true) }
                } label: {
                    SettingsRow(
                        icon: "wand.and.stars",
                        label: "DEBUG: Grant Community Credit (\(user.communityCreateCredits) now)"
                    )
                }
                #endif
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
        }
    }

    // MARK: Sign Out

    private var signOutButton: some View {
        Button {
            Task { await authViewModel.signOut() }
        } label: {
            Text("Sign Out")
                .font(Theme.font(17, .regular))
                .foregroundStyle(Color(hex: "FF4444"))
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(hex: "FF4444").opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(authViewModel.isLoading)
    }
}
