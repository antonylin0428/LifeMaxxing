import Foundation

/// What the server says about whether this account has finished setup.
/// `.unknown` means we haven't read the profile yet this session.
enum OnboardingServerStatus: Equatable {
    case unknown
    case needsSetup
    case complete
}

/// The single screen RootView should be showing. Derived, never stored.
enum OnboardingRoute: Equatable {
    /// Signed out, nothing pending.
    case welcome
    /// Signed up but the emailed code hasn't been entered yet.
    case verifyEmail
    /// Signed in, but we don't yet know whether setup is finished. Showing
    /// onboarding here would flash it at returning users, so we wait.
    case resolving
    /// Signed in and setup is incomplete - show the personalization step.
    case personalize
    /// Signed in and set up. The normal app.
    case main
}

enum OnboardingRouter {
    /// Pure routing decision. Everything that can send a user to the wrong
    /// screen (relaunch, token refresh, logout, interrupted signup, a wiped
    /// UserDefaults) resolves through this one function so the rules stay in
    /// one place and stay testable.
    ///
    /// - Parameters:
    ///   - hasLocalCompletionFlag: the legacy UserDefaults marker. It may only
    ///     ever *skip* onboarding, never force it, so an account that onboarded
    ///     before this flow existed keeps working untouched.
    static func route(
        isSignedIn: Bool,
        isVerificationPending: Bool,
        hasLocalCompletionFlag: Bool,
        serverStatus: OnboardingServerStatus
    ) -> OnboardingRoute {
        guard isSignedIn else {
            return isVerificationPending ? .verifyEmail : .welcome
        }
        // Trusting the local flag first keeps relaunches instant for the
        // common case and means a network blip can never strand a returning
        // user in onboarding.
        if hasLocalCompletionFlag { return .main }
        switch serverStatus {
        case .complete:   return .main
        case .needsSetup: return .personalize
        case .unknown:    return .resolving
        }
    }
}

enum OnboardingStatus {
    /// Decides whether a profile still needs the setup step.
    ///
    /// Three ways to already be done, checked in order of authority:
    ///  1. the server stamped `onboardingCompletedAt` (anyone who onboarded
    ///     under the current flow),
    ///  2. the account has earned XP, so it has clearly been used before
    ///     (a legacy account on a fresh install, where the local flag is gone
    ///     and the server field never existed),
    ///  3. otherwise it's genuinely a new account.
    ///
    /// This only ever errs toward *skipping* setup, never toward repeating it.
    static func resolve(from user: User) -> OnboardingServerStatus {
        if user.onboardingCompletedAt != nil { return .complete }
        if user.totalXP > 0 { return .complete }
        return .needsSetup
    }
}
