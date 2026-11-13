import SwiftUI

/// Navigation values for the signed-out stack. Uses the value +
/// .navigationDestination pattern (see CLAUDE.md): PrimaryFocusView owns
/// selection @State and re-renders on every tap, so a
/// NavigationLink(destination:) here would rebuild its destination eagerly on
/// each one.
enum WelcomeDestination: Hashable {
    case primaryFocus
    case signUp
    case signIn
}

struct WelcomeView: View {
    @Environment(AuthViewModel.self) private var authViewModel

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer()

                    // Logo + branding
                    VStack(spacing: 24) {
                        ZStack {
                            Circle()
                                .fill(Theme.ink)
                                .frame(width: 96, height: 96)
                            Image(systemName: "bolt.fill")
                                .font(Theme.font(43))
                                .foregroundStyle(Theme.highlight)
                        }
                        .accessibilityHidden(true)

                        VStack(spacing: 10) {
                            Text("LifeMaxxing")
                                .font(Theme.font(35))
                                .foregroundStyle(Theme.textPrimary)
                            Text("Level up your real life.")
                                .font(Theme.font(17))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    Spacer()

                    // The loop, stated plainly. This replaced a row of
                    // feature chips that said the same thing less clearly.
                    VStack(alignment: .leading, spacing: 12) {
                        valueLine(icon: "checkmark.circle.fill", text: "Complete daily goals.")
                        valueLine(icon: "flame.fill", text: "Build streaks.")
                        valueLine(icon: "bolt.fill", text: "Earn XP.")
                        valueLine(icon: "trophy.fill", text: "Rank up.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 48)

                    // Buttons
                    VStack(spacing: 12) {
                        if let error = authViewModel.errorMessage {
                            ErrorBanner(message: error)
                        }

                        Button {
                            Task { await authViewModel.signInWithApple() }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "applelogo")
                                Text("Continue with Apple")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(authViewModel.isLoading)

                        Button {
                            Task { await authViewModel.signInWithGoogle() }
                        } label: {
                            HStack(spacing: 8) {
                                // TODO: swap for Google's official multi-color "G"
                                // mark (from Google's brand guidelines) before
                                // shipping - this plain glyph is a placeholder,
                                // not a compliant use of Google's branding.
                                Text("G").fontWeight(.bold)
                                Text("Continue with Google")
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(authViewModel.isLoading)

                        NavigationLink(value: WelcomeDestination.primaryFocus) {
                            Text("Continue with Email")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(authViewModel.isLoading)

                        NavigationLink(value: WelcomeDestination.signIn) {
                            Text("Sign In")
                        }
                        .font(Theme.font(15, .regular))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 4)
                    }
                    .padding(.bottom, 40)
                }
                .padding(.horizontal, 24)

                if authViewModel.isLoading {
                    SubmittingOverlay()
                }
            }
            // Registered on the stack root, not on the intermediate screens,
            // so the resolver isn't re-registered as those screens re-render.
            .navigationDestination(for: WelcomeDestination.self) { destination in
                switch destination {
                case .primaryFocus: PrimaryFocusView()
                case .signUp:       SignUpView()
                case .signIn:       SignInView()
                }
            }
        }
    }

    private func valueLine(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(Theme.font(15, .regular))
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.font(17))
                .foregroundStyle(Theme.textPrimary)
        }
    }
}
