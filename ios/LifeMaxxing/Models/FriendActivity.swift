import Foundation

/// One friend's completed category, shown in the Friends Activity Feed.
/// Deliberately text-only - no photo field exists here on purpose. Photos
/// belong exclusively to paid Community Groups now; see GymPhoto for the
/// Fitness check-in photo's own private, self-only history.
struct FriendActivity: Codable, Identifiable {
    var id: String { "\(sub)-\(completedAt)-\(categoryId.rawValue)" }
    let sub: String
    let username: String
    let categoryId: CategoryId
    let completedAt: String
    /// Only ever present for a FOCUS completion.
    let durationSeconds: Int?
}
