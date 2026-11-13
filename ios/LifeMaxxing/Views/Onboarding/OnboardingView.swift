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

    private let core = CategoryId.allCases.filter { !$0.isOptional }
    private let optional = CategoryId.allCases.filter(\.isOptional)

    private var primaryFocus: CategoryId? { appState.pendingPrimaryFocus }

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
                            if let primaryFocus {
                                startingFocusSection(primaryFocus)
                            }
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

    private func startingFocusSection(_ category: CategoryId) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Starting Focus")
            HStack(spacing: 14) {
                categoryIcon(category, isEnabled: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(category.displayName)
                        .font(Theme.font(16))
                        .foregroundStyle(Theme.textPrimary)
                    Text("We'll point you here first")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            .padding(14)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
        }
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
        // Guards the double tap: a second save would re-PUT the same
        // preferences and race the first one's completion stamp.
        .disabled(isSaving || isLoading)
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
        guard let categories = try? await ProfileAPI.shared.getCategories() else { return }
        enabledOptional = Set(
            categories
                .filter { $0.categoryId.isOptional && $0.enabled == true }
                .map(\.categoryId)
        )
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let chosen = core + optional.filter { enabledOptional.contains($0) }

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
                primaryFocus: primaryFocus,
                onboardingComplete: true
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        Analytics.shared.log(.onboardingPreferencesSaved(
            primaryFocus: primaryFocus,
            reflectionEnabled: enabledOptional.contains(.reflection),
            spiritualJourneyEnabled: enabledOptional.contains(.spiritual)
        ))

        appState.localCategoryIds = chosen
        UserDefaults.standard.set(chosen.map(\.rawValue), forKey: "selectedCategoryIds")
        appState.pendingPrimaryFocus = nil
        // Only now, with the server having accepted everything.
        appState.onboardingServerStatus = .complete
        appState.hasCompletedOnboarding = true
    }
}
