import Foundation
import os

/// Activation-funnel events.
///
/// Deliberately a closed enum rather than a free-form `log(name:properties:)`:
/// it makes it impossible to accidentally ship an event carrying an email,
/// a token, or user-written reflection text. Every property below is either
/// a category identifier, a server-returned number, or a boolean.
enum AnalyticsEvent {
    case onboardingStarted
    case primaryFocusSelected(categoryId: CategoryId)
    case signupStarted(method: String)
    case signupCompleted(method: String)
    case emailVerificationCompleted
    case onboardingPreferencesViewed
    case onboardingPreferencesSaved(primaryFocus: CategoryId?, reflectionEnabled: Bool, spiritualJourneyEnabled: Bool)
    case homeFirstView
    case firstGoalStarted(categoryId: CategoryId)
    case firstGoalCompleted(categoryId: CategoryId)
    case firstXPReceived(categoryId: CategoryId, xpAwarded: Int, resultingRank: String)

    var name: String {
        switch self {
        case .onboardingStarted:            return "onboarding_started"
        case .primaryFocusSelected:         return "primary_focus_selected"
        case .signupStarted:                return "signup_started"
        case .signupCompleted:              return "signup_completed"
        case .emailVerificationCompleted:   return "email_verification_completed"
        case .onboardingPreferencesViewed:  return "onboarding_preferences_viewed"
        case .onboardingPreferencesSaved:   return "onboarding_preferences_saved"
        case .homeFirstView:                return "home_first_view"
        case .firstGoalStarted:             return "first_goal_started"
        case .firstGoalCompleted:           return "first_goal_completed"
        case .firstXPReceived:              return "first_xp_received"
        }
    }

    var properties: [String: String] {
        switch self {
        case .onboardingStarted, .emailVerificationCompleted,
             .onboardingPreferencesViewed, .homeFirstView:
            return [:]
        case let .primaryFocusSelected(categoryId),
             let .firstGoalStarted(categoryId),
             let .firstGoalCompleted(categoryId):
            return ["categoryId": categoryId.rawValue]
        case let .signupStarted(method), let .signupCompleted(method):
            return ["method": method]
        case let .onboardingPreferencesSaved(primaryFocus, reflection, spiritual):
            return [
                "primaryFocus": primaryFocus?.rawValue ?? "none",
                "reflectionEnabled": String(reflection),
                "spiritualJourneyEnabled": String(spiritual),
            ]
        case let .firstXPReceived(categoryId, xpAwarded, resultingRank):
            return [
                "categoryId": categoryId.rawValue,
                "xpAwarded": String(xpAwarded),
                "resultingRank": resultingRank,
            ]
        }
    }
}

protocol AnalyticsSink {
    func log(_ event: AnalyticsEvent)
}

/// Default sink. The repo has no analytics vendor and this change deliberately
/// does not add one, so events go nowhere in release builds; swap this for a
/// real sink when a provider is actually chosen.
struct NoOpAnalyticsSink: AnalyticsSink {
    func log(_ event: AnalyticsEvent) {}
}

#if DEBUG
struct ConsoleAnalyticsSink: AnalyticsSink {
    private static let logger = Logger(subsystem: "com.antonylin.lifemaxxing", category: "analytics")

    func log(_ event: AnalyticsEvent) {
        let props = event.properties
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        Self.logger.debug("analytics \(event.name, privacy: .public) \(props, privacy: .public)")
    }
}
#endif

@MainActor
final class Analytics {
    static let shared = Analytics()

    /// Swap in a real sink here once a provider exists.
    #if DEBUG
    var sink: AnalyticsSink = ConsoleAnalyticsSink()
    #else
    var sink: AnalyticsSink = NoOpAnalyticsSink()
    #endif

    private static let firedKey = "analytics_once_fired"
    private var fired: Set<String>

    private init() {
        fired = Set(UserDefaults.standard.stringArray(forKey: Self.firedKey) ?? [])
    }

    func log(_ event: AnalyticsEvent) {
        sink.log(event)
    }

    /// For the once-per-user funnel milestones ("first goal", "first XP").
    /// Persisted so relaunching doesn't re-fire them.
    func logOnce(_ event: AnalyticsEvent) {
        guard !fired.contains(event.name) else { return }
        fired.insert(event.name)
        UserDefaults.standard.set(Array(fired), forKey: Self.firedKey)
        sink.log(event)
    }

    /// Called on sign-out so the next account gets its own activation funnel.
    func resetOnceFlags() {
        fired.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.firedKey)
    }
}
