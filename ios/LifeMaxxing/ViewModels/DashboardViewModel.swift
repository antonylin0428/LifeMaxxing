import Foundation
import Observation

@Observable
@MainActor
final class DashboardViewModel: SessionCacheClearable {
    var user: User?
    var categories: [CategoryStat] = []
    var errorMessage: String?
    var isLoading = false

    // Bumped on every load() and by clearSessionCache() - a load whose
    // generation no longer matches by the time its await returns has been
    // superseded (most importantly, by a sign-out) and must not write its
    // result, even though the fetch itself wasn't cancelled.
    private var generation = 0

    var achievements: [Achievement] { Achievement.fromServerGrants(user?.achievements) }

    /// The dashboard shows one streak badge, but streaks are tracked
    /// per-category server-side. Surface the best currently-active streak.
    var bestCurrentStreak: Int {
        categories.map(\.currentStreak).max() ?? 0
    }

    func load() async {
        generation += 1
        let myGeneration = generation
        isLoading = true
        errorMessage = nil
        defer { if myGeneration == generation { isLoading = false } }
        do {
            async let userFetch = ProfileAPI.shared.getMe()
            async let categoriesFetch = ProfileAPI.shared.getCategories()
            let fetchedUser = try await userFetch
            let fetchedCategories = try await categoriesFetch
            guard myGeneration == generation else { return }
            user = fetchedUser
            categories = fetchedCategories
        } catch {
            if error.isCancellation { return }
            guard myGeneration == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func clearSessionCache() {
        generation += 1
        user = nil
        categories = []
        errorMessage = nil
        isLoading = false
    }

    func isCompletedToday(_ category: CategoryStat) -> Bool {
        guard let lastCompletedDate = category.lastCompletedDate else { return false }
        return lastCompletedDate == Date().localDayString
    }
}
