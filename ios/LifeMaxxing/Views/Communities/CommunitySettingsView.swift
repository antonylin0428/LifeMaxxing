import SwiftUI

/// Navigation value for pushing community settings - see CommunityGoalNavigationTarget's
/// doc comment (Models/CommunityGoal.swift) for why this exists instead of pushing via
/// NavigationLink(destination:).
struct CommunitySettingsNavigationTarget: Hashable {
    let communityId: String
}

struct CommunitySettingsView: View {
    let communityId: String
    @State private var viewModel: CommunitySettingsViewModel
    @State private var inviteViewModel: CommunityViewModel
    @State private var editingGoal: CommunityGoalDraft?
    @State private var editingGroupInfo = false
    @State private var showInviteSheet = false
    @State private var isReordering = false
    @Environment(\.dismiss) private var dismiss

    // Same cycling pastel vocabulary as CommunityDetailView/CategoryId+UI.
    private let pastelPalette: [Color] = [
        Color(hex: "F7C8A8"), Color(hex: "B4C8E0"), Color(hex: "C0B8E0"),
        Color(hex: "B4D4A8"), Color(hex: "E0B4C4"), Color(hex: "E8D4A8"),
    ]

    // Goal icon tiles use a separate, paler bg/deeper-icon pair per hue
    // (not pastelPalette itself at different opacities - sampled directly
    // from the reference design, where background and icon aren't simple
    // tints of one another) rather than the solid-fill pastel circles used
    // for avatars/member dots elsewhere on this screen.
    private let goalIconBgPalette: [Color] = [
        Color(hex: "F6E2D6"), Color(hex: "DFE7F1"), Color(hex: "E8E1F3"),
        Color(hex: "DEEAD7"), Color(hex: "F4E0E7"), Color(hex: "F2E7D2"),
    ]
    private let goalIconFgPalette: [Color] = [
        Color(hex: "C76F45"), Color(hex: "4F6E95"), Color(hex: "7A66AE"),
        Color(hex: "5F8A4A"), Color(hex: "B5607C"), Color(hex: "A1813F"),
    ]

    init(communityId: String) {
        self.communityId = communityId
        _viewModel = State(initialValue: CommunitySettingsViewModel(communityId: communityId))
        _inviteViewModel = State(initialValue: CommunityViewModel(communityId: communityId))
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            List {
                Section {
                    groupInfoCard
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    goalsSectionHeader
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                    ForEach($viewModel.goals) { $goal in
                        let index = viewModel.goals.firstIndex(where: { $0.id == goal.id }) ?? 0
                        goalRow(goal: goal, index: index, isFirst: index == 0, isLast: false)
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .onDelete { viewModel.removeGoal(at: $0) }
                    .onMove { viewModel.moveGoal(from: $0, to: $1) }

                    addGoalRow(isFirst: viewModel.goals.isEmpty)
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                    footerText
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if !viewModel.members.isEmpty {
                    Section {
                        membersSectionHeader
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)

                        membersCard
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                if let err = viewModel.saveError {
                    Section {
                        ErrorBanner(message: err)
                            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(isReordering ? .active : .inactive))
            .disabled(viewModel.isLoading)
            // List-based screens need the same floating-tab-bar clearance as
            // ScrollView-based ones - see Theme.tabBarClearance.
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: Theme.tabBarClearance)
            }
        }
        .navigationTitle("Group Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { circleIcon("chevron.left") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSaving {
                    Text("Saving…")
                        .font(Theme.font(15, .regular))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Button {
                        Task {
                            await viewModel.save()
                            if viewModel.saveSuccess { dismiss() }
                        }
                    } label: {
                        Text("Save")
                            .font(Theme.font(15, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(viewModel.canSave ? Theme.ink : Theme.textSecondary.opacity(0.4))
                            .clipShape(Capsule())
                    }
                    .disabled(!viewModel.canSave)
                }
            }
        }
        .task { await viewModel.load() }
        .sheet(item: $editingGoal) { draft in
            CreateEditGoalView(draft: draft) { updated in
                if let idx = viewModel.goals.firstIndex(where: { $0.id == updated.id }) {
                    viewModel.goals[idx] = updated
                }
                editingGoal = nil
            } onCancel: {
                // Remove the goal if it was just created and has no name
                if let last = viewModel.goals.last, last.id == draft.id, last.name.isEmpty {
                    viewModel.goals.removeLast()
                }
                editingGoal = nil
            }
        }
        .sheet(isPresented: $editingGroupInfo) {
            EditGroupInfoSheet(name: viewModel.editedName, description: viewModel.editedDescription) { name, description in
                viewModel.editedName = name
                viewModel.editedDescription = description
                editingGroupInfo = false
            } onCancel: {
                editingGroupInfo = false
            }
        }
        .sheet(isPresented: $showInviteSheet) {
            if let community = inviteViewModel.community {
                InviteToCommunitySheet(
                    community: community, isCreator: true, viewModel: inviteViewModel
                ) { showInviteSheet = false }
            }
        }
        .task { await inviteViewModel.load() }
    }

    private func circleIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(Theme.font(15, .regular))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 34, height: 34)
            .background(Theme.surface)
            .clipShape(Circle())
    }

    // MARK: - Group Info

