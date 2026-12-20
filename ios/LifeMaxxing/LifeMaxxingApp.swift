import Amplify
import SwiftUI

@main
struct LifeMaxxingApp: App {
    @State private var appState: AppState
    @State private var authViewModel: AuthViewModel

    init() {
        let state = AppState()
        _appState = State(initialValue: state)
        _authViewModel = State(initialValue: AuthViewModel(appState: state))
        try? AuthService.shared.configure()
        Self.applyGlobalAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(authViewModel)
                // Theme.swift is a fixed light palette with no dark-mode
                // variants anywhere, but system-rendered controls (TextField/
                // TextEditor text, in particular) still resolve to the
                // device's actual appearance unless pinned - on a real
                // device in Dark Mode that rendered typed text white on top
                // of our light input boxes, invisible. Simulator runs during
                // development stayed in Light Mode the whole time, which is
                // why this never showed up until TestFlight.
                .preferredColorScheme(.light)
        }
    }

    private static func applyGlobalAppearance() {
        // Derived from Theme.background itself (not a hand-typed
        // approximation) so the system nav bar can never drift out of sync
        // with the screen content below it - that mismatch used to show up
        // as a visible seam at the top of any screen with an empty-looking
        // nav bar (e.g. LeaderboardView, which has no title to mask it).
        let bgColor = UIColor(Theme.background)
        let textColor = UIColor(red: 0.102, green: 0.102, blue: 0.102, alpha: 1)

        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = bgColor
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: textColor]
        nav.largeTitleTextAttributes = [.foregroundColor: textColor]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().tintColor = textColor
    }
}

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var statusLookupFailed = false

    private var route: OnboardingRoute {
        appState.onboardingRoute(isVerificationPending: authViewModel.pendingVerificationEmail != nil)
    }

    var body: some View {
        Group {
            switch route {
            case .main:
                MainTabView()
            case .personalize:
                OnboardingView()
            case .verifyEmail:
                NavigationStack { VerifyEmailView() }
            case .welcome:
                WelcomeView()
            case .resolving:
                OnboardingResolvingView(didFail: statusLookupFailed) {
                    statusLookupFailed = false
                    await resolveOnboardingStatus()
                }
            }
        }
        .task {
            guard !appState.isSignedIn else { return }
            if let session = try? await Amplify.Auth.fetchAuthSession(),
               session.isSignedIn {
                // A restored session only proves "signed in", NOT "set up" -
                // someone who quit midway through signup has one too. Routing
                // reads the server profile instead (see .task(id:) below);
                // assuming "complete" here used to strand those users in Home
                // with no focus or category preferences ever saved.
                appState.isSignedIn = true
                // Keeps the server's day-boundary timezone current for
                // returning users too (e.g. after traveling), not just at sign-in.
                await AuthViewModel.syncTimezone()
            }
        }
        .task(id: route == .resolving) {
            guard route == .resolving, !statusLookupFailed else { return }
            await resolveOnboardingStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                FocusTimerManager.shared.handleBackground()
            }
        }
        // Reuses the exact same full cleanup as a manual Sign Out tap
        // (clears every cached view model, focus/screen-time managers,
        // category selection) - this used to only sign out of Cognito and
        // flip isSignedIn, leaving every tab's cached XP/streaks/goals from
        // the just-ended session sitting around to flash stale data the
        // next time someone signs in, on whichever device hit this path.
        .onReceive(NotificationCenter.default.publisher(for: .sessionExpired)) { _ in
            Task { await authViewModel.signOut() }
        }
    }

    /// Reads the authoritative setup state off the user's profile. Only runs
    /// when the local fast-path flag is absent, so returning users on their
    /// own device never wait on it.
    private func resolveOnboardingStatus() async {
        do {
            let user = try await ProfileAPI.shared.getMe()
            let status = OnboardingStatus.resolve(from: user)
            appState.onboardingServerStatus = status
            // Cache "already set up" locally so later launches skip the lookup.
            if status == .complete { appState.hasCompletedOnboarding = true }
        } catch {
            if error.isCancellation { return }
            // Can't tell new from returning without this, and guessing either
            // way is harmful, so surface it and let them retry.
            statusLookupFailed = true
        }
    }
}

/// Shown for the brief moment between "signed in" and "we know whether setup
/// is finished". Deliberately minimal - it must never look like a real screen.
private struct OnboardingResolvingView: View {
    let didFail: Bool
    let retry: () async -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if didFail {
                VStack(spacing: 16) {
                    Text("Couldn't load your profile")
                        .font(Theme.font(19))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Check your connection and try again.")
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await retry() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, 32)
                        .padding(.top, 4)
                }
                .padding(32)
            } else {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.accent)
            }
        }
    }
}
