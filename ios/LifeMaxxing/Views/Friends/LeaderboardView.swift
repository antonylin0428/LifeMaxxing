import SwiftUI

/// Navigation markers - see CommunityGoalNavigationTarget's doc comment
/// (Models/CommunityGoal.swift) for why these exist instead of pushing via
/// NavigationLink(destination:).
struct ShowFriendsList: Hashable {}
struct ShowAddFriend: Hashable {}

struct LeaderboardView: View {
    @Environment(AppState.self) private var appState
    @State private var viewModel = LeaderboardViewModel()

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                if viewModel.isLoading && viewModel.entries.isEmpty {
                    LeaderboardSkeletonView()
                } else {
                    VStack(spacing: 0) {
                        // Leaderboard section
                        sectionHeader("Leaderboard")
                        VStack(spacing: 8) {
                            ForEach(Array(viewModel.entries.enumerated()), id: \.element.id) { index, entry in
                                leaderboardRow(rank: index + 1, entry: entry)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)

                        // Friend Activity section - text-only completion
                        // notifications. Photos are exclusive to paid
                        // Community Groups now (see CommunityDetailView).
                        sectionHeader("Friend Activity")
                        friendActivityFeed
                            .padding(.horizontal, 20)
                            .padding(.bottom, 36 + Theme.tabBarClearance)
                    }
                    .padding(.top, 8)
                }
            }
            .refreshable {
                await viewModel.load()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ShowFriendsList()) {
                    Image(systemName: "person.2.fill")
                        .font(Theme.font(17, .regular))
                }
            }
        }
        .task {
            // See the matching comment in HomeView - registering here is
            // what lets AppState.clearSessionCaches() reach this view model
            // immediately on sign-out.
            appState.registerSessionCache(viewModel)
            await viewModel.load()
        }
        // All 4 tabs stay mounted at once in this app (see MainTabView) -
        // .task only runs once, on first appearance, so it never re-fires
        // just from switching back to this tab. Every completion path
        // (CategoryDetailView's complete/submitFocusSession/submitWorkout/
        // submitScreenTime) already marks appState.completedTodayIds right
        // after a successful save, regardless of which tab it happened on -
        // reacting to that single shared signal is what actually keeps this
        // screen from showing a stale snapshot from whenever it first loaded.
        .onChange(of: appState.completedTodayIds) { _, _ in
            Task { await viewModel.load() }
        }
        // Separate from the onChange above: a community goal completion
        // awards real XP but isn't one of the fixed categories
        // completedTodayIds can represent, so it needs its own signal to
        // keep rankings here from going stale too.
        .onChange(of: appState.xpDidChange) { _, _ in
            Task { await viewModel.load() }
        }
        // Separate from the onChange above: completedTodayIds happening to
        // match between two accounts would mean that one never fires, so
        // switching accounts needs its own explicit, guaranteed trigger.
        .onChange(of: appState.isSignedIn) { _, isSignedIn in
            guard isSignedIn else { return }
            Task { await viewModel.load() }
        }
        .navigationDestination(for: ShowFriendsList.self) { _ in
            FriendsListView()
        }
        .navigationDestination(for: ShowAddFriend.self) { _ in
            AddFriendView()
        }
        .navigationDestination(for: UserProfileNavigationTarget.self) { target in
            UserProfileView(sub: target.sub, initialUsername: target.initialUsername)
        }
        .safeAreaInset(edge: .bottom) {
            if let error = viewModel.errorMessage {
                ErrorBanner(message: error)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(14))
            .foregroundStyle(Theme.textSecondary)
            .textCase(.uppercase)
            .tracking(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
    }

    @ViewBuilder
    private var friendActivityFeed: some View {
        if viewModel.isFeedLoading && viewModel.activities.isEmpty {
            FeedSkeletonView()
        } else if viewModel.activities.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "bolt.heart")
                    .font(Theme.font(37))
                    .foregroundStyle(Theme.textSecondary.opacity(0.5))
                Text("Nothing yet — completed goals from you and your friends show up here.")
                    .font(Theme.font(15))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            VStack(spacing: 0) {
                // Flat on the page background rather than a card - the
                // divider is indented to start under the text column (not
                // the avatar), matching the reference's look.
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.activities.enumerated()), id: \.element.id) { index, activity in
                        activityRow(activity)
                        if index < viewModel.activities.count - 1 {
                            // A neutral gray rather than Theme.border - that
                            // warm cream tone is too close to this screen's
                            // equally-warm page background to read once the
                            // divider isn't sitting on a white card anymore.
                            // Darker than a literal reference-image sample
                            // (DCD7D8) turned out to be once it was rendered -
                            // that read as barely-there against the page.
                            Divider()
                                .overlay(Color(hex: "AFA9A7"))
                                .padding(.leading, Self.activityAvatarSize + Self.activityRowSpacing)
                        }
                    }
                }

                communitiesHint
            }
        }
    }

    private static let activityAvatarSize: CGFloat = 44
    private static let activityRowSpacing: CGFloat = 14

    private func activityRow(_ activity: FriendActivity) -> some View {
        NavigationLink(value: UserProfileNavigationTarget(sub: activity.sub, initialUsername: activity.username)) {
            HStack(alignment: .top, spacing: Self.activityRowSpacing) {
                Circle()
                    .fill(Color(hex: "E8E8E4"))
                    .frame(width: Self.activityAvatarSize, height: Self.activityAvatarSize)
                    .overlay(
                        Text(String(activity.username.prefix(1)).uppercased())
                            .font(Theme.font(17))
                            .foregroundStyle(Theme.ink)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    (
                        Text(activity.username).fontWeight(.semibold)
                        + Text(" completed ")
                        + Text(activityLabel(activity))
                    )
                    .font(Theme.font(15, .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        Image(systemName: activity.categoryId.systemImageName)
                            .font(Theme.font(10, .regular))
                            .foregroundStyle(Theme.textSecondary)
                        Text(activity.categoryId.displayName)
                        Text("·")
                        Text(timeAgo(activity.completedAt))
                    }
                    .font(Theme.font(12, .regular))
                    .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 16)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func activityLabel(_ activity: FriendActivity) -> String {
        guard activity.categoryId == .focus, let seconds = activity.durationSeconds, seconds > 0 else {
            return "a \(activity.categoryId.displayName) goal"
        }
        let minutes = max(1, seconds / 60)
        return "a \(minutes)m Focus session"
    }

    /// Non-intrusive, text-only - progress photos stay exclusive to paid
    /// Community Groups, this just points there for anyone who wants that.
    private var communitiesHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(Theme.font(12, .regular))
            Text("Want to share progress photos with your community? Explore Communities.")
                .font(Theme.font(12, .regular))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.top, 14)
        .padding(.horizontal, 4)
    }

    private func timeAgo(_ iso: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else {
            return ""
        }
        let seconds = Int(-date.timeIntervalSinceNow)
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(seconds / 60)m ago" }
        if seconds < 86400 { return "\(seconds / 3600)h ago" }
        return "\(seconds / 86400)d ago"
    }

    private func leaderboardRow(rank: Int, entry: LeaderboardEntry) -> some View {
        let rowContent = HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(rankBadgeColor(rank: rank))
                    .frame(width: 36, height: 36)
                Text("#\(rank)")
                    .font(Theme.font(13))
                    .foregroundStyle(rank <= 3 ? .white : Theme.textSecondary)
            }

            Circle()
                .fill(Color(hex: "E8E8E4"))
                .frame(width: 40, height: 40)
                .overlay(
                    Text(String(entry.username.prefix(1)).uppercased())
                        .font(Theme.font(17))
                        .foregroundStyle(Theme.ink)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.username)
                    .font(.system(size: 13, weight: entry.isMe ? .bold : .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(entry.rank.displayName)
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                Text("\(entry.totalXP)")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textPrimary)
                Text("XP")
                    .font(Theme.font(10, .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .background(entry.isMe ? Theme.accent.opacity(0.10) : Theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(entry.isMe ? Theme.accent.opacity(0.4) : .clear, lineWidth: 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)

        if entry.isMe {
            return AnyView(rowContent)
        } else {
            return AnyView(
                NavigationLink(value: UserProfileNavigationTarget(sub: entry.sub, initialUsername: entry.username)) {
                    rowContent
                }
                .buttonStyle(.plain)
            )
        }
    }

    private func rankBadgeColor(rank: Int) -> Color {
        switch rank {
        case 1: return Color(hex: "FFD700")
        case 2: return Color(hex: "C0C0C0")
        case 3: return Color(hex: "CD7F32")
        default: return Theme.surfaceSecondary
        }
    }
}
