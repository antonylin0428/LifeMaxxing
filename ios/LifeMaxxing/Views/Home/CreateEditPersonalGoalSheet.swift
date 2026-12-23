import SwiftUI

/// Create-or-edit form for a Personal Goal - title (required) + optional
/// description. Same structure as CommunitySettingsView's EditGroupInfoSheet.
/// The optional Milestones section only appears when creating a new goal
/// (`goal == nil`) - once a goal exists, the richer add/edit/remove/reorder/
/// toggle milestone UI lives on PersonalGoalDetailView instead, so editing
/// here would just be a second, inconsistent way to do the same thing.
struct CreateEditPersonalGoalSheet: View {
    let goal: PersonalGoal?
    let onSave: (String, String?, [PersonalGoalMilestone]) -> Void

    @State private var title: String
    @State private var description: String
    @State private var milestoneTitles: [String] = []
    @State private var showingMilestones = false
    @Environment(\.dismiss) private var dismiss

    private static let maxTitleLength = 100
    private static let maxDescriptionLength = 280
    private static let maxMilestoneTitleLength = 100
    private static let maxMilestones = 10

    init(goal: PersonalGoal?, onSave: @escaping (String, String?, [PersonalGoalMilestone]) -> Void) {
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

                        if goal == nil {
                            milestonesSection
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
                        let milestones = milestoneTitles
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                            .map { PersonalGoalMilestone(id: UUID().uuidString, title: $0, completed: false) }
                        onSave(
                            title.trimmingCharacters(in: .whitespaces),
                            trimmedDescription.isEmpty ? nil : trimmedDescription,
                            milestones)
                        dismiss()
                    }
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.ink)
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var milestonesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(duration: 0.25)) { showingMilestones.toggle() }
            } label: {
                HStack {
                    Text("Milestones")
                        .font(Theme.font(14, .regular))
                        .foregroundStyle(Theme.textSecondary)
                    Text("(optional)")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Image(systemName: showingMilestones ? "chevron.up" : "chevron.down")
                        .font(Theme.font(11, .regular))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if showingMilestones {
                VStack(spacing: 8) {
                    ForEach(milestoneTitles.indices, id: \.self) { idx in
                        HStack(spacing: 8) {
                            TextField("e.g. Run 3 miles nonstop", text: $milestoneTitles[idx])
                                .font(Theme.font(15))
                                .padding(12)
                                .background(Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onChange(of: milestoneTitles[idx]) { _, v in
                                    if v.count > Self.maxMilestoneTitleLength {
                                        milestoneTitles[idx] = String(v.prefix(Self.maxMilestoneTitleLength))
                                    }
                                }
                            Button {
                                milestoneTitles.remove(at: idx)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(Theme.textSecondary.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if milestoneTitles.count < Self.maxMilestones {
                        Button {
                            milestoneTitles.append("")
                        } label: {
                            Label("Add Milestone", systemImage: "plus")
                                .font(Theme.font(14, .regular))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
