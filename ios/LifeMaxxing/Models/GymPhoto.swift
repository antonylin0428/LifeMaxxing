import Foundation

/// One of the caller's own past Fitness check-in photos. Only ever fetched
/// for the signed-in user themselves - GET /me/gym-photos takes no other
/// user's identifier, by design.
struct GymPhoto: Codable, Identifiable {
    var id: String { completedAt }
    let photoUrl: String
    let completedAt: String
    let xpAwarded: Int
}
