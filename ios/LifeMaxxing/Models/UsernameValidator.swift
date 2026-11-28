import Foundation

/// Mirrors the backend's USERNAME_RE (updateProfile/index.js) exactly, so a
/// client-side rejection and a server-side rejection are always the same
/// decision - never looser, never stricter. Shared by every screen that
/// lets someone type a username (onboarding, Edit Profile).
enum UsernameValidator {
    static func errorMessage(for username: String) -> String? {
        if username.count < 3 {
            return username.isEmpty ? nil : "At least 3 characters required"
        }
        if username.count > 20 {
            return "Maximum 20 characters"
        }
        if username.range(of: "^[a-zA-Z0-9_]+$", options: .regularExpression) == nil {
            return "Letters, numbers, and underscores only"
        }
        return nil
    }
}
