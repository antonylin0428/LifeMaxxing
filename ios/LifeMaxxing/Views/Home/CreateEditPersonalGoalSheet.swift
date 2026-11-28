import SwiftUI

/// Create-or-edit form for a Personal Goal - title (required) + optional
/// description. Same structure as CommunitySettingsView's EditGroupInfoSheet.
struct CreateEditPersonalGoalSheet: View {
    let goal: PersonalGoal?
    let onSave: (String, String?) -> Void

    @State private var title: String
    @State private var description: String
    @Environment(\.dismiss) private var dismiss

    private static let maxTitleLength = 100
    private static let maxDescriptionLength = 280

    init(goal: PersonalGoal?, onSave: @escaping (String, String?) -> Void) {
        self.goal = goal
        self.onSave = onSave
        _title = State(initialValue: goal?.title ?? "")
        _description = State(initialValue: goal?.description ?? "")
    }

    private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Goal Title")
                                .font(Theme.font(14, .regular))
                                .foregroundStyle(Theme.textSecondary)
                            TextField("e.g. Learn guitar", text: $title)
                                .font(Theme.font(17))
                                .padding(14)
                                .background(Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .onChange(of: title) { _, v in
                                    if v.count > Self.maxTitleLength { title = String(v.prefix(Self.maxTitleLength)) }
                                }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Description")
                                    .font(Theme.font(14, .regular))
                                    .foregroundStyle(Theme.textSecondary)
                                Text("(optional)")
                                    .font(Theme.font(13))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            ZStack(alignment: .topLeading) {
                                if description.isEmpty {
                                    Text("What does \"done\" look like for this goal?")
                                        .font(Theme.font(15))
                                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                                        .padding(.horizontal, 14).padding(.top, 12)
                                }
                                TextEditor(text: $description)
                                    .font(Theme.font(15))
                                    .frame(height: 100)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .scrollContentBackground(.hidden)
                                    .onChange(of: description) { _, v in
                                        if v.count > Self.maxDescriptionLength {
                                            description = String(v.prefix(Self.maxDescriptionLength))
                                        }
                                    }
                            }
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(goal == nil ? "New Goal" : "Edit Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(
                            title.trimmingCharacters(in: .whitespaces),
                            trimmedDescription.isEmpty ? nil : trimmedDescription)
                        dismiss()
                    }
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.ink)
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