    private var groupInfoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("GROUP")
                .font(Theme.font(12, .semibold))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.6)
                .padding(.bottom, 8)

            Button { editingGroupInfo = true } label: {
                VStack(spacing: 0) {
                    groupInfoRow(label: "Name", value: viewModel.editedName)
                    Divider().padding(.leading, 16)
                    groupInfoRow(
                        label: "Description",
                        value: viewModel.editedDescription.isEmpty ? "Add a description" : viewModel.editedDescription)
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    private func groupInfoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(Theme.font(15, .regular))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value)
                .font(Theme.font(15, .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right")
                .font(Theme.font(12, .regular))
                .foregroundStyle(Theme.textSecondary.opacity(0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
    }

    // MARK: - Goals

    private var goalsSectionHeader: some View {
        HStack {
            Text("DAILY GOALS · \(viewModel.totalXP) XP")
                .font(Theme.font(12, .semibold))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.6)
            Spacer()
            Button(isReordering ? "Done" : "Edit") {
                withAnimation(.spring(duration: 0.25)) { isReordering.toggle() }
            }
            .font(Theme.font(13, .regular))
            .foregroundStyle(Theme.accent)
        }
        .padding(.top, 24)
        .padding(.bottom, 6)
    }

    private var footerText: some View {
        Text("Goals appear in order. Drag to reorder. Members complete each goal daily.")
            .font(Theme.font(13))
            .foregroundStyle(Theme.textSecondary)
            .padding(.top, 2)
    }

    /// Shared background for every row inside the goals "card" - only the
    /// first and last row round their outer corners, so a stack of flush,
    /// divider-separated rows reads as one continuous card instead of the
    /// individually-boxed-with-gaps look this used to have. Applied via
    /// `.background()` on each row's own (inset) content rather than
    /// `.listRowBackground()` - the latter always stretches full-bleed to
    /// the screen edges regardless of listRowInsets, which was swallowing
    /// this card's side margins.
    private func cardRowBackground(isFirst: Bool, isLast: Bool) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? 16 : 0,
            bottomLeadingRadius: isLast ? 16 : 0,
            bottomTrailingRadius: isLast ? 16 : 0,
            topTrailingRadius: isFirst ? 16 : 0,
            style: .continuous
        )
        .fill(Theme.surface)
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }

    private func addGoalRow(isFirst: Bool) -> some View {
        Button {
            viewModel.addGoal()
            editingGoal = viewModel.goals.last
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 40, height: 40)
                    Image(systemName: "plus")
                        .font(Theme.font(16, .semibold))
                        .foregroundStyle(Theme.accent)
                }
                Text("Add a goal")
                    .font(Theme.font(16, .semibold))
                    .foregroundStyle(Theme.accent)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(cardRowBackground(isFirst: isFirst, isLast: true))
        }
        .buttonStyle(.plain)
    }

    private func goalRow(goal: CommunityGoalDraft, index: Int, isFirst: Bool, isLast: Bool) -> some View {
        Button { editingGoal = goal } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(goalIconBgPalette[index % goalIconBgPalette.count])
                            .frame(width: 40, height: 40)
                        Image(systemName: goal.icon)
                            .font(Theme.font(16, .regular))
                            .foregroundStyle(goalIconFgPalette[index % goalIconFgPalette.count])
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(goal.name.isEmpty ? "Unnamed Goal" : goal.name)
                            .font(Theme.font(16, .regular))
                            .foregroundStyle(goal.name.isEmpty ? Theme.textSecondary : Theme.textPrimary)

                        Text("\(goal.trackingType.displayName) · +\(Int(goal.xpValue) ?? 10) XP")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(Theme.font(13, .regular))
                        .foregroundStyle(Theme.textSecondary.opacity(0.4))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider().padding(.leading, 16)
            }
            .background(cardRowBackground(isFirst: isFirst, isLast: isLast))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Members

    private var membersSectionHeader: some View {
        Text("MEMBERS")
            .font(Theme.font(12, .semibold))
            .foregroundStyle(Theme.textSecondary)
            .tracking(0.6)
            .padding(.top, 16)
            .padding(.bottom, 8)
    }

    private var membersCard: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(Array(viewModel.members.prefix(6).enumerated()), id: \.element.id) { index, member in
                    ZStack {
                        Circle()
                            .fill(pastelPalette[index % pastelPalette.count].opacity(0.75))
                            .frame(width: 32, height: 32)
                        Text(String(member.username.prefix(1)).uppercased())
                            .font(Theme.font(13, .semibold))
                            .foregroundStyle(Theme.ink)
                    }
                }
            }
            Text("\(viewModel.members.count) member\(viewModel.members.count == 1 ? "" : "s")")
                .font(Theme.font(15, .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button("Invite") { showInviteSheet = true }
                .font(Theme.font(14, .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.accent.opacity(0.12))
                .clipShape(Capsule())
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Edit Group Info Sheet

private struct EditGroupInfoSheet: View {
    @State private var name: String
    @State private var description: String
    let onSave: (String, String) -> Void
    let onCancel: () -> Void

    init(name: String, description: String, onSave: @escaping (String, String) -> Void, onCancel: @escaping () -> Void) {
        _name = State(initialValue: name)
        _description = State(initialValue: description)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Group Name")
                                .font(Theme.font(14, .regular))
                                .foregroundStyle(Theme.textSecondary)
                            TextField("e.g. Gym bros", text: $name)
                                .font(Theme.font(17))
                                .padding(14)
                                .background(Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .onChange(of: name) { _, v in if v.count > 60 { name = String(v.prefix(60)) } }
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
                                    Text("What's this group about?")
                                        .font(Theme.font(15))
                                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                                        .padding(.horizontal, 14).padding(.top, 12)
                                }
                                TextEditor(text: $description)
                                    .font(Theme.font(15))
                                    .frame(height: 100)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .scrollContentBackground(.hidden)
                                    .onChange(of: description) { _, v in if v.count > 280 { description = String(v.prefix(280)) } }
                            }
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Group Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { onCancel() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { onSave(name.trimmingCharacters(in: .whitespaces), description.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        .font(Theme.font(16, .regular))
                        .foregroundStyle(Theme.ink)
                        .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
