import Foundation
import Observation

@Observable
@MainActor
final class AuthViewModel {
    var email = ""
    var password = ""
    var username = ""
    var verificationCode = ""
    var errorMessage: String?
    var isLoading = false
    var pendingVerificationEmail: String?

    private let appState: AppState

    init(appState: AppState) {
        self.appState = appState
    }

    func signUp() async {
        isLoading = true
        errorMessage = nil
        Analytics.shared.log(.signupStarted(method: "email"))
        defer { isLoading = false }
        do {
            try await AuthService.shared.signUp(email: email, password: password, username: username)
            Analytics.shared.log(.signupCompleted(method: "email"))
            pendingVerificationEmail = email
        } catch AuthServiceError.usernameAlreadyExists {
            // This email already has an unconfirmed account from a previous
            // attempt - resume verification instead of dead-ending on
            // Cognito's anti-enumeration error.
            await recoverPendingVerification(email: email, message: AuthServiceError.usernameAlreadyExists.errorDescription)
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func confirmSignUp() async {
        guard let emailToConfirm = pendingVerificationEmail else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await AuthService.shared.confirmSignUp(email: emailToConfirm, code: verificationCode)
            // Auto sign-in so the user flows into onboarding without re-entering credentials
            try await AuthService.shared.signIn(email: emailToConfirm, password: password)
            pendingVerificationEmail = nil
            Analytics.shared.log(.emailVerificationCompleted)
            // This account was just created by the Cognito post-confirmation
            // trigger, so it definitively still needs setup. Saying so directly
            // skips a GET /me round trip that could otherwise flash .resolving.
            appState.onboardingServerStatus = .needsSetup
            appState.isSignedIn = true
            await Self.syncTimezone()
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Lets a user abandon a stuck/unwanted verification (e.g. typo'd email)
    /// and return to Welcome instead of being stuck with no way out.
    func cancelVerification() {
        pendingVerificationEmail = nil
        verificationCode = ""
        errorMessage = nil
    }

    func resendVerificationCode() async {
        guard let email = pendingVerificationEmail else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await AuthService.shared.resendConfirmationCode(email: email)
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func signIn() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await AuthService.shared.signIn(email: email, password: password)
            // Could be any account, including one that onboarded on another
            // device. Stay .unknown and let RootView read the server profile
            // rather than guessing - guessing "new" here is what used to push
            // returning users back through onboarding after a sign-out.
            appState.onboardingServerStatus = .unknown
            appState.isSignedIn = true
            appState.currentUsername = username
            await Self.syncTimezone()
        } catch AuthServiceError.userNotConfirmed {
            // Account exists but never finished email verification - route
            // back into Verify rather than leaving them stuck on Sign In.
            await recoverPendingVerification(email: email, message: AuthServiceError.userNotConfirmed.errorDescription)
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func signInWithApple() async {
        await signInWithSocialProvider(action: AuthService.shared.signInWithApple)
    }

    func signInWithGoogle() async {
        await signInWithSocialProvider(action: AuthService.shared.signInWithGoogle)
    }

    /// Shared by both social providers: either one can land on a brand-new
    /// or a returning Cognito user, exactly like signIn() above, so this
    /// reuses the identical "stay .unknown, let RootView's GET /me resolve
    /// it" pattern rather than guessing new-vs-returning here.
    private func signInWithSocialProvider(action: () async throws -> Void) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await action()
            // Unlike email signUp(), this single tap can land on either a
            // brand-new or a returning Cognito user - which one is only
            // known once RootView's GET /me resolves it, so there's no
            // correct moment here to log a signup-specific event without
            // mislabeling a returning user's sign-in as a signup.
            appState.onboardingServerStatus = .unknown
            appState.isSignedIn = true
            await Self.syncTimezone()
        } catch AuthServiceError.cancelled {
            // User backed out of the Apple/Google sheet - silently return to
            // Welcome, not an error to surface.
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Pushes the device's current IANA timezone to the server so day-boundary
    /// logic (task resets, streaks) uses the user's local midnight instead of
    /// UTC. Best-effort: on failure the server just keeps its last-known
    /// timezone (UTC for a brand-new account) until the next sign-in retries.
    static func syncTimezone() async {
        do {
            try await ProfileAPI.shared.updateProfile(timezone: TimeZone.current.identifier)
        } catch {
            // Non-fatal — see doc comment above.
        }
    }

    private func recoverPendingVerification(email: String, message: String?) async {
        do {
            try await AuthService.shared.resendConfirmationCode(email: email)
            pendingVerificationEmail = email
            errorMessage = message
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func signOut() async {
        // A double-tap on a slow connection (or the .sessionExpired
        // notification firing while a manual sign-out is already running)
        // used to fire two concurrent Amplify sign-outs that could race
        // each other's state-machine transitions.
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await AuthService.shared.signOut()
        // Clear all per-user local state so the next account starts clean.
        // clearSessionCaches() is the one centralized trigger for every
        // registered tab-root view model (Home/Quests/Leaderboard/Profile) -
        // each resets its own cached XP/streaks/achievements/goals/profile/
        // friend-activity/leaderboard state and discards any load still in
        // flight, so a slow request from this account can never land under
        // the next one. Everything below is state AppState/UserDefaults own
        // directly rather than through a registered view model.
        appState.clearSessionCaches()
        FocusTimerManager.shared.reset()
        ScreenDisciplineManager.shared.reset()
        UserDefaults.standard.removeObject(forKey: "sd_goal_minutes")
        UserDefaults.standard.removeObject(forKey: "selectedCategoryIds")
        appState.localCategoryIds = CategoryId.allCases.filter { !$0.isOptional }
        appState.completedTodayIds = []
        appState.cachedPersonalGoals = nil
        appState.isSignedIn = false
        appState.currentUsername = nil
        appState.hasCompletedOnboarding = false
        appState.onboardingServerStatus = .unknown
        Analytics.shared.resetOnceFlags()
    }
}
