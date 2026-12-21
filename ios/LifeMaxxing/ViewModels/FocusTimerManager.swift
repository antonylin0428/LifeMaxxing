import Foundation
import Observation
import UIKit

struct FocusSession: Codable, Identifiable {
    var id: UUID = UUID()
    let startedAt: Date
    let submittedAt: Date
    let seconds: TimeInterval
    var xpEarned: Int = 0   // 0 for sessions after the first (no API call)
}

@Observable
final class FocusTimerManager {
    static let shared = FocusTimerManager()

    private enum K {
        static let accumulated      = "focus_accumulated_v2"
        static let date             = "focus_date_v2"
        static let submitted        = "focus_submitted_v2"
        static let sessions         = "focus_sessions_v3"
        static let sessionStartedAt = "focus_session_started_at_v3"
    }

    private(set) var isRunning             = false
    private(set) var accumulatedSeconds: TimeInterval = 0
    private(set) var isSubmittedToday      = false
    private(set) var displaySeconds: TimeInterval = 0
    private(set) var sessions: [FocusSession] = []

    private var sessionStart: Date?
    private var currentSessionStartedAt: Date?

    // Tracks whether the device is currently locked. This flips true
    // specifically when the SCREEN LOCKS (passcode engaged) - it does NOT
    // flip just from this app going to the background for some other
    // reason (home button, app switch) while the device stays unlocked.
    // That's exactly the distinction handleBackground() below needs: keep
    // the session running through a lock, pause it on a real app-switch.
    private var isDeviceLocked = false
    // Set the instant handleBackground() pauses for a reason OTHER than a
    // already-known lock. The lock notification and scenePhase's own
    // .background transition aren't Apple-guaranteed to arrive in a fixed
    // order - if the lock notification arrives a beat after this pause
    // already ran, this is what lets it undo that pause instead of
    // stranding the session as paused for something that was actually a lock.
    private var backgroundedAt: Date?

    private init() {
        restore()
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.handleDeviceLocking() }
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.isDeviceLocked = false }
    }

    // MARK: - Computed

    var hasTime: Bool { displaySeconds > 0 }

    // Mirrors MIN_FOCUS_SECONDS_FOR_XP in backend/.../lifemaxxing-shared/
    // xpRules.js - sessions shorter than this earn 0 XP server-side, to stop
    // spamming trivially short sessions (e.g. 5 seconds, repeated) for free
    // XP. Keep these two values in sync.
    static let minimumSecondsForXP: TimeInterval = 30 * 60

    var meetsMinimumDuration: Bool { displaySeconds >= Self.minimumSecondsForXP }

    var totalSecondsToday: TimeInterval {
        sessions.reduce(0) { $0 + $1.seconds } + displaySeconds
    }

    // MARK: - Formatting

    func formatted(_ seconds: TimeInterval) -> String {
        let t = Int(seconds)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }

    // MARK: - Controls

    func toggleTimer() { isRunning ? pause() : startSession() }

    /// Called when scenePhase goes to .background. Deliberately does NOT
    /// pause if the device just locked (screen off, user stayed in this
    /// app) - only a real app-switch/home-button backgrounding should stop
    /// the clock. tick()'s own Date().timeIntervalSince(start) math already
    /// accounts for the locked time correctly once the app's foreground
    /// again, since sessionStart was never cleared through the lock.
    func handleBackground() {
        if isDeviceLocked || !UIApplication.shared.isProtectedDataAvailable {
            return
        }
        backgroundedAt = Date()
        pause()
    }

    /// Runs on protectedDataWillBecomeUnavailableNotification, which fires
    /// specifically when the device locks - not from backgrounding for any
    /// other reason. See backgroundedAt's doc comment for why this also
    /// checks for (and undoes) a pause that just happened.
    private func handleDeviceLocking() {
        isDeviceLocked = true
        if !isRunning, let pausedAt = backgroundedAt, Date().timeIntervalSince(pausedAt) < 1 {
            // That pause a moment ago turned out to be a lock, not an
            // app-switch - resume rather than leave the session stranded.
            // Losing the sub-second gap between the pause and this
            // notification arriving is an acceptable trade for a study timer.
            startSession()
        }
        backgroundedAt = nil
    }

    func startSession() {
        guard !isRunning else { return }
        if currentSessionStartedAt == nil {
            currentSessionStartedAt = Date()
        }
        sessionStart = Date()
        isRunning = true
    }

    func pause() {
        guard let start = sessionStart else {
            isRunning = false
            return
        }
        accumulatedSeconds += Date().timeIntervalSince(start)
        sessionStart = nil
        isRunning = false
        displaySeconds = accumulatedSeconds
        save()
    }

    func tick() {
        guard let start = sessionStart else { return }
        displaySeconds = accumulatedSeconds + Date().timeIntervalSince(start)
    }

    // Call after a successful completeTask API response (first session)
    // OR directly for additional sessions — no API needed.
    func markSubmitted(xpEarned: Int = 0) {
        pause()
        let secs = accumulatedSeconds
        guard secs > 0 else { return }
        sessions.append(FocusSession(
            startedAt: currentSessionStartedAt ?? Date(),
            submittedAt: Date(),
            seconds: secs,
            xpEarned: xpEarned
        ))
        accumulatedSeconds = 0
        displaySeconds = 0
        currentSessionStartedAt = nil
        isSubmittedToday = true
        save()
    }

    func reset() {
        sessionStart = nil
        currentSessionStartedAt = nil
        isRunning = false
        accumulatedSeconds = 0
        displaySeconds = 0
        isSubmittedToday = false
        sessions = []
        [K.accumulated, K.date, K.submitted, K.sessions, K.sessionStartedAt]
            .forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    // MARK: - Restore

    func restore() {
        let today = Date().localDayString
        let savedDate = UserDefaults.standard.string(forKey: K.date) ?? ""

        if savedDate == today {
            accumulatedSeconds = UserDefaults.standard.double(forKey: K.accumulated)
            isSubmittedToday   = UserDefaults.standard.bool(forKey: K.submitted)
            sessionStart = nil
            isRunning    = false

            if let data = UserDefaults.standard.data(forKey: K.sessions),
               let decoded = try? JSONDecoder().decode([FocusSession].self, from: data) {
                sessions = decoded
            }
            let ts = UserDefaults.standard.double(forKey: K.sessionStartedAt)
            if ts > 0 { currentSessionStartedAt = Date(timeIntervalSince1970: ts) }
        } else {
            accumulatedSeconds       = 0
            isSubmittedToday         = false
            sessionStart             = nil
            isRunning                = false
            sessions                 = []
            currentSessionStartedAt  = nil
            save()
        }
        tick()
    }

    // MARK: - Persistence

    private func save() {
        UserDefaults.standard.set(Date().localDayString, forKey: K.date)
        UserDefaults.standard.set(accumulatedSeconds, forKey: K.accumulated)
        UserDefaults.standard.set(isSubmittedToday,   forKey: K.submitted)
        if let data = try? JSONEncoder().encode(sessions) {
            UserDefaults.standard.set(data, forKey: K.sessions)
        }
        if let ts = currentSessionStartedAt {
            UserDefaults.standard.set(ts.timeIntervalSince1970, forKey: K.sessionStartedAt)
        } else {
            UserDefaults.standard.removeObject(forKey: K.sessionStartedAt)
        }
    }
}
