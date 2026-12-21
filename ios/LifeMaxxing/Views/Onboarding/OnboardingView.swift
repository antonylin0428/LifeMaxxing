import SwiftUI

/// Post-auth personalization - the last thing between signing up and actually
/// using the app, so it stays to a single screen with one button.
///
/// It replaced a three-step flow whose first step was a decorative intro and
/// whose last step was a summary of what the user had just chosen; neither
/// moved anyone closer to their first completed goal.
struct OnboardingView: View {
    @Environment(AppState.self) private var appState

    @State private var enabledOptional: Set<CategoryId> = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    @State private var username = ""
    @State private var originalUsername = ""
    @State private var usernameError: String?

    // Asked here, post-auth, for every sign-in method - Apple/Google never
    // pass through a pre-auth screen the way email signup used to, so this
    // is the one place all three paths can answer it exactly once.
    @State private var selectedFocus: CategoryId?

    private let core = CategoryId.allCases.filter { !$0.isOptional }
    private let optional = CategoryId.allCases.filter(\.isOptional)

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if isLoading {
                    Spacer()
                    ProgressView().controlSize(.large).tint(Theme.accent)
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 20) {
                            usernameSection
                            startingFocusSection
                            coreSection
                            optionalSection
                            if let errorMessage {
                                ErrorBanner(message: errorMessage)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    }
                }

