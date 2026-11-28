import Foundation

/// Mirrors the GET /me response. Every field here is server-computed -
/// there is no client-side path that writes totalXP or rank back.
struct User: Codable, Identifiable {
    var id: String { username }
    let username: String
    let email: String
    let totalXP: Int
    let rank: Rank
    let rankIndex: Int
    let activeDaysLast30: Int
    /// Set to true once the user has ever bought a community-creation credit.
    /// Does NOT mean they have one available right now - see communityCreateCredits.
    let hasCommunityAccess: Bool
    /// Remaining community-creation credits (consumable StoreKit purchase,
    /// one community per credit). 0 means they can still JOIN communities
    /// freely, just not create a new one until they buy another credit.
    let communityCreateCredits: Int
    /// Set of achievement IDs granted server-side (e.g. "first-workout", "streak-7").
    let achievements: [String]?
    /// Presigned S3 URL for the user's avatar, present only when they've uploaded one.
    let avatarUrl: String?
    /// The category the user said they wanted to improve first, chosen during
    /// onboarding. Purely a personalization hint for what to surface first -
    /// it never changes which categories are enabled. nil is a valid state:
    /// accounts created before this field existed simply don't have one.
    ///
    /// Kept as the raw string (not CategoryId) on purpose: a category the
    /// server knows about but this build doesn't must not fail the whole
    /// /me decode. Read it through `primaryFocusCategory`.
    let primaryFocus: String?
    /// Server timestamp of when this account finished onboarding setup.
    /// nil means either a brand-new account or a legacy account that
    /// onboarded before the field existed - see OnboardingStatus.
    let onboardingCompletedAt: String?
    /// Whether this account's completions show up in friends' Activity
    /// Feed. nil means the attribute was never written server-side, which
    /// is equivalent to true (see updateProfile/index.js) - read it through
    /// `sharesActivity`, never this raw field, so that equivalence can't
    /// be gotten wrong at a call site.
    let shareActivityWithFriends: Bool?

    var primaryFocusCategory: CategoryId? {
        primaryFocus.flatMap(CategoryId.init(rawValue:))
    }

    var sharesActivity: Bool {
        shareActivityWithFriends ?? true
    }
}
