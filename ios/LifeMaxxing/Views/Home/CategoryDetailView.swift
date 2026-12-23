import SwiftUI
import PhotosUI

struct CategoryDetailView: View {
    let categoryId: CategoryId
    var initialStat: CategoryStat?
    var onComplete: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @State private var stat: CategoryStat?
    @State private var isCompleting = false
    @State private var reward: CompleteTaskResult?
    @State private var errorMessage: String?

    // Focus timer
    private let focusTimer = FocusTimerManager.shared
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    // Fitness photo
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedPhotoData: Data?
    @State private var isUploading = false
    @State private var showingCamera = false
    @State private var showingLibraryPicker = false
    // Private history of the caller's own past check-in photos - nobody
    // else ever sees these (see getMyGymPhotos); the Friends Activity Feed
    // is text-only.
    @State private var myGymPhotos: [GymPhoto] = []

    // Screen discipline
    private let sdManager = ScreenDisciplineManager.shared
    @State private var isEditingGoal = false
    @State private var editGoalHours = 3
    @State private var editGoalMins = 0
    @State private var checkInHours = 0
    @State private var checkInMins = 0

    private var isCompletedToday: Bool {
        guard let last = stat?.lastCompletedDate else { return false }
        return last == Date().localDayString
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            if categoryId == .personalGoals {
                PersonalGoalsSectionView(categoryId: categoryId, initialStat: initialStat, onComplete: onComplete)
            } else {
                VStack(spacing: 20) {
                    heroSection
                    if let s = stat {
                        statsRow(s)
                    }
                    if categoryId == .fitness {
                        if !isCompletedToday { fitnessPhotoCard }
                        fitnessSubmitCTA
                        if !myGymPhotos.isEmpty { myGymPhotosSection }
                    } else if categoryId == .focus {
                        focusTimerCard
                        focusSubmitCTA
                        if !focusTimer.sessions.isEmpty {
                            focusSessionsList
                        }
                    } else if categoryId == .screenDiscipline {
                        screenGoalCard
                        screenCheckInSection
                    } else {
                        promptCard
                        ctaSection
                    }
                }
                .padding(.bottom, 36 + Theme.tabBarClearance)
            }
        }
        .lmBackground()
        .navigationTitle(categoryId.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            stat = initialStat
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            if categoryId == .fitness, let photos = try? await FeedAPI.shared.getMyGymPhotos() {
                myGymPhotos = photos
            }
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                // A failed/nil load (an iCloud-only photo that didn't
                // download, an unsupported format) used to leave the user
                // tapping a photo that visibly does nothing - at least say
                // so instead of silently swallowing it.
                if let data = try? await item.loadTransferable(type: Data.self) {
                    selectedPhotoData = data
                } else {
                    errorMessage = "Couldn't load that photo. Please try another one."
                }
            }
        }
        .photosPicker(isPresented: $showingLibraryPicker, selection: $selectedPhotoItem, matching: .images)
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { data in
                selectedPhotoData = data
            }
            .ignoresSafeArea()
        }
        .onAppear {
            Analytics.shared.logOnce(.firstGoalStarted(categoryId: categoryId))
            guard categoryId == .focus else { return }
            focusTimer.tick()
        }
        // Every completion path (plain, focus session, workout photo, screen
        // time) ends by assigning the server's response to `reward`, so this
        // is the one place that sees a confirmed XP award without duplicating
        // anything. Values come straight off the decoded response.
        .onChange(of: reward != nil) { _, hasReward in
            guard hasReward, let result = reward else { return }
            Analytics.shared.logOnce(.firstGoalCompleted(categoryId: categoryId))
            Analytics.shared.logOnce(.firstXPReceived(
                categoryId: categoryId,
                xpAwarded: result.finalXPAwarded,
                resultingRank: result.newRank.rawValue
            ))
        }
        .onReceive(ticker) { _ in
            guard categoryId == .focus else { return }
            focusTimer.tick()
        }
        .overlay {
            if let r = reward {
                XPRewardOverlay(result: r) { reward = nil }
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

    // MARK: - Hero

    private var heroSection: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(categoryId.color)

            Image(systemName: categoryId.systemImageName)
                .font(Theme.font(141))
                .foregroundStyle(.black.opacity(0.07))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(16)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.white.opacity(0.45))
                        .frame(width: 56, height: 56)
                    Image(systemName: categoryId.systemImageName)
                        .font(Theme.font(27, .regular))
                        .foregroundStyle(Theme.ink.opacity(0.75))
                }
                Text(categoryId.displayName)
                    .font(Theme.font(27))
                    .foregroundStyle(Theme.ink)
            }
            .padding(24)
        }
        .frame(height: 210)
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    // MARK: - Stats

    private func statsRow(_ s: CategoryStat) -> some View {
        HStack(spacing: 12) {
            statTile(value: "\(s.currentStreak)", label: "Streak", icon: "flame.fill", iconColor: .orange)
            statTile(value: "\(s.longestStreak)", label: "Best", icon: "trophy.fill", iconColor: Color(hex: "E6A800"))
            statTile(
                value: isCompletedToday ? "Done" : "–",
                label: "Today",
                icon: isCompletedToday ? "checkmark.circle.fill" : "circle",
                iconColor: isCompletedToday ? Theme.accentGreen : Theme.textSecondary
            )
        }
        .padding(.horizontal, 20)
    }

    private func statTile(value: String, label: String, icon: String, iconColor: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(Theme.font(16, .regular))
                .foregroundStyle(iconColor)
            Text(value)
                .font(Theme.font(18))
                .foregroundStyle(Theme.textPrimary)
            Text(label)
                .font(Theme.font(11, .regular))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 3)
    }

    // MARK: - Prompt (non-special categories)

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today's Challenge")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)

            Text(categoryId.questPrompt)
                .font(Theme.font(15))
                .foregroundStyle(Theme.textPrimary)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 20)
    }

    // MARK: - CTA (non-special categories)

    private var ctaSection: some View {
        Group {
            if isCompletedToday {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Theme.font(23))
                        .foregroundStyle(Theme.accentGreen)
                    Text("Completed for today — great work!")
                        .font(Theme.font(16, .regular))
                        .foregroundStyle(Theme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
            } else {
                Button {
                    Task { await complete() }
                } label: {
                    if isCompleting {
                        HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                            }
                        }
                    } else {
                        Text("Mark as Done Today")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isCompleting)
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Fitness: Photo Card

    private var fitnessPhotoCard: some View {
        VStack(spacing: 10) {
            // No card background behind this - the polaroid itself (the
            // exact object this becomes once submitted) is the whole
            // visual, floating directly on the page like it does in the
            // community goal feed.
            PolaroidPhotoFrame(
                image: selectedPhotoData.flatMap { UIImage(data: $0) },
                title: "Take a Gym Photo",
                subtitle: "Show your workout or a pump pic — your friends will see it!",
                action: openCamera
            )
            .frame(maxWidth: .infinity, alignment: .center)

            // Always available, not just after a photo's been taken - the
            // camera is the default above, this is the escape hatch for
            // picking an existing photo instead.
            Button {
                showingLibraryPicker = true
            } label: {
                Text("Choose from Library")
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    /// Camera first, matching how taking a gym photo actually happens in the
    /// moment - but the Simulator (and any device with no camera) can't
    /// show one at all, so this falls back to the library instead of
    /// presenting a blank/broken sheet.
    private func openCamera() {
        if CameraPicker.isAvailable {
            showingCamera = true
        } else {
            showingLibraryPicker = true
        }
    }

    // MARK: - Fitness: Submit CTA

    private var fitnessSubmitCTA: some View {
        Group {
            if isCompletedToday {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(Theme.font(23))
                        .foregroundStyle(Theme.accentGreen)
                    Text("Workout logged for today — nice work!")
                        .font(Theme.font(16, .regular))
                        .foregroundStyle(Theme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
            } else {
                Button {
                    Task { await submitWorkout() }
                } label: {
                    if isUploading || isCompleting {
                        HStack(spacing: 10) {
                            HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                            }
                        }
                            Text(isUploading ? "Uploading Photo…" : "Logging Workout…")
                        }
                    } else {
                        Text("Log Workout")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isUploading || isCompleting || selectedPhotoData == nil)
                .padding(.horizontal, 20)

                if selectedPhotoData == nil {
                    Text("Choose a gym photo above to submit")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
    }

    // MARK: - Fitness: Private Photo History

    /// Private to this account - see GymPhoto's doc comment. Nothing here
    /// is ever sent to a friend or shown in the Activity Feed.
    private var myGymPhotosSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(Theme.font(11, .regular))
                Text("Your Gym Photos · last 7 days · only you can see these")
                    .font(Theme.font(12))
                    .textCase(.uppercase)
                    .tracking(0.6)
            }
            .foregroundStyle(Theme.textSecondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(myGymPhotos) { photo in
                        AsyncImage(url: URL(string: photo.photoUrl)) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            case .failure:
                                Color(hex: "E8E8E4").overlay(
                                    Image(systemName: "photo").foregroundStyle(Theme.textSecondary)
                                )
                            default:
                                Color(hex: "E8E8E4").shimmer()
                            }
                        }
                        .frame(width: 110, height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Focus: Timer Card

    private var focusTimerCard: some View {
        VStack(spacing: 24) {
            HStack(alignment: .center) {
                Text(focusTimer.isSubmittedToday
                     ? "Session \(focusTimer.sessions.count + 1)"
                     : "Study Timer")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                if focusTimer.isRunning {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                            .phaseAnimator([1.0, 0.3]) { dot, opacity in
                                dot.opacity(opacity)
                            } animation: { _ in .easeInOut(duration: 0.7) }
                        Text("Recording")
                            .font(Theme.font(12, .regular))
                            .foregroundStyle(.red)
                    }
                }
            }

            Text(focusTimer.formatted(focusTimer.displaySeconds))
                .font(Theme.font(45))
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.numericText())
                .animation(.linear(duration: 0.15), value: Int(focusTimer.displaySeconds))
                .frame(maxWidth: .infinity)

            Button {
                focusTimer.toggleTimer()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: focusTimer.isRunning ? "pause.fill" : "play.fill")
                        .font(Theme.font(17))
                    Text(focusTimer.isRunning ? "Pause" : (focusTimer.hasTime ? "Resume" : "Start Session"))
                        .font(Theme.font(17, .regular))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .animation(.spring(duration: 0.25), value: focusTimer.isRunning)

            if !focusTimer.hasTime && !focusTimer.isRunning {
                Text("Stay in the app to keep the timer running. Leaving pauses it.")
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            } else if !focusTimer.meetsMinimumDuration {
                Text("Sessions need at least 30 min to earn XP.")
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 20)
    }

    // MARK: - Focus: Submit CTA

    private var focusSubmitCTA: some View {
        Group {
            if focusTimer.isSubmittedToday || isCompletedToday {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(Theme.font(23))
                            .foregroundStyle(Theme.accentGreen)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Session logged — keep it up!")
                                .font(Theme.font(16, .regular))
                                .foregroundStyle(Theme.textPrimary)
                            Text("Total today: \(focusTimer.formatted(focusTimer.totalSecondsToday))")
                                .font(Theme.font(13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(20)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if focusTimer.hasTime {
                        Button {
                            Task { await submitFocusSession() }
                        } label: {
                            if isCompleting {
                                HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                            }
                        }
                            } else {
                                Text("Submit New Session")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isCompleting)

                        if !focusTimer.meetsMinimumDuration {
                            Text("Keep going — sessions need at least 30 min to earn XP")
                                .font(Theme.font(13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 8) {
                    Button {
                        Task { await submitFocusSession() }
                    } label: {
                        if isCompleting {
                            HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                            }
                        }
                        } else {
                            Text("Submit Session")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isCompleting || !focusTimer.hasTime)
                    .padding(.horizontal, 20)

                    if !focusTimer.hasTime {
                        Text("Start a session above to log your study time")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textSecondary)
                    } else if !focusTimer.meetsMinimumDuration {
                        Text("Keep going — sessions need at least 30 min to earn XP")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Screen Discipline: Goal Card

    private var screenGoalCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isEditingGoal {
                Text("Set Daily Goal")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                    .textCase(.uppercase)
                    .tracking(0.8)

                Text("Aim to stay under this much screen time:")
                    .font(Theme.font(15))
                    .foregroundStyle(Theme.textPrimary)

                HStack(spacing: 0) {
                    Picker("Hours", selection: $editGoalHours) {
                        ForEach(0..<13) { Text("\($0)h").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity)

                    Picker("Minutes", selection: $editGoalMins) {
                        ForEach(0..<60) { Text("\($0)m").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity)
                }
                .frame(height: 120)

                HStack(spacing: 12) {
                    Button("Cancel") {
                        withAnimation(.spring(duration: 0.3)) { isEditingGoal = false }
                    }
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Button("Save Goal") {
                        sdManager.setGoal(editGoalHours * 60 + editGoalMins)
                        withAnimation(.spring(duration: 0.3)) { isEditingGoal = false }
                    }
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.ink)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .disabled(editGoalHours == 0 && editGoalMins == 0)
                }
            } else {
                HStack {
                    Text("Daily Goal")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                        .textCase(.uppercase)
                        .tracking(0.8)
                    Spacer()
                    if !sdManager.isSubmittedToday && !isCompletedToday {
                        Button("Edit") {
                            editGoalHours = sdManager.goalMinutes / 60
                            editGoalMins = sdManager.goalMinutes % 60
                            withAnimation(.spring(duration: 0.3)) { isEditingGoal = true }
                        }
                        .font(Theme.font(14, .regular))
                        .foregroundStyle(Theme.textSecondary)
                    }
                }

                Text("≤ \(formatMinutes(sdManager.goalMinutes)) per day")
                    .font(Theme.font(23))
                    .foregroundStyle(Theme.textPrimary)

                Text("Open Settings → Screen Time → See All Activity to find today's total.")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 20)
        .animation(.spring(duration: 0.3), value: isEditingGoal)
    }

    // MARK: - Screen Discipline: Check-In Section

    private var screenCheckInSection: some View {
        Group {
            if isCompletedToday || sdManager.isSubmittedToday {
                let met = sdManager.metGoalToday
                HStack(spacing: 12) {
                    Image(systemName: met == false ? "arrow.up.circle.fill" : "checkmark.circle.fill")
                        .font(Theme.font(23))
                        .foregroundStyle(met == false ? Color.orange : Theme.accentGreen)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(met == false
                             ? "Over today — keep working at it."
                             : "Under your goal — great job!")
                            .font(Theme.font(16, .regular))
                            .foregroundStyle(Theme.textPrimary)
                        if let mins = sdManager.todayMinutes {
                            Text("\(formatMinutes(mins)) used vs ≤ \(formatMinutes(sdManager.goalMinutes)) goal")
                                .font(Theme.font(13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer()
                }
                .padding(20)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Today's Check-In")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textSecondary)
                            .textCase(.uppercase)
                            .tracking(0.8)

                        Text("How much screen time did you log today?")
                            .font(Theme.font(16))
                            .foregroundStyle(Theme.textPrimary)

                        HStack(spacing: 0) {
                            Picker("Hours", selection: $checkInHours) {
                                ForEach(0..<13) { Text("\($0)h").tag($0) }
                            }
                            .pickerStyle(.wheel)
                            .frame(maxWidth: .infinity)

                            Picker("Minutes", selection: $checkInMins) {
                                ForEach(0..<60) { Text("\($0)m").tag($0) }
                            }
                            .pickerStyle(.wheel)
                            .frame(maxWidth: .infinity)
                        }
                        .frame(height: 120)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)

                    Button {
                        Task { await submitScreenTime() }
                    } label: {
                        if isCompleting {
                            HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                            }
                        }
                        } else {
                            Text("Submit Check-In")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isCompleting || (checkInHours == 0 && checkInMins == 0))
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Helpers

    // MARK: - Focus: Sessions List

    private var focusSessionsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Today's Sessions")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)

            ForEach(Array(focusTimer.sessions.enumerated()), id: \.element.id) { index, session in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Session \(index + 1)")
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.textPrimary)
                        HStack(spacing: 4) {
                            Text(shortTime(session.startedAt))
                            Text("→")
                            Text(shortTime(session.submittedAt))
                        }
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(focusTimer.formatted(session.seconds))
                            .font(Theme.font(15))
                            .foregroundStyle(Theme.textPrimary)
                        if session.xpEarned > 0 {
                            Text("+\(session.xpEarned) XP")
                                .font(Theme.font(11))
                                .foregroundStyle(Theme.accentGreen)
                        }
                    }
                }
                .padding(14)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.03), radius: 6, x: 0, y: 2)
            }
        }
        .padding(.horizontal, 20)
    }

    private func shortTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        return f.string(from: date)
    }

    // MARK: - Helpers

    private func formatMinutes(_ total: Int) -> String {
        let h = total / 60, m = total % 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    // MARK: - Actions

    private func complete() async {
        isCompleting = true
        errorMessage = nil
        defer { isCompleting = false }
        do {
            reward = try await TasksAPI.shared.completeTask(categoryId: categoryId)
            appState.completedTodayIds.insert(categoryId)
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            onComplete?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitFocusSession() async {
        isCompleting = true
        errorMessage = nil
        defer { isCompleting = false }
        do {
            let duration = Int(focusTimer.accumulatedSeconds)
            let result = try await TasksAPI.shared.completeTask(categoryId: categoryId, durationSeconds: duration)
            focusTimer.markSubmitted(xpEarned: result.finalXPAwarded)
            // Sessions under the 30-minute minimum are intentionally worth 0
            // XP (see MIN_FOCUS_SECONDS_FOR_XP in xpRules.js) - skip the
            // celebratory XPRewardOverlay for those, since a "+0 XP" popup
            // would read as broken rather than as "no reward yet".
            if result.finalXPAwarded > 0 {
                reward = result
            }
            appState.completedTodayIds.insert(categoryId)
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            onComplete?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitWorkout() async {
        guard let photoData = selectedPhotoData else { return }
        errorMessage = nil

        do {
            isUploading = true
            let urlResponse = try await FeedAPI.shared.getUploadUrl()
            // Compress to JPEG before upload
            let jpeg = UIImage(data: photoData)?.jpegData(compressionQuality: 0.7) ?? photoData
            try await FeedAPI.shared.uploadPhoto(jpeg, to: urlResponse.uploadUrl)
            isUploading = false

            isCompleting = true
            reward = try await TasksAPI.shared.completeTask(categoryId: categoryId, photoS3Key: urlResponse.s3Key)
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            if let photos = try? await FeedAPI.shared.getMyGymPhotos() {
                myGymPhotos = photos
            }
            appState.completedTodayIds.insert(categoryId)
            onComplete?()
        } catch {
            isUploading = false
            isCompleting = false
            errorMessage = error.localizedDescription
        }
        isCompleting = false
    }

    private func submitScreenTime() async {
        isCompleting = true
        errorMessage = nil
        defer { isCompleting = false }
        do {
            reward = try await TasksAPI.shared.completeTask(categoryId: categoryId)
            sdManager.submitToday(checkInHours * 60 + checkInMins)
            appState.completedTodayIds.insert(categoryId)
            if let fresh = try? await ProfileAPI.shared.getCategories()
                .first(where: { $0.categoryId == categoryId }) {
                stat = fresh
            }
            onComplete?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

}
