import SwiftUI

/// Renders ONLY what the server returned from POST /tasks/complete -
/// never a locally-guessed XP/streak/rank value.
///
/// A rank-up always plays the same quick "mascot eats the XP" moment an
/// ordinary completion gets first - the celebration isn't a replacement for
/// that, it's what happens right after, once the everyday moment has had
/// its beat. Keeps the two feeling like the same mascot on the same day,
/// just one of those days turned out to be a big one.
struct XPRewardOverlay: View {
    let result: CompleteTaskResult
    var onDismiss: () -> Void = {}

    @State private var cardAppeared = false
    @State private var mascotAppeared = false
    @State private var badgeAppeared = false
    @State private var glowPulse = false
    @State private var isDismissing = false

    // Normal-completion "eating" sequence only.
    @State private var numberOffered = false
    @State private var isEating = false
    @State private var bitten = false
    @State private var labelAppeared = false

    // Flips true only once the eat animation above has had its moment -
    // see beginRankUpCelebration(). Until then, a rank-up completion looks
    // identical to an everyday one.
    @State private var showingRankUpCelebration = false

    private var isRankUp: Bool { result.rankChanged }
    private var inCelebration: Bool { isRankUp && showingRankUpCelebration }

    var body: some View {
        ZStack {
            Color.black.opacity(cardAppeared ? (inCelebration ? 0.5 : 0.25) : 0)
                .ignoresSafeArea()

            if inCelebration {
                ConfettiField()
            }

            Group {
                if inCelebration {
                    rankUpCard
                } else {
                    normalContent
                }
            }
            .opacity(isDismissing ? 0 : 1)
            .scaleEffect(isDismissing ? 0.92 : 1)
        }
        .onAppear { animateIn() }
        .onTapGesture { dismiss() }
    }

    // MARK: - Normal completion: mascot eats the XP

    private var normalContent: some View {
        VStack(spacing: 16) {
            ZStack {
                mascotView(size: 116)
                    .scaleEffect(x: bitten ? 1.08 : 1, y: bitten ? 0.9 : 1, anchor: .bottom)
                    .scaleEffect(mascotAppeared ? 1 : 0.4)
                    .opacity(mascotAppeared ? 1 : 0)

                // The number itself travels down into the mascot and
                // vanishes - there's no separate "bite" sprite, so the
                // squash on the mascot above is what has to sell the eat.
                Text("+\(result.finalXPAwarded)")
                    .font(Theme.font(32, .bold))
                    .foregroundStyle(Theme.ink)
                    .scaleEffect(isEating ? 0.1 : (numberOffered ? 1 : 0.4))
                    .opacity(isEating ? 0 : (numberOffered ? 1 : 0))
                    .offset(y: isEating ? 6 : -78)

                EatBurst(trigger: bitten)
            }
            .frame(height: 150)

            Text("+\(result.finalXPAwarded) XP")
                .font(Theme.font(17, .semibold))
                .foregroundStyle(Theme.textPrimary)
                .opacity(labelAppeared ? 1 : 0)
                .offset(y: labelAppeared ? 0 : 6)
        }
        .scaleEffect(cardAppeared ? 1 : 0.9)
        .opacity(cardAppeared ? 1 : 0)
    }

    // MARK: - Rank up

