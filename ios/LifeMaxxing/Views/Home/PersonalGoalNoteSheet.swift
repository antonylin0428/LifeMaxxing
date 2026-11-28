import SwiftUI

/// Optional progress note, opened from the small note icon next to a goal
/// row - separate from the checkbox tap so checking in stays a single,
/// instant tap, and adding context is only ever a second, optional step.
struct PersonalGoalNoteSheet: View {
    let goal: PersonalGoal
    let onSave: (String?) -> Void

    @State private var note: String
    @Environment(\.dismiss) private var dismiss

    private static let maxLength = 280

    init(goal: PersonalGoal, onSave: @escaping (String?) -> Void) {
        self.goal = goal
        self.onSave = onSave
        _note = State(initialValue: goal.todayNote ?? "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 10) {
                    Text(goal.title)
                        .font(Theme.font(17))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.top, 8)

                    Text("What did you do today?")
                        .font(Theme.font(14, .regular))
                        .foregroundStyle(Theme.textSecondary)

                    ZStack(alignment: .topLeading) {
                        if note.isEmpty {
                            Text("e.g. Practiced chord transitions for 20 minutes.")
                                .font(Theme.font(15))
                                .foregroundStyle(Theme.textSecondary.opacity(0.6))
                                .padding(.horizontal, 14).padding(.top, 12)
                        }
                        TextEditor(text: $note)
                            .font(Theme.font(15))
                            .frame(height: 120)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .scrollContentBackground(.hidden)
                            .onChange(of: note) { _, v in
                                if v.count > Self.maxLength { note = String(v.prefix(Self.maxLength)) }
                            }
                    }
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Progress Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(trimmed.isEmpty ? nil : trimmed)
                        dismiss()
                    }
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.ink)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
