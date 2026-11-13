import Foundation
import Observation

/// App-wide signed-in/signed-out state. AuthViewModel is the only thing
/// that should flip `isSignedIn` - it does so after a real Cognito
/// sign-in/sign-out, never optimistically.
@Observable
final class AppState {
    var isSignedIn: Bool = false
    var currentUsername: String?

    // Persisted so returning users skip the onboarding on re-launch. This is a
    // fast-path cache only - it can skip setup but never force it, and the
    // server (onboardingCompletedAt) is the authority. See OnboardingRouter.
    var hasCompletedOnboarding: Bool = UserDefaults.standard.bool(forKey: "onboardingComplete") {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "onboardingComplete") }
    }

    /// What the server says about setup for the signed-in account. Resolved
    /// once per session from GET /me; `.unknown` until then.
    var onboardingServerStatus: OnboardingServerStatus = .unknown

    /// The category picked on the pre-auth "what do you want to level up
    /// first?" screen, held until there's an account to save it to.
    ///
    /// Deliberately in-memory only: it belongs to a not-yet-existent account,
    /// so persisting it risks leaking a choice into whichever account signs in
    /// next. Abandoning signup just drops it - no half-written state anywhere.
    var pendingPrimaryFocus: CategoryId?

    /// Where RootView should be right now.
    func onboardingRoute(isVerificationPending: Bool) -> OnboardingRoute {
        OnboardingRouter.route(
            isSignedIn: isSignedIn,
            isVerificationPending: isVerificationPending,
            hasLocalCompletionFlag: hasCompletedOnboarding,
            serverStatus: onboardingServerStatus
        )
    }

    // Categories to display on the home screen. Stored so @Observable can
    // propagate changes to HomeView immediately (a computed property would not).
    var localCategoryIds: [CategoryId] = {
        let required = CategoryId.allCases.filter { !$0.isOptional }
        if let raw = UserDefaults.standard.stringArray(forKey: "selectedCategoryIds") {
            let optional = raw.compactMap { CategoryId(rawValue: $0) }.filter { $0.isOptional }
            return required + optional
        }
        return required
    }()

    // Categories the user has completed today. Updated immediately on task
    // completion so HomeView/QuestsView shade cards without waiting for a
    // network reload. Populated from server data on load.
    var completedTodayIds: Set<CategoryId> = []

}
