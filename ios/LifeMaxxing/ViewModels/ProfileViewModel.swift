import Foundation
import Observation

@Observable
@MainActor
final class ProfileViewModel: SessionCacheClearable {
    var user: User?
    var categories: [CategoryStat] = []
    var errorMessage: String?
    var isLoading = false

    // See DashboardViewModel's matching property for why this exists - a
    // load() superseded by clearSessionCache() must not write its result
    // once its await returns.
    private var generation = 0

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

    #if DEBUG
    func setMockCommunityAccess(_ hasCommunityAccess: Bool) async {
        errorMessage = nil
        do {
            try await ProfileAPI.shared.setMockCommunityAccess(hasCommunityAccess)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif
}
