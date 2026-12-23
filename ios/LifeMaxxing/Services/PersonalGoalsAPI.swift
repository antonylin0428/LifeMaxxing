import Foundation

private struct CreatePersonalGoalRequest: Encodable {
    let title: String
    let description: String?
    let milestones: [PersonalGoalMilestone]?
}

/// nil for any field means "leave unchanged" - Codable omits nil optionals,
/// so an absent key never clears server state (same contract as
/// UpdateProfileRequest in ProfileAPI.swift).
private struct UpdatePersonalGoalRequest: Encodable {
    let title: String?
    let description: String?
    let status: String?
    let milestones: [PersonalGoalMilestone]?
}

private struct CheckInRequest: Encodable {
    let note: String?
}

struct PersonalGoalsAPI {
    static let shared = PersonalGoalsAPI()

    func listGoals() async throws -> [PersonalGoal] {
        let response: PersonalGoalsListResponse = try await APIClient.shared.request(path: "/me/goals", method: .get)
        return response.goals
    }

    func createGoal(title: String, description: String?, milestones: [PersonalGoalMilestone] = []) async throws -> PersonalGoal {
        let body = CreatePersonalGoalRequest(title: title, description: description, milestones: milestones)
        return try await APIClient.shared.request(path: "/me/goals", method: .post, body: body)
    }

    func updateGoal(
        goalId: String,
        title: String? = nil,
        description: String? = nil,
        status: PersonalGoalStatus? = nil,
        milestones: [PersonalGoalMilestone]? = nil
    ) async throws -> PersonalGoal {
        let body = UpdatePersonalGoalRequest(
            title: title, description: description, status: status?.rawValue, milestones: milestones)
        return try await APIClient.shared.request(path: "/me/goals/\(goalId)", method: .put, body: body)
    }

    func checkIn(goalId: String, note: String? = nil) async throws -> PersonalGoalCheckInResponse {
        let body = CheckInRequest(note: note)
        return try await APIClient.shared.request(path: "/me/goals/\(goalId)/checkin", method: .post, body: body)
    }

    func undoCheckIn(goalId: String) async throws -> PersonalGoalUndoCheckInResponse {
        try await APIClient.shared.request(path: "/me/goals/\(goalId)/checkin", method: .delete)
    }

    /// `before` pages backward through older entries - pass the previous
    /// page's `nextBefore` to load more, omit it for the first page.
    func getHistory(goalId: String, before: String? = nil) async throws -> PersonalGoalHistoryResponse {
        var path = "/me/goals/\(goalId)/history"
        if let before { path += "?before=\(before)" }
        return try await APIClient.shared.request(path: path, method: .get)
    }

    func getHeatmap(goalId: String) async throws -> PersonalGoalHeatmapResponse {
        try await APIClient.shared.request(path: "/me/goals/\(goalId)/heatmap", method: .get)
    }
}