                continueButton
            }
        }
        .task {
            Analytics.shared.log(.onboardingPreferencesViewed)
            await preloadCurrentSettings()
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Set up your goals")
                .font(Theme.font(29))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("You can change any of this later in Settings.")
                .font(Theme.font(16))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 20)
    }

    private var usernameSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Username")
            Text("How friends and the leaderboard will see you.")
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                Image(systemName: "at")
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 18)

                TextField("username", text: $username)
                    .font(Theme.font(17))
                    .foregroundStyle(Theme.textPrimary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onChange(of: username) { _, newValue in
                        usernameError = UsernameValidator.errorMessage(for: newValue)
                    }

                Text("\(username.count)/20")
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(username.count > 20 ? Color(hex: "FF4444") : Theme.textSecondary)
                    .monospacedDigit()

                if !username.isEmpty {
                    Image(systemName: usernameError == nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(Theme.font(17, .regular))
                        .foregroundStyle(usernameError == nil ? Color(hex: "4CAF50") : Color(hex: "FF4444"))
                        .transition(.scale.combined(with: .opacity))
                        .animation(.spring(response: 0.2), value: usernameError)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        usernameError != nil ? Color(hex: "FF4444").opacity(0.4) :
                            (!username.isEmpty ? Color(hex: "4CAF50").opacity(0.4) : Color.clear),
                        lineWidth: 1.5
                    )
            )

            if let usernameError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle")
                        .font(Theme.font(12))
                    Text(usernameError)
                        .font(Theme.font(13))
                }
                .foregroundStyle(Color(hex: "FF4444"))
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.25), value: usernameError)
            }
        }
    }

    private var startingFocusSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                SectionHeader(title: "Starting Focus")
                // Continue stays disabled until one of these is picked, but
                // that gate lives entirely below the fold next to the
                // username field - without this, a dimmed Continue button
                // still gives no clue what it's waiting on.
                Text("REQUIRED")
                    .font(Theme.font(11, .semibold))
                    .foregroundStyle(selectedFocus == nil ? Color(hex: "FF4444") : Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill((selectedFocus == nil ? Color(hex: "FF4444") : Theme.textSecondary).opacity(0.12))
                    )
                    .animation(.easeInOut(duration: 0.2), value: selectedFocus)
            }
            Text("What do you want to level up first? Pick one.")
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                ForEach(CategoryId.allCases) { category in
                    focusCard(category)
                }
            }
        }
    }

    private func focusCard(_ category: CategoryId) -> some View {
        let isSelected = selectedFocus == category

        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                selectedFocus = category
            }
            Analytics.shared.log(.primaryFocusSelected(categoryId: category))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: category.systemImageName)
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.ink)
                Text(category.displayName)
                    .font(Theme.font(15))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(isSelected ? category.color : category.color.opacity(0.22))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.ink, lineWidth: isSelected ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.displayName)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Sets your starting focus")
    }

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Core Categories")
            Text("Always on for everyone.")
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                ForEach(core) { category in
                    // Rendered as a plain row, not a toggle: these can't be
                    // turned off, so offering a control that does nothing
                    // would be a lie.
                    HStack(spacing: 14) {
                        categoryIcon(category, isEnabled: true)
                        Text(category.displayName)
                            .font(Theme.font(16))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .font(Theme.font(18, .regular))
                            .foregroundStyle(Theme.accentGreen)
                            .accessibilityHidden(true)
                    }
                    .padding(14)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(category.displayName), always on")
                }
            }
        }
    }

    private var optionalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Optional")
            Text("Add these if you want them.")
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                ForEach(optional) { category in
                    let isOn = enabledOptional.contains(category)
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                            if isOn { enabledOptional.remove(category) }
                            else { enabledOptional.insert(category) }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            categoryIcon(category, isEnabled: isOn)
                            Text(category.displayName)
                                .font(Theme.font(16))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .font(Theme.font(18, .regular))
                                .foregroundStyle(isOn ? Theme.accentGreen : Theme.textSecondary.opacity(0.5))
                        }
                        .padding(14)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(category.displayName)
                    .accessibilityValue(isOn ? "On" : "Off")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Double tap to turn \(isOn ? "off" : "on")")
                }
            }
        }
    }

    private var continueButton: some View {
        Button {
            Task { await save() }
        } label: {
            if isSaving {
                ProgressView().tint(.white)
            } else {
                Text("Continue")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        // Guards the double tap (a second save would re-PUT the same
        // preferences and race the first one's completion stamp) and
        // requires an actual starting-focus pick, same as the old
        // pre-auth screen used to.
        .disabled(isSaving || isLoading || selectedFocus == nil)
        .padding(.horizontal, 32)
        .padding(.bottom, 32)
        .padding(.top, 8)
    }

    private func categoryIcon(_ category: CategoryId, isEnabled: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isEnabled ? category.color.opacity(0.7) : Theme.surfaceSecondary)
                .frame(width: 40, height: 40)
            Image(systemName: category.systemImageName)
                .font(Theme.font(18, .regular))
                .foregroundStyle(isEnabled ? Theme.ink : Theme.textSecondary)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Data

    /// Seeds the toggles from whatever the server already has, so re-running
    /// this screen (an interrupted signup, or a long-dormant account that
    /// never finished setup) can't silently switch someone's categories off.
    private func preloadCurrentSettings() async {
        defer { isLoading = false }
        // Seeds the field with whatever username the account already has -
        // a real one for native signups (chosen at Sign Up), or the ugly
        // auto-generated placeholder for Apple/Google signups, who were
        // never asked for one at all. Either way, re-running this screen
        // can't silently rename someone out from under them.
        if let user = try? await ProfileAPI.shared.getMe() {
            username = user.username
            originalUsername = user.username
            // A returning-to-this-screen user (interrupted signup) already
            // answered this - don't silently blank out their pick.
            selectedFocus = user.primaryFocusCategory
        }
        guard let categories = try? await ProfileAPI.shared.getCategories() else { return }
        enabledOptional = Set(
            categories
                .filter { $0.categoryId.isOptional && $0.enabled == true }
                .map(\.categoryId)
        )
    }

    private func save() async {
        guard !isSaving else { return }

        // Validate before touching the network - a bad username shouldn't
        // burn a half-done save of the category choices below it.
        usernameError = UsernameValidator.errorMessage(for: username)
        guard username.isEmpty || usernameError == nil else { return }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let chosen = core + optional.filter { enabledOptional.contains($0) }
        let usernameChanged = username != originalUsername

        do {
            // Optional categories first, then the completion stamp. If any of
            // this fails the account is simply still "not set up" and the user
            // lands back here with their choices intact - never half-done.
            for category in optional {
                try await ProfileAPI.shared.setCategoryEnabled(
                    category,
                    enabled: enabledOptional.contains(category)
                )
            }
            try await ProfileAPI.shared.updateProfile(
                username: usernameChanged ? username : nil,
                primaryFocus: selectedFocus,
                onboardingComplete: true
            )
        } catch {
            // A taken username is the one failure that belongs on the field
            // itself, not the generic banner - it's the only actionable one.
            if case APIError.server(409, _) = error {
                usernameError = "That username is already taken"
            } else {
                errorMessage = error.localizedDescription
            }
            return
        }

        Analytics.shared.log(.onboardingPreferencesSaved(
            primaryFocus: selectedFocus,
            reflectionEnabled: enabledOptional.contains(.reflection),
            spiritualJourneyEnabled: enabledOptional.contains(.spiritual),
            usernameCustomized: usernameChanged
        ))

        appState.localCategoryIds = chosen
        UserDefaults.standard.set(chosen.map(\.rawValue), forKey: "selectedCategoryIds")
        // Only now, with the server having accepted everything.
        appState.onboardingServerStatus = .complete
        appState.hasCompletedOnboarding = true
    }
}
