import SwiftUI

/// Navigation value for pushing a Personal Goal's detail/history screen -
/// see CategoryNavigationTarget's doc comment (HomeView.swift) for why this
/// wrapper + top-level .navigationDestination(for:) pattern is required
/// instead of NavigationLink(destination:).
struct PersonalGoalNavigationTarget: Hashable {
    let goal: PersonalGoal
}

struct PersonalGoalDetailView: View {
    let goal: PersonalGoal
    var onUpdate: ((PersonalGoal) -> Void)? = nil

    @State private var checkIns: [PersonalGoalCheckIn] = []
    @State private var isLoadingHistory = false
    @State private var showingEdit = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let description = goal.description, !description.isEmpty {
                    Text(description)
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(4)
                        .padding(.horizontal, 20)
                }
                actionRow
                historySection
            }
            .padding(.top, 16)
            .padding(.bottom, 36 + Theme.tabBarClearance)
        }
        .lmBackground()
        .navigationTitle(goal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showingEdit = true }
                    .font(Theme.font(15, .regular))
            }
        }
        .task {
            isLoadingHistory = true
            defer { isLoadingHistory = false }
            if let history = try? await PersonalGoalsAPI.shared.getHistory(goalId: goal.goalId) {
                checkIns = history
            }
        }
        .sheet(isPresented: $showingEdit) {
            CreateEditPersonalGoalSheet(goal: goal) { title, description in
                Task { await updateGoal(title: title, description: description) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let err = errorMessage {
                ErrorBanner(message: err)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            statusBadge
            Spacer()
            Text("\(checkIns.count) check-in\(checkIns.count == 1 ? "" : "s")")
                .font(Theme.font(13, .regular))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 20)
    }

    private var statusBadge: some View {
        let (icon, label, color): (String, String, Color) = {
            switch goal.status {
            case .active: return ("circle", "Active", Theme.textSecondary)
            case .achieved: return ("star.fill", "Achieved", Color(hex: "E6A800"))
            case .archived: return ("archivebox.fill", "Archived", Theme.textSecondary)
            }
        }()
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(Theme.font(11, .regular))
            Text(label)
                .font(Theme.font(12, .regular))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            if goal.status != .achieved {
                Button("Mark Achieved") {
                    Task { await setStatus(.achieved) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface)
                .clipShape(Capsule())
            }

            if goal.status == .active {
                Button("Archive") {
                    Task { await setStatus(.archived) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface)
                .clipShape(Capsule())
            } else {
                Button("Reactivate") {
                    Task { await setStatus(.active) }
                }
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.accent.opacity(0.12))
                .clipShape(Capsule())
            }

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Progress History")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)
                .padding(.horizontal, 20)

            if checkIns.isEmpty {
                if !isLoadingHistory {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .font(Theme.font(29))
                            .foregroundStyle(Theme.textSecondary.opacity(0.4))
                        Text("No check-ins yet — your progress will show up here.")
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .padding(.horizontal, 20)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(checkIns.enumerated()), id: \.element.id) { index, checkIn in
                        checkInRow(checkIn)
                        if index < checkIns.count - 1 {
                            Divider().padding(.leading, 20)
                        }
                    }
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
                .padding(.horizontal, 20)
            }
        }
    }

    private func checkInRow(_ checkIn: PersonalGoalCheckIn) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formattedDate(checkIn.date))
                    .font(Theme.font(14, .regular))
                    .foregroundStyle(Theme.textPrimary)
                if let note = checkIn.note, !note.isEmpty {
                    Text(note)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2)
                } else {
                    Text("Checked in, no note")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                        .italic()
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func formattedDate(_ isoDate: String) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: isoDate) else { return isoDate }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }

    private func setStatus(_ status: PersonalGoalStatus) async {
        do {
            let updated = try await PersonalGoalsAPI.shared.updateGoal(goalId: goal.goalId, status: status)
            onUpdate?(updated)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateGoal(title: String, description: String?) async {
        do {
            let updated = try await PersonalGoalsAPI.shared.updateGoal(
                goalId: goal.goalId, title: title, description: description)
            onUpdate?(updated)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
