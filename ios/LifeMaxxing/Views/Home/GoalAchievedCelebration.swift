import SwiftUI

/// A brief, deliberately non-XP-looking celebration for marking a goal
/// achieved - no mascot, no confetti, no "+N XP" (achieving a goal earns no
/// extra XP; this must never read as if it did). Just a star scaling in and
/// settling, then fading - the goal-detail equivalent of a quiet moment of
/// pride rather than a reward popup.
struct GoalAchievedCelebration: View {
    var onComplete: () -> Void = {}

    @State private var scale: CGFloat = 0.3
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.15).ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "star.fill")
                    .font(Theme.font(54, .regular))
                    .foregroundStyle(Color(hex: "E6A800"))
                    .scaleEffect(scale)

                Text("Goal Achieved")
                    .font(Theme.font(20, .semibold))
                    .foregroundStyle(.white)
            }
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) {
                scale = 1
                opacity = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                withAnimation(.easeOut(duration: 0.3)) {
                    opacity = 0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    onComplete()
                }
            }
        }
        .allowsHitTesting(false)
    }
}
