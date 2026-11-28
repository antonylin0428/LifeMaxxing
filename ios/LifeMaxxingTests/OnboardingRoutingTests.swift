import XCTest
@testable import LifeMaxxing

/// Covers the routing rules that decide whether someone sees onboarding.
/// Getting these wrong either strands a new user or drags a returning user
/// back through setup, so they're pinned here rather than left to the UI.
final class OnboardingRoutingTests: XCTestCase {

    // MARK: - Signed out

    func testSignedOutShowsWelcome() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: false,
                isVerificationPending: false,
                hasLocalCompletionFlag: false,
                serverStatus: .unknown
            ),
            .welcome
        )
    }

    func testPendingVerificationShowsVerifyEmail() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: false,
                isVerificationPending: true,
                hasLocalCompletionFlag: false,
                serverStatus: .unknown
            ),
            .verifyEmail
        )
    }

    // MARK: - New user happy path

    func testBrandNewAccountGoesToPersonalize() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: true,
                isVerificationPending: false,
                hasLocalCompletionFlag: false,
                serverStatus: .needsSetup
            ),
            .personalize
        )
    }

    // MARK: - Returning users

    func testReturningUserWithLocalFlagSkipsStraightToMain() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: true,
                isVerificationPending: false,
                hasLocalCompletionFlag: true,
                serverStatus: .unknown
            ),
            .main,
            "A returning user must not wait on (or be gated by) a network call."
        )
    }

    /// Signing out clears the local flag, so sign-in has to lean on the
    /// server. This is the case that used to push existing users back
    /// through onboarding after a logout.
    func testSignInOnWipedDeviceUsesServerStateAndSkipsOnboarding() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: true,
                isVerificationPending: false,
                hasLocalCompletionFlag: false,
                serverStatus: .complete
            ),
            .main
        )
    }

    // MARK: - Interrupted onboarding

    /// Quitting during signup leaves a valid Cognito session but unfinished
    /// setup. Restoring that session must resume setup, not skip it.
    func testInterruptedOnboardingResumesPersonalizationAfterRelaunch() {
        XCTAssertEqual(
            OnboardingRouter.route(
                isSignedIn: true,
                isVerificationPending: false,
                hasLocalCompletionFlag: false,
                serverStatus: .needsSetup
            ),
            .personalize
        )
    }

    /// Before the profile comes back we know nothing, so we must show neither
    /// onboarding nor the app - otherwise returning users see a flash of setup.
    func testUnknownServerStatusWaitsInsteadOfGuessing() {
        let route = OnboardingRouter.route(
            isSignedIn: true,
            isVerificationPending: false,
            hasLocalCompletionFlag: false,
            serverStatus: .unknown
        )
        XCTAssertEqual(route, .resolving)
        XCTAssertNotEqual(route, .personalize)
        XCTAssertNotEqual(route, .main)
    }

    /// The local flag is a cache, never a gate: it can skip setup but must
    /// never be able to force it.
    func testLocalFlagNeverForcesOnboarding() {
        for status in [OnboardingServerStatus.unknown, .needsSetup, .complete] {
            XCTAssertEqual(
                OnboardingRouter.route(
                    isSignedIn: true,
                    isVerificationPending: false,
                    hasLocalCompletionFlag: true,
                    serverStatus: status
                ),
                .main
            )
        }
    }
}

// MARK: - Server status resolution

final class OnboardingStatusTests: XCTestCase {

    private func makeUser(
        totalXP: Int = 0,
        primaryFocus: String? = nil,
        onboardingCompletedAt: String? = nil,
        shareActivityWithFriends: Bool? = nil
    ) -> User {
        User(
            username: "tester",
            email: "tester@example.com",
            totalXP: totalXP,
            rank: .lowTierNormie1,
            rankIndex: 0,
            activeDaysLast30: 0,
            hasCommunityAccess: false,
            communityCreateCredits: 0,
            achievements: [],
            avatarUrl: nil,
            primaryFocus: primaryFocus,
            onboardingCompletedAt: onboardingCompletedAt,
            shareActivityWithFriends: shareActivityWithFriends
        )
    }

    func testFreshAccountNeedsSetup() {
        XCTAssertEqual(OnboardingStatus.resolve(from: makeUser()), .needsSetup)
    }

    func testStampedAccountIsComplete() {
        let user = makeUser(onboardingCompletedAt: "2026-11-02T10:00:00.000Z")
        XCTAssertEqual(OnboardingStatus.resolve(from: user), .complete)
    }

    /// Accounts that onboarded before these fields existed have no stamp and
    /// no primary focus. Earned XP proves the account has been used, so they
    /// must never be dragged back through setup.
    func testLegacyAccountWithXPButNoStampIsComplete() {
        let user = makeUser(totalXP: 435)
        XCTAssertNil(user.onboardingCompletedAt)
        XCTAssertNil(user.primaryFocusCategory)
        XCTAssertEqual(OnboardingStatus.resolve(from: user), .complete)
    }

    func testPrimaryFocusIsOptionalAndDecodesToCategory() {
        XCTAssertNil(makeUser().primaryFocusCategory)
        XCTAssertEqual(makeUser(primaryFocus: "FITNESS").primaryFocusCategory, .fitness)
    }

    /// A category this build doesn't know about must degrade to "no focus",
    /// never trap or fail the whole profile.
    func testUnknownPrimaryFocusDegradesToNil() {
        XCTAssertNil(makeUser(primaryFocus: "QUANTUM_BASKET_WEAVING").primaryFocusCategory)
    }

    /// Absence of the field (nil, the server never having written it) must
    /// read the same as an explicit true - see updateProfile/index.js's
    /// "unset and true are equivalent" comment. Only an explicit false
    /// opts someone out of the Friends Activity Feed.
    func testSharesActivityDefaultsTrueWhenUnset() {
        XCTAssertTrue(makeUser(shareActivityWithFriends: nil).sharesActivity)
        XCTAssertTrue(makeUser(shareActivityWithFriends: true).sharesActivity)
        XCTAssertFalse(makeUser(shareActivityWithFriends: false).sharesActivity)
    }
}

// MARK: - Category rules

/// Primary focus is a personalization hint only. These guard against it ever
/// being wired into which categories are enabled.
final class CategoryRuleTests: XCTestCase {

    func testCoreCategoriesAreNotOptional() {
        for category in [CategoryId.fitness, .screenDiscipline, .focus, .personalGoals] {
            XCTAssertFalse(category.isOptional, "\(category.rawValue) must stay always-on")
        }
    }

    func testOnlyReflectionAndSpiritualAreOptional() {
        XCTAssertEqual(
            Set(CategoryId.allCases.filter(\.isOptional)),
            [.reflection, .spiritual]
        )
    }
}
