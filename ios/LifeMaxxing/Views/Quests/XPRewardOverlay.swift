import SwiftUI

/// Renders ONLY what the server returned from POST /tasks/complete -
/// never a locally-guessed XP/streak/rank value.
///
/// Two deliberately different treatments, chosen by `result.rankChanged`:
/// a quick, no-chrome moment where the mascot visibly "eats" the XP number
/// for an ordinary completion, versus a much bigger, card-framed celebration
/// when the server says the user actually ranked up. The gap between the
/// two is the point - most days should feel like a satisfying little tick,
/// and the rare rank-up should feel earned.
struct XPRewardOverlay: View {
    let result: CompleteTaskResult
    var onDismiss: () -> Void = {}

    @State private var cardAppeared = false
    @State private var mascotAppeared = false
    @State private var badgeAppeared = false
    @State private var displayedXP = 0
    @State private var glowPulse = false
    @State private var isDismissing = false

    // Normal-completion "eating" sequence only.
    @State private var numberOffered = false
    @State private var isEating = false
    @State private var bitten = false
    @State private var labelAppeared = false

    private var isRankUp: Bool { result.rankChanged }

    var body: some View {
        ZStack {
            Color.black.opacity(cardAppeared ? (isRankUp ? 0.5 : 0.25) : 0)
                .ignoresSafeArea()

            Group {
                if isRankUp {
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

                SparkleField()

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

            VStack(spacing: 5) {
                Text("+\(displayedXP) XP")
                    .font(Theme.font(17, .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(.orange)
                        .font(Theme.font(12))
                    Text("Streak: \(result.newStreak) days (\(String(format: "%.2f", result.newMultiplier))x)")
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .opacity(badgeAppeared ? 1 : 0)

            Text("Tap to continue")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .opacity(badgeAppeared ? 1 : 0)
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: 340)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 40, x: 0, y: 16)
        .scaleEffect(cardAppeared ? 1 : 0.8)
        .opacity(cardAppeared ? 1 : 0)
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
        UIImpactFeedbackGenerator(style: isRankUp ? .heavy : .light).impactOccurred()

        withAnimation(.spring(response: 0.55, dampingFraction: 0.58).delay(isRankUp ? 0.15 : 0.08)) {
            mascotAppeared = true
        }

        if isRankUp {
            withAnimation(.easeOut(duration: 0.6).delay(0.05)) {
                displayedXP = result.finalXPAwarded
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.62).delay(0.38)) {
                badgeAppeared = true
            }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true).delay(0.2)) {
                glowPulse = true
            }
            return
        }

        // Normal completion: the mascot "eats" the number instead of a
        // static counter - offer it, bite it, then settle into the small
        // persistent readout.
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
        // No tap required - this is a quick, everyday moment, not a card
        // someone needs to actively clear. Give just enough time to read
        // the number after it settles, then dismiss on its own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
            dismiss()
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

/// A small ring of soft sparkles that gently twinkle around the mascot
/// during a rank-up - deliberately sparse and slow (not arcade confetti),
/// matching the app's calm, ambient visual language even at its biggest
/// celebratory moment.
private struct SparkleField: View {
    private let count = 10
    @State private var animate = false

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { i in
                let angle = (Double(i) / Double(count)) * 2 * .pi
                let radius: CGFloat = 85 + CGFloat(i % 3) * 18
                let isStar = i % 2 == 0
                Image(systemName: isStar ? "sparkle" : "star.fill")
                    .font(.system(size: i % 3 == 0 ? 15 : 10))
                    .foregroundStyle(Color(hex: "FFC95C").opacity(0.85))
                    .offset(
                        x: CGFloat(cos(angle)) * radius,
                        y: CGFloat(sin(angle)) * radius * 0.75 - (animate ? 12 : 0)
                    )
                    .opacity(animate ? 0.95 : 0.2)
                    .animation(
                        .easeInOut(duration: 1.5 + Double(i % 4) * 0.25)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.09),
                        value: animate
                    )
            }
        }
        .allowsHitTesting(false)
        .onAppear { animate = true }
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
