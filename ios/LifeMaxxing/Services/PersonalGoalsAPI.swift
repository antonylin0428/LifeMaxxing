import Foundation

private struct CreatePersonalGoalRequest: Encodable {
    let title: String
    let description: String?
}

/// nil for any field means "leave unchanged" - Codable omits nil optionals,
/// so an absent key never clears server state (same contract as
/// UpdateProfileRequest in ProfileAPI.swift).
private struct UpdatePersonalGoalRequest: Encodable {
    let title: String?
    let description: String?
    let status: String?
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

    func createGoal(title: String, description: String?) async throws -> PersonalGoal {
        let body = CreatePersonalGoalRequest(title: title, description: description)
        return try await APIClient.shared.request(path: "/me/goals", method: .post, body: body)
    }

    func updateGoal(
        goalId: String,
        title: String? = nil,
        description: String? = nil,
        status: PersonalGoalStatus? = nil
    ) async throws -> PersonalGoal {
        let body = UpdatePersonalGoalRequest(title: title, description: description, status: status?.rawValue)
        return try await APIClient.shared.request(path: "/me/goals/\(goalId)", method: .put, body: body)
    }

    func checkIn(goalId: String, note: String? = nil) async throws -> PersonalGoalCheckInResponse {
        let body = CheckInRequest(note: note)
        return try await APIClient.shared.request(path: "/me/goals/\(goalId)/checkin", method: .post, body: body)
    }

    func undoCheckIn(goalId: String) async throws -> PersonalGoalUndoCheckInResponse {
        try await APIClient.shared.request(path: "/me/goals/\(goalId)/checkin", method: .delete)
    }

    func getHistory(goalId: String) async throws -> [PersonalGoalCheckIn] {
        let response: PersonalGoalHistoryResponse = try await APIClient.shared.request(
            path: "/me/goals/\(goalId)/history", method: .get)
        return response.checkIns
    }
}
