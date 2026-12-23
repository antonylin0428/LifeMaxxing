import Foundation

enum PersonalGoalStatus: String, Codable {
    case active, achieved, archived
}

/// A single milestone on a goal - measures actual advancement toward the
/// objective, distinct from the daily progress log (which measures
/// consistency). Entirely optional; order is just array position, no
/// separate order field needed for a list this small.
struct PersonalGoalMilestone: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var completed: Bool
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
    var milestones: [PersonalGoalMilestone]
    /// The most recent date (any goal's own history, not just today) this
    /// goal was checked into - nil if it never has been. Drives "Last
    /// progress: 3 days ago" on the main list without a per-goal history
    /// fetch; "Progress logged today" is still derived from checkedInToday.
    let lastCheckInDate: String?
    let createdAt: String
    let updatedAt: String
    let checkedInToday: Bool
    /// Today's note, if any - only ever meaningful when checkedInToday is
    /// true. Surfaced here (not just in history) so the note sheet can
    /// pre-fill the existing note for editing without a second round-trip.
    let todayNote: String?

    var milestoneProgress: (completed: Int, total: Int)? {
        guard !milestones.isEmpty else { return nil }
        return (milestones.filter(\.completed).count, milestones.count)
    }
}

/// One day's progress log entry on one goal, from GET /me/goals/{goalId}/history.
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

/// Paginated - `hasMore`/`nextBefore` drive "load more" at the bottom of the
/// Progress History timeline rather than ever loading a goal's full history
/// in one shot.
struct PersonalGoalHistoryResponse: Decodable {
    let goalId: String
    let checkIns: [PersonalGoalCheckIn]
    let hasMore: Bool
    let nextBefore: String?
}

/// Every progress-log date for one goal (unpaginated - see
/// getPersonalGoalHeatmap's doc comment for why that's safe at this scale),
/// plus server-computed stats. Drives both the activity heatmap and the
/// goal detail page's stat row - deliberately separate from the category-
/// level streak (CategoryStat), which this is not.
struct PersonalGoalHeatmapResponse: Decodable {
    let goalId: String
    let dates: [String]
    let totalProgressDays: Int
    let progressDaysThisWeek: Int
    let progressDaysThisMonth: Int
    let lastProgressDate: String?
}

/// Mirrors POST/DELETE /me/goals/{goalId}/checkin. `reward` is only present
/// the moment logging progress actually earns the category's daily XP - the
/// first log across any of the user's goals that day - matching "1 or 5
/// goals logged = one XP reward." Every other log/undo returns nil here,
/// and the UI should only show XPRewardOverlay when it's non-nil.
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
