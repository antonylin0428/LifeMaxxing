import SwiftUI

/// Pre-auth personalization: one question, asked before we ask for an email.
///
/// The answer is a *starting focus* only. It never enables or disables a
/// category - every core category stays on and the two optional ones keep
/// their own toggles on the next screen.
struct PrimaryFocusView: View {
    @Environment(AppState.self) private var appState
    @State private var selected: CategoryId?

    private let categories = CategoryId.allCases

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What do you want to level up first?")
                        .font(Theme.font(29))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Pick one. You can level up everything later.")
                        .font(Theme.font(16))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)

                ScrollView(showsIndicators: false) {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(categories) { category in
                            focusCard(category)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                NavigationLink(value: WelcomeDestination.signUp) {
                    Text("Continue")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selected == nil)
                .opacity(selected == nil ? 0.5 : 1)
                .padding(.horizontal, 32)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Your Focus")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            Analytics.shared.log(.onboardingStarted)
            // Coming back from signup should show what they already picked.
            selected = appState.pendingPrimaryFocus
        }
    }

    private func focusCard(_ category: CategoryId) -> some View {
        let isSelected = selected == category

        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                selected = category
            }
            appState.pendingPrimaryFocus = category
            Analytics.shared.log(.primaryFocusSelected(categoryId: category))
        } label: {
            ZStack(alignment: .topTrailing) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(isSelected ? category.color : category.color.opacity(0.22))

                    Image(systemName: category.systemImageName)
                        .font(Theme.font(59))
                        .foregroundStyle(.black.opacity(0.07))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(8)
                        .allowsHitTesting(false)

                    Text(category.displayName)
                        .font(Theme.font(18))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(14)
                }
                .frame(minHeight: 128)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Theme.font(23))
                        .foregroundStyle(Theme.ink)
                        .background(Circle().fill(.white).padding(4))
                        .padding(10)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: isSelected ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.displayName)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Sets your starting focus")
    }
}
