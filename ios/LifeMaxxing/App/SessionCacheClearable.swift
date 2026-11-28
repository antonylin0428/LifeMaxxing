import Foundation

/// Conformers hold per-account cached data (and may have a load in flight)
/// that must never be visible under a different account's session.
///
/// AppState.clearSessionCaches() calls this on every currently-registered
/// conformer the instant AuthViewModel.signOut() runs - immediately, not
/// just on the next sign-in's reload - so a slow in-flight request from the
/// account that just signed out can never land its result afterward. This
/// is the one centralized hook every tab-root view model implements instead
/// of each one inventing its own ad hoc reset.
@MainActor
protocol SessionCacheClearable: AnyObject {
    /// Discard any in-flight load (it must not be able to write its result
    /// afterward) and reset all cached fields to the same "nothing loaded
    /// yet" values a fresh instance would have.
    func clearSessionCache()
}
