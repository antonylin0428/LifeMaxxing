import SwiftUI

/// Logging progress on a goal, opened from "+ Log Progress" - separate from
/// the row's own tap target so logging stays a single, fast action and
/// adding context is purely optional. Doubles as the review/edit surface
/// once today's progress is already logged, including the undo path that
/// used to live on a now-removed checkbox.
struct LogProgressSheet: View {
    let goal: PersonalGoal
    let onSave: (String?) -> Void
    var onUndo: (() -> Void)? = nil

    @State private var note: String
    @Environment(\.dismiss) private var dismiss

    private static let maxLength = 280

    init(goal: PersonalGoal, onSave: @escaping (String?) -> Void, onUndo: (() -> Void)? = nil) {
        self.goal = goal
        self.onSave = onSave
        self.onUndo = onUndo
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

                    Text("What did you do toward this goal today?")
                        .font(Theme.font(14, .regular))
                        .foregroundStyle(Theme.textSecondary)

                    ZStack(alignment: .topLeading) {
                        if note.isEmpty {
                            Text("Practiced chords for 20 minutes… (optional)")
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

                    Button {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(trimmed.isEmpty ? nil : trimmed)
                        dismiss()
                    } label: {
                        Text(goal.checkedInToday ? "Save" : "Log Progress")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)

                    if goal.checkedInToday, let onUndo {
                        Button(role: .destructive) {
                            onUndo()
                            dismiss()
                        } label: {
                            Text("Undo Today's Progress")
                                .font(Theme.font(14, .regular))
                                .frame(maxWidth: .infinity)
                        }
                        .padding(.top, 2)
                    }

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(goal.checkedInToday ? "Today's Progress" : "Log Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
