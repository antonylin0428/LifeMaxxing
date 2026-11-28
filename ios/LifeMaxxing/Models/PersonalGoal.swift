import Foundation

enum PersonalGoalStatus: String, Codable {
    case active, achieved, archived
}

/// Mirrors a goal item from GET /me/goals - a user-authored long-term goal,
/// distinct from the category's own daily streak/XP (CategoryStat, still
/// served by the existing /me/categories endpoint, untouched by this).
struct PersonalGoal: Codable, Identifiable, Hashable {
    var id: String { goalId }
    let goalId: String
    let title: String
    let description: String?
    let status: PersonalGoalStatus
    let order: Int
    let createdAt: String
    let updatedAt: String
    let checkedInToday: Bool
    /// Today's note, if any - only ever meaningful when checkedInToday is
    /// true. Surfaced here (not just in history) so the note sheet can
    /// pre-fill the existing note for editing without a second round-trip.
    let todayNote: String?
}

/// One day's check-in on one goal, from GET /me/goals/{goalId}/history.
struct PersonalGoalCheckIn: Codable, Identifiable {
    var id: String { date }
    let date: String
    let note: String?
    let createdAt: String
    let updatedAt: String
}

struct PersonalGoalsListResponse: Decodable {
    let goals: [PersonalGoal]
}

struct PersonalGoalHistoryResponse: Decodable {
    let goalId: String
    let checkIns: [PersonalGoalCheckIn]
}

/// Mirrors POST/DELETE /me/goals/{goalId}/checkin. `reward` is only present
/// the moment a check-in actually earns the category's daily XP - the first
/// check-in across any of the user's goals that day - matching "1 or 5
/// goals checked in = one XP reward." Every other check-in/undo returns nil
/// here, and the UI should only show XPRewardOverlay when it's non-nil.
struct PersonalGoalCheckInResponse: Decodable {
    let goalId: String
    let date: String
    let note: String?
    let checkedIn: Bool
    let reward: CompleteTaskResult?
}

struct PersonalGoalUndoCheckInResponse: Decodable {
    let goalId: String
    let date: String
    let checkedIn: Bool
    let xpReconciled: Bool
}
