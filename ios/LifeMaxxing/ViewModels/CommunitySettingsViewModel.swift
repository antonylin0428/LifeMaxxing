import Foundation
import Observation

@Observable
@MainActor
final class CommunitySettingsViewModel {
    var goals: [CommunityGoalDraft] = []
    var members: [CommunityLeaderboardEntry] = []
    var editedName = ""
    var editedDescription = ""
    var isSaving = false
    var isLoading = false
    var saveError: String?
    var saveSuccess = false

    let communityId: String

    init(communityId: String) {
        self.communityId = communityId
    }

    var totalXP: Int {
        goals.reduce(0) { $0 + (Int($1.xpValue) ?? 10) }
    }

    var canSave: Bool {
        !editedName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        async let goalsTask = CommunitiesAPI.shared.getCommunityGoals(id: communityId)
        async let communityTask = CommunitiesAPI.shared.getCommunity(id: communityId)
        async let leaderboardTask = CommunitiesAPI.shared.getCommunityLeaderboard(id: communityId)
        if let fetched = try? await goalsTask {
            goals = fetched.map { CommunityGoalDraft(from: $0) }
        }
        if let c = try? await communityTask {
            editedName = c.name
            editedDescription = c.description ?? ""
        }
        if let lb = try? await leaderboardTask {
            members = lb.leaderboard
        }
    }

    func addGoal() {
        var draft = CommunityGoalDraft()
        draft.order = goals.count
        goals.append(draft)
    }

    func removeGoal(at offsets: IndexSet) {
        goals.remove(atOffsets: offsets)
    }

    func moveGoal(from source: IndexSet, to destination: Int) {
        goals.move(fromOffsets: source, toOffset: destination)
    }

    func save() async {
        guard canSave else { return }
        isSaving = true
        saveError = nil
        saveSuccess = false
        defer { isSaving = false }
        do {
            async let goalsTask = CommunitiesAPI.shared.updateCommunityGoals(id: communityId, goals: goals)
            async let communityTask = CommunitiesAPI.shared.updateCommunity(
                id: communityId, name: editedName, description: editedDescription)
            let (updatedGoals, _) = try await (goalsTask, communityTask)
            goals = updatedGoals.map { CommunityGoalDraft(from: $0) }
            saveSuccess = true
        } catch {
            guard !error.isCancellation else { return }
            saveError = error.localizedDescription
        }
    }
}
