import Foundation
import Observation

@Observable
@MainActor
final class LeaderboardViewModel: SessionCacheClearable {
    var entries: [LeaderboardEntry] = []
    var activities: [FriendActivity] = []
    var errorMessage: String?
    var isLoading = false
    var isFeedLoading = false

    // See DashboardViewModel's matching property for why this exists - a
    // load() superseded by clearSessionCache() must not write its result
    // once its await returns.
    private var generation = 0

    func load() async {
        generation += 1
        let myGeneration = generation
        isLoading = true
        isFeedLoading = true
        errorMessage = nil
        defer {
            if myGeneration == generation {
                isLoading = false
                isFeedLoading = false
            }
        }
        async let entriesFetch = FriendsAPI.shared.leaderboard()
        async let activitiesFetch = FeedAPI.shared.getFriendsActivity()
        do {
            let fetchedEntries = try await entriesFetch
            guard myGeneration == generation else { return }
            entries = fetchedEntries
        } catch {
            if !error.isCancellation, myGeneration == generation {
                errorMessage = error.localizedDescription
            }
        }
        // Friend activity failing shouldn't block/replace the (separately
        // error-handled) leaderboard above - matches the previous behavior
        // of LeaderboardView's standalone loadFeed().
        if let fetchedActivities = try? await activitiesFetch, myGeneration == generation {
            activities = fetchedActivities
        }
    }

    func clearSessionCache() {
        generation += 1
        entries = []
        activities = []
        errorMessage = nil
        isLoading = false
        isFeedLoading = false
    }
}
