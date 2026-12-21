import SwiftUI
import PhotosUI

fileprivate func formatNumber(_ value: Double) -> String {
    value.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", value) : String(format: "%g", value)
}

struct CommunityGoalFeedView: View {
    let communityId: String
    @State private var viewModel: CommunityGoalViewModel

    // Completion form - inline on this screen (like the personal Fitness
    // category screen) rather than a separate sheet, so logging a goal is
    // one screen, not two.
    @State private var text = ""
    @State private var numericText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImageData: Data?
    @State private var selectedImage: UIImage?
    @State private var showPhotoPicker = false
    @State private var showingCamera = false
    @State private var xpFlyoutAmount: Int?

    init(communityId: String, goal: CommunityGoal) {
        self.communityId = communityId
        _viewModel = State(initialValue: CommunityGoalViewModel(communityId: communityId, goal: goal))
    }

    private var isCompletedToday: Bool { viewModel.goal.myCompletion != nil }
    // Once completed today, the goal is locked for the rest of the day - the
    // backend's conditional write already rejects a second /complete call
    // for the same day/goal/user with a 409, so there was never a working
    // "update" path to offer here.
    private var showingForm: Bool { !isCompletedToday }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    goalHeaderCard

                    if let err = viewModel.submitError {
                        Text(err)
                            .font(Theme.font(14))
                            .foregroundStyle(Color(hex: "FF4444"))
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .background(Color(hex: "FF4444").opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if isCompletedToday {
                        completedCard
                    }

                    if showingForm {
                        if viewModel.goal.trackingType.needsPhoto { photoSection }
                        if viewModel.goal.trackingType.needsNumber { numericSection }
                        if viewModel.goal.trackingType.needsText { textSection }
                        submitButton
                    }

                    feedSection
                }
                .padding(20)
                .padding(.bottom, Theme.tabBarClearance)
            }
            .refreshable { await viewModel.loadFeed() }
        }
        .navigationTitle(viewModel.goal.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadFeed() }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    selectedImageData = data
                    selectedImage = UIImage(data: data)
                } else {
                    viewModel.submitError = "Couldn't load that photo. Please try another one."
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { data in
                selectedImageData = data
                selectedImage = UIImage(data: data)
            }
            .ignoresSafeArea()
        }
        // Community XP lives in a separate pool from the app's main totalXP
        // (communityXP on the community membership row, not UsersTable) -
        // it never affects rank, so this deliberately isn't the mascot/
        // confetti treatment from a real completion, just a quick number
        // flying off to the corner.
        .onChange(of: viewModel.submitSuccess) { _, success in
            guard success, let xp = viewModel.lastResult?.xpAwarded, xp > 0 else { return }
            xpFlyoutAmount = xp
        }
        .overlay {
            if let amount = xpFlyoutAmount {
                CommunityXPFlyout(amount: amount) { xpFlyoutAmount = nil }
            }
        }
    }

    /// Camera first, matching how logging a goal in the moment actually
    /// happens - falls back to the library on the Simulator or any device
    /// with no camera, which would otherwise show a blank/broken sheet.
    private func openCamera() {
        if CameraPicker.isAvailable {
            showingCamera = true
        } else {
            showPhotoPicker = true
        }
    }

    // MARK: - Goal Header

    private var goalHeaderCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.accent.opacity(0.15))
                    .frame(width: 60, height: 60)
                Image(systemName: viewModel.goal.icon)
                    .font(Theme.font(25, .regular))
                    .foregroundStyle(Theme.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.goal.name)
                    .font(Theme.font(19))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 6) {
                    Image(systemName: goalTrackingIcon(viewModel.goal.trackingType))
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                    Text("\(numericGoalSubtitle(viewModel.goal) ?? viewModel.goal.trackingType.displayName) · +\(viewModel.goal.xpValue) XP")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                }
                if let desc = viewModel.goal.description {
                    Text(desc)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(16)
        .cardStyle()
    }

    // MARK: - Completed state

    private var completedCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(Theme.font(19))
                .foregroundStyle(Theme.accentGreen)
            Text("Completed Today")
                .font(Theme.font(16, .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
        }
        .padding(16)
        .background(Theme.accentGreen.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.accentGreen.opacity(0.3), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Completion form

    private var photoSection: some View {
        VStack(spacing: 10) {
            // No card background behind this - the polaroid itself (the
            // exact object this becomes once submitted, see
            // completionCard's polaroid(photoUrl:caption:) below) is the
            // whole visual, floating directly on the page.
            PolaroidPhotoFrame(
                image: selectedImage,
                title: "Take a Photo",
                showsConfirmedBorder: true,
                action: openCamera
            )
            .frame(maxWidth: .infinity, alignment: .center)

            // Always available, not just after a photo's been taken - the
            // camera is the default above, this is the escape hatch for
            // picking an existing photo instead.
            Button {
                showPhotoPicker = true
            } label: {
                Text("Choose from Library")
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var numericSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Today's Number")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textSecondary)
                    .textCase(.uppercase)
                    .tracking(0.6)
                if let target = viewModel.goal.targetValue, let unit = viewModel.goal.unit {
                    Spacer()
                    Text("Goal: \((viewModel.goal.direction == .atMost ? "≤" : "≥")) \(formatNumber(target)) \(unit)")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            HStack {
                TextField("0", text: $numericText)
                    .keyboardType(.decimalPad)
                    .font(Theme.font(17))
                    .padding(14)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if let unit = viewModel.goal.unit {
                    Text(unit)
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)
    }

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Message")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textSecondary)
                    .textCase(.uppercase)
                    .tracking(0.6)
                Spacer()
                Text("\(text.count)/500")
                    .font(Theme.font(12))
                    .foregroundStyle(text.count > 450 ? Color(hex: "FF4444") : Theme.textSecondary)
            }

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Share your thoughts or takeaway…")
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                        .padding(.horizontal, 14).padding(.top, 12)
                }
                TextEditor(text: $text)
                    .font(Theme.font(15))
                    .frame(minHeight: 100, maxHeight: 180)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .scrollContentBackground(.hidden)
                    .onChange(of: text) { _, v in if v.count > 500 { text = String(v.prefix(500)) } }
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.surfaceSecondary, lineWidth: 1)
            )
        }
    }

    private var submitButton: some View {
        // Only ever shown via showingForm, which is exactly "not completed
        // today" - so there's no stale myCompletion/"Update" case to handle
        // here anymore.
        let canSubmit: Bool = {
            if viewModel.goal.trackingType.needsPhoto && selectedImageData == nil { return false }
            if viewModel.goal.trackingType.needsText && text.trimmingCharacters(in: .whitespaces).isEmpty { return false }
            if viewModel.goal.trackingType.needsNumber && Double(numericText) == nil { return false }
            return true
        }()

        return Button {
            Task {
                await viewModel.submit(
                    text: text.isEmpty ? nil : text, imageData: selectedImageData,
                    numericValue: Double(numericText))
            }
        } label: {
            Group {
                if viewModel.isSubmitting {
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle().fill(Color.white.opacity(0.8)).frame(width: 6, height: 6)
                        }
                    }
                } else {
                    Text("Submit")
                        .font(Theme.font(17, .regular))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(canSubmit ? Theme.ink : Theme.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(!canSubmit || viewModel.isSubmitting)
    }

    // MARK: - Feed

    private var feedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today's Completions")
                .font(Theme.font(14))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
                .tracking(0.8)

            if viewModel.isLoadingFeed && viewModel.feedPosts.isEmpty {
                FeedSkeletonView().padding(.top, 8)
            } else if viewModel.feedPosts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .font(Theme.font(33)).foregroundStyle(Theme.textSecondary.opacity(0.4))
                    Text("No completions yet today")
                        .font(Theme.font(15)).foregroundStyle(Theme.textSecondary)
                    Text("Be the first!")
                        .font(Theme.font(13)).foregroundStyle(Theme.textSecondary.opacity(0.7))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                // Wider than before - once the note/polaroid treatment
                // dropped its white card background, 12pt between entries
                // read as cluttered with nothing to visually separate them.
                VStack(spacing: 24) {
                    ForEach(viewModel.feedPosts) { post in
                        completionCard(post: post)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func completionCard(post: CommunityGoalCompletion) -> some View {
        if let photoUrl = post.photoUrl {
            // A picture turns the whole completion into a polaroid - photo
            // up top with its own caption baked into the paper frame, the
            // who/when meta sitting below it rather than inside a card.
            VStack(alignment: .leading, spacing: 10) {
                polaroid(photoUrl: photoUrl, caption: post.text)
                    .frame(maxWidth: .infinity, alignment: .center)
                completionMetaRow(post: post)
            }
        } else {
            // No photo - same pattern as the polaroid: the content (note or
            // numeric badge) floats directly on the page first, with the
            // who/when meta underneath, no card background behind either.
            VStack(alignment: .leading, spacing: 10) {
                // Numeric goals (e.g. "1 gallon of water") deliberately show
                // only who completed it and when - no logged number, no
                // checkmark/miss badge. Text goals are unaffected (photo/both
                // always have a photoUrl, so they never reach this branch).
                if viewModel.goal.trackingType != .numeric, let value = post.numericValue {
                    HStack(spacing: 6) {
                        Image(systemName: (post.metTarget ?? true) ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle((post.metTarget ?? true) ? Theme.accentGreen : Color(hex: "FF4444"))
                        Text(formatNumber(value))
                            .font(Theme.font(15, .regular))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let text = post.text, !text.isEmpty {
                    tornPaperNote(text: text)
                }

                completionMetaRow(post: post)
            }
        }
    }

    private func completionMetaRow(post: CommunityGoalCompletion) -> some View {
        let rowContent = HStack(spacing: 10) {
            userAvatar(post: post)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(post.username)
                        .font(Theme.font(15, .regular))
                        .foregroundStyle(Theme.textPrimary)
                    if post.isMe {
                        Text("you")
                            .font(Theme.font(11))
                            .foregroundStyle(Theme.accentGreen)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.accentGreen.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                Text(timeAgo(post.completedAt))
                    .font(Theme.font(12)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
        }

        // Same tap-to-profile pattern as the community leaderboard row
        // (CommunityDetailView.leaderboardRow) - resolves against
        // UserProfileNavigationTarget's existing .navigationDestination,
        // registered up at the tab root, not locally in this file.
        if post.isMe {
            return AnyView(rowContent)
        } else {
            return AnyView(
                NavigationLink(value: UserProfileNavigationTarget(sub: post.userSub, initialUsername: post.username)) {
                    rowContent
                }
                .buttonStyle(.plain)
            )
        }
    }

    /// A portrait photo in a tilted Polaroid frame, taped at the top, with
    /// its caption living in the frame's own bottom margin - left-aligned
    /// and starting right under the photo (not centered mid-strip) with a
    /// short underline, like a quick handwritten note rather than a title.
    private func polaroid(photoUrl: String, caption: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AsyncImage(url: URL(string: photoUrl)) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().aspectRatio(4.0 / 5.0, contentMode: .fill)
                default:
                    Color(hex: "E8E8E4").aspectRatio(4.0 / 5.0, contentMode: .fill).shimmer()
                }
            }
            .clipped()
            .padding(.horizontal, 18)
            .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                if let caption, !caption.isEmpty {
                    Text(caption)
                        .font(.custom("Georgia-Italic", size: 14))
                        .italic()
                        .foregroundStyle(Color(hex: "3A2E22"))
                        .lineLimit(3)
                    Rectangle()
                        .fill(Color(hex: "3A2E22").opacity(0.35))
                        .frame(width: 46, height: 1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: 300)
        .background(Color(hex: "FAF6ED"))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.black.opacity(0.05), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 6)
        .rotationEffect(.degrees(-1.5))
        .padding(.top, 6)
        .overlay(alignment: .top) {
            washiTape.offset(y: -5)
        }
    }

    private func userAvatar(post: CommunityGoalCompletion) -> some View {
        Group {
            if let url = post.avatarUrl.flatMap(URL.init) {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        initialsCircle(post.username)
                    }
                }
            } else {
                initialsCircle(post.username)
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
    }

    private func initialsCircle(_ username: String) -> some View {
        ZStack {
            Circle().fill(Color(hex: "C5B5F5").opacity(0.5))
            Text(String(username.prefix(1)).uppercased())
                .font(Theme.font(15)).foregroundStyle(Theme.ink)
        }
    }

    // MARK: - Torn-paper note (completion comment)

    /// The comment reads as a torn scrap of paper taped to the card below
    /// it, rather than another flat rounded chip - a washi-tape strip
    /// overlaps the seam above it so the two pieces read as physically
    /// attached. `.background`/`.overlay` here (not a ZStack) so the paper
    /// shape and tape are always sized and positioned relative to the
    /// text's own final frame, whatever length the comment turns out to be.
    private func tornPaperNote(text: String) -> some View {
        Text(text)
            .font(.custom("Georgia-Italic", size: 17))
            .italic()
            .foregroundStyle(Color(hex: "3A2E22"))
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                TornPaperShape()
                    .fill(Color(hex: "F3ECD9"))
                    .shadow(color: .black.opacity(0.16), radius: 3, x: 0, y: 2)
            )
            .overlay(alignment: .top) {
                washiTape
                    .offset(y: -11)
            }
    }

    // Shared with PolaroidPhotoFrame's pre-submission skeleton (see
    // DesignSystem.swift) so the tape can never visually drift between the
    // two - this is the same tape, not a lookalike.
    private var washiTape: some View { PolaroidWashiTape() }

    private func goalTrackingIcon(_ type: CommunityGoal.TrackingType) -> String {
        switch type {
        case .photo: return "camera.fill"
        case .text: return "text.bubble.fill"
        case .both: return "camera.badge.plus"
        case .numeric: return "number"
        }
    }

    private func numericGoalSubtitle(_ goal: CommunityGoal) -> String? {
        guard goal.trackingType == .numeric, let target = goal.targetValue, let unit = goal.unit else { return nil }
        let directionText = goal.direction == .atMost ? "At most" : "At least"
        return "\(directionText) \(formatNumber(target)) \(unit)"
    }

    private func timeAgo(_ iso: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        let s = Int(-date.timeIntervalSinceNow)
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86400 { return "\(s / 3600)h ago" }
        return "\(s / 86400)d ago"
    }
}

/// A deckle/torn-paper-edge rectangle - the top and bottom edges wobble
/// instead of running straight, so a shape filled with this reads as a torn
/// scrap of paper rather than just another flat rounded card. The wobble is
/// a fixed sine pattern (not randomized), so it stays stable across re-renders
/// instead of jittering every time the view redraws.
private struct TornPaperShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let amplitude: CGFloat = 2.5
        let step: CGFloat = 6

        func edgeY(_ x: CGFloat, base: CGFloat, phase: CGFloat) -> CGFloat {
            base
                + sin(x / 9 + phase) * amplitude
                + sin(x / 3.3 + phase * 1.7) * (amplitude * 0.4)
        }

        var path = Path()
        path.move(to: CGPoint(x: 0, y: edgeY(0, base: 0, phase: 0)))
        var x: CGFloat = 0
        while x <= w {
            path.addLine(to: CGPoint(x: x, y: edgeY(x, base: 0, phase: 0)))
            x += step
        }
        path.addLine(to: CGPoint(x: w, y: edgeY(w, base: h, phase: 5)))
        x = w
        while x >= 0 {
            path.addLine(to: CGPoint(x: x, y: edgeY(x, base: h, phase: 5)))
            x -= step
        }
        path.closeSubpath()
        return path
    }
}
