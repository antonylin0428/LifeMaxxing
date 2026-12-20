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

    // Unlike every other category, Personal Goals has no "initialStat"
    // equivalent handed to CategoryDetailView - without this, it refetched
    // GET /me/goals from empty on every single visit, so the user felt a
    // ~1s stall every time they tapped in while every other category (whose
    // stats are already warm from the dashboard load) opened instantly.
    // HomeView/QuestsView prefetch into this as soon as the dashboard loads;
    // CategoryDetailView seeds from it synchronously, then still refreshes
    // in the background so the cache (and the screen) stay correct.
    var cachedPersonalGoals: [PersonalGoal]? = nil

    // Bumped by every XP-awarding success anywhere in the app, including
    // ones completedTodayIds structurally can't represent (a community
    // goal isn't one of the fixed CategoryId cases). Home/Quests/
    // Leaderboard/Profile all react to this changing by reloading - plain
    // completedTodayIds-based reloads (the older, narrower mechanism some
    // of these screens already had) only ever covered the app's own fixed
    // categories, so a community goal completion could award real XP on
    // the server while every one of these screens kept showing a stale
    // totalXP until a manual pull-to-refresh.
    var xpDidChange: Int = 0

    // Weak so registering a view model here never keeps it alive past its
    // own view's lifetime - this list exists only to broadcast "clear now"
    // at sign-out, it doesn't own anything.
    private var sessionCaches: [WeakSessionCacheBox] = []

    /// Each tab-root view model calls this once, from its own `.task`, so
    /// AppState knows to clear it immediately the next time someone signs out.
    @MainActor
    func registerSessionCache(_ cache: SessionCacheClearable) {
        sessionCaches.removeAll { $0.value == nil }
        sessionCaches.append(WeakSessionCacheBox(value: cache))
    }

    /// The single place that fires on sign-out: clears every still-registered
    /// view model's cached data right away, and marks any load already in
    /// flight as stale so its result can never land under the next account.
    @MainActor
    func clearSessionCaches() {
        for box in sessionCaches {
            box.value?.clearSessionCache()
        }
        sessionCaches.removeAll { $0.value == nil }
    }
}

private struct WeakSessionCacheBox {
    weak var value: SessionCacheClearable?
}
