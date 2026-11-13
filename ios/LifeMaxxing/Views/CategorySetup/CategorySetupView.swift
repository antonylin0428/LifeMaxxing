import SwiftUI

struct CategorySetupView: View {
    @Environment(AppState.self) private var appState
    @State private var enabledOptional: Set<CategoryId> = []
    @State private var errorMessage: String?

    private let required = CategoryId.allCases.filter { !$0.isOptional }
    private let optional = CategoryId.allCases.filter(\.isOptional)

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 20) {
                    // Required categories
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Always On")

                        VStack(spacing: 8) {
                            ForEach(required) { category in
                                categoryRow(category: category, isEnabled: true, isToggleable: false)
                            }
                        }
                    }

                    // Optional categories
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Optional")

                        VStack(spacing: 8) {
                            ForEach(optional) { category in
                                categoryRow(
                                    category: category,
                                    isEnabled: enabledOptional.contains(category),
                                    isToggleable: true
                                )
                            }
                        }
                    }

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 16 + Theme.tabBarClearance)
            }
        }
        .navigationTitle("Categories")
        .task {
            if let raw = UserDefaults.standard.stringArray(forKey: "selectedCategoryIds") {
                enabledOptional = Set(raw.compactMap { CategoryId(rawValue: $0) }.filter { $0.isOptional })
            }
        }
    }

    private func categoryRow(category: CategoryId, isEnabled: Bool, isToggleable: Bool) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isEnabled ? category.color.opacity(0.7) : Theme.surfaceSecondary)
                    .frame(width: 40, height: 40)
                Image(systemName: category.systemImageName)
                    .font(Theme.font(18, .regular))
                    .foregroundStyle(isEnabled ? Theme.ink : Theme.textSecondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(category.displayName)
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.textPrimary)
                Text(isToggleable ? "Optional" : "Required")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            if isToggleable {
                Toggle("", isOn: binding(for: category))
                    .labelsHidden()
                    .tint(Theme.accentGreen)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.accentGreen)
                    .font(Theme.font(21))
            }
        }
        .padding(14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
    }

    private func binding(for category: CategoryId) -> Binding<Bool> {
        Binding(
            get: { enabledOptional.contains(category) },
            set: { isOn in
                if isOn { enabledOptional.insert(category) } else { enabledOptional.remove(category) }
                // Sync to AppState (updates HomeView immediately) and UserDefaults (persistence)
                let selectedOptional = CategoryId.allCases.filter { $0.isOptional && enabledOptional.contains($0) }
                appState.localCategoryIds = CategoryId.allCases.filter { !$0.isOptional } + selectedOptional
                UserDefaults.standard.set(selectedOptional.map(\.rawValue), forKey: "selectedCategoryIds")
                Task {
                    do {
                        try await ProfileAPI.shared.setCategoryEnabled(category, enabled: isOn)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        )
    }
}