    private var rankUpCard: some View {
        VStack(spacing: 20) {
            ZStack {
                // Soft, slowly-breathing gold halo behind the mascot -
                // never a hard/bright flash, matching the app's ambient-
                // shadow-only depth language even at its most celebratory.
                Circle()
                    .fill(Color(hex: "FFE7B8").opacity(0.4))
                    .frame(width: glowPulse ? 200 : 165)
                Circle()
                    .fill(Color(hex: "FFD37A").opacity(0.3))
                    .frame(width: glowPulse ? 150 : 125)
                    .blur(radius: 6)

                mascotView(size: 150)
                    .scaleEffect(mascotAppeared ? 1 : 0.3)
                    .opacity(mascotAppeared ? 1 : 0)
            }
            .frame(height: 190)

            Text("RANK UP!")
                .font(Theme.font(26, .bold))
                .foregroundStyle(Color(hex: "B5750A"))
                .tracking(0.5)
                .scaleEffect(badgeAppeared ? 1 : 0.6)
                .opacity(badgeAppeared ? 1 : 0)

            HStack(spacing: 7) {
                Image(systemName: "trophy.fill")
                    .foregroundStyle(Color(hex: "7A3C10"))
                Text(result.newRank.displayName)
                    .font(Theme.font(18, .semibold))
                    .foregroundStyle(Color(hex: "7A3C10"))
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .background(Color(hex: "FFE07A").opacity(0.6))
            .clipShape(Capsule())
            .scaleEffect(badgeAppeared ? 1 : 0.6)
            .opacity(badgeAppeared ? 1 : 0)
        }
    }

    // MARK: - Mascot

    private func mascotView(size: CGFloat) -> some View {
        let needsShadow = result.newRank.mascotNeedsCodeDrawnShadow
        return ZStack(alignment: .bottom) {
            if needsShadow {
                Ellipse()
                    .fill(Color(hex: "C9A98A").opacity(0.3))
                    .frame(width: size * 1.1, height: size * 0.26)
                    .offset(y: size * 0.05)
            }
            Image(result.newRank.mascotImageName)
                .resizable()
                .scaledToFit()
                .frame(width: size * (needsShadow ? 0.85 : 1.0))
        }
    }

    // MARK: - Choreography

    private func animateIn() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
            cardAppeared = true
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        withAnimation(.spring(response: 0.55, dampingFraction: 0.58).delay(0.08)) {
            mascotAppeared = true
        }

        // The mascot "eats" the number instead of a static counter - offer
        // it, bite it, then settle into the small persistent readout. Plays
        // identically whether or not this completion also ranked someone
        // up - see beginRankUpCelebration() for what happens next in that case.
        withAnimation(.spring(response: 0.4, dampingFraction: 0.65).delay(0.25)) {
            numberOffered = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.58) {
            withAnimation(.easeIn(duration: 0.22)) { isEating = true }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.4)) { bitten = true }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bitten = false }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                labelAppeared = true
            }
        }

        if isRankUp {
            // Give the everyday moment its full beat before the bigger
            // celebration takes over, rather than cutting it short.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                beginRankUpCelebration()
            }
            return
        }

        // No tap required - this is a quick, everyday moment, not a card
        // someone needs to actively clear. Give just enough time to read
        // the number after it settles, then dismiss on its own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
            dismiss()
        }
    }

    /// Takes over right after the everyday eat animation settles - resets
    /// the entrance flags so the mascot/badge animate in fresh at their
    /// bigger rank-up size and position, rather than just popping in at
    /// wherever the eat animation left them.
    private func beginRankUpCelebration() {
        mascotAppeared = false
        showingRankUpCelebration = true

        withAnimation(.spring(response: 0.55, dampingFraction: 0.58).delay(0.05)) {
            mascotAppeared = true
        }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.62).delay(0.38)) {
            badgeAppeared = true
        }
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true).delay(0.2)) {
            glowPulse = true
        }
    }

    private func dismiss() {
        guard !isDismissing else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            isDismissing = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            onDismiss()
        }
    }
}

/// A one-shot scatter of confetti pieces falling behind the rank-up
/// celebration, filling the whole dimmed backdrop rather than just ringing
/// the mascot - this is the one moment in the app meant to feel like an
/// unambiguous, arcade-style celebration rather than the ambient/calm
/// language everywhere else.
private struct ConfettiField: View {
    private let count = 26
    private let colors: [Color] = [
        Color(hex: "FFC95C"), Color(hex: "FFD37A"), Color(hex: "FFE07A"),
        Color(hex: "E8916A"), Color(hex: "B5750A"), Color(hex: "FFB199"),
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    ConfettiPiece(
                        index: i,
                        containerSize: geo.size,
                        color: colors[i % colors.count]
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

private struct ConfettiPiece: View {
    let index: Int
    let containerSize: CGSize
    let color: Color

    @State private var fallen = false

    private var startX: CGFloat {
        containerSize.width * (CGFloat((index * 37) % 101) / 100)
    }
    private var drift: CGFloat { CGFloat((index % 9) - 4) * 18 }
    private var pieceSize: CGSize {
        CGSize(width: 6 + CGFloat(index % 4) * 2, height: 10 + CGFloat(index % 3) * 3)
    }
    private var duration: Double { 1.6 + Double(index % 5) * 0.25 }
    private var delay: Double { Double(index % 8) * 0.05 }

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(color.opacity(0.9))
            .frame(width: pieceSize.width, height: pieceSize.height)
            .rotationEffect(.degrees(fallen ? Double((index * 53) % 360) : 0))
            .position(
                x: startX + (fallen ? drift : 0),
                y: fallen ? containerSize.height + 40 : -40
            )
            .opacity(fallen ? 0 : 1)
            .onAppear {
                withAnimation(.easeIn(duration: duration).delay(delay)) {
                    fallen = true
                }
            }
    }
}

/// A brief one-shot scatter of small crumb-like dots that pops outward the
/// instant the mascot bites down, then fades - the bit of visual "impact"
/// that sells the eat alongside the mascot's own squash animation.
private struct EatBurst: View {
    let trigger: Bool
    private let count = 6

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { i in
                let angle = (Double(i) / Double(count)) * 2 * .pi
                Circle()
                    .fill(Color(hex: "E8916A").opacity(0.8))
                    .frame(width: 5, height: 5)
                    .offset(
                        x: trigger ? CGFloat(cos(angle)) * 30 : 0,
                        y: trigger ? CGFloat(sin(angle)) * 30 - 10 : 0
                    )
                    .opacity(trigger ? 1 : 0)
            }
        }
        .animation(.easeOut(duration: 0.4), value: trigger)
        .allowsHitTesting(false)
    }
}
