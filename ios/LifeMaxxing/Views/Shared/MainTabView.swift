import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = 0
    @GestureState private var dragTranslation: CGFloat = 0

    // Tracked explicitly (not left as each NavigationStack's own implicit
    // state) for two reasons: it's what lets isCurrentTabAtRoot below know
    // whether the *currently visible* tab has a subpage pushed, and it
    // makes "resume where you left off when you come back to this tab" a
    // real, intentional guarantee rather than incidental behavior.
    @State private var homePath = NavigationPath()
    @State private var questsPath = NavigationPath()
    @State private var leaderboardPath = NavigationPath()
    @State private var profilePath = NavigationPath()

    private static let tabCount = 4

    /// False the instant the selected tab has pushed a subpage. Used to
    /// turn off the custom swipe-between-tabs gesture below - see its
    /// comment for why that's what was blocking the tab bar.
    private var isCurrentTabAtRoot: Bool {
        switch selectedTab {
        case 0: return homePath.isEmpty
        case 1: return questsPath.isEmpty
        case 2: return leaderboardPath.isEmpty
        default: return profilePath.isEmpty
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width

            ZStack {
                Theme.background.ignoresSafeArea()

                // A plain HStack of all 4 tabs, offset so only one shows at a
                // time - pure SwiftUI, unlike .tabViewStyle(.page) (backed by
                // UIPageViewController, which owns its own opaque background
                // that no SwiftUI layering can see behind). Every tab stays
                // mounted (just off-screen), so nothing gets torn down and
                // re-created mid-swipe either.
                HStack(spacing: 0) {
                    NavigationStack(path: $homePath) { HomeView() }
                        .frame(width: width)
                    NavigationStack(path: $questsPath) { QuestsView() }
                        .frame(width: width)
                    NavigationStack(path: $leaderboardPath) { LeaderboardView() }
                        .frame(width: width)
                    NavigationStack(path: $profilePath) { ProfileView() }
                        .frame(width: width)
                }
                .offset(x: -CGFloat(selectedTab) * width + dragTranslation)
                .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.86), value: selectedTab)
                .gesture(
                    DragGesture(minimumDistance: 20)
                        .updating($dragTranslation) { value, state, _ in
                            // Ignore drags that are more vertical than horizontal,
                            // so this doesn't fight each tab's own vertical scrolling.
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            var translation = value.translation.width
                            // Rubber-band resistance past the first/last tab.
                            if selectedTab == 0 && translation > 0 { translation /= 3 }
                            if selectedTab == Self.tabCount - 1 && translation < 0 { translation /= 3 }
                            state = translation
                        }
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let threshold = width * 0.22
                            // Only here, not in LMTabBar's button action below -
                            // the haptic is meant to confirm a swipe actually
                            // crossed the threshold into the next/previous tab,
                            // not every tab change regardless of how it happened.
                            if value.translation.width < -threshold, selectedTab < Self.tabCount - 1 {
                                selectedTab += 1
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } else if value.translation.width > threshold, selectedTab > 0 {
                                selectedTab -= 1
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        },
                    // Turned off once the current tab has pushed a subpage.
                    // The instant a NavigationStack has depth, iOS enables
                    // its own edge-swipe-back gesture in the same region
                    // this custom pan gesture covers - two competing pan
                    // recognizers left the whole touch arena stuck
                    // disambiguating between them, which is what was
                    // blocking the tab bar's own taps from ever resolving
                    // until popping back removed the competing system
                    // gesture. Buttons below (and the system's own
                    // back-swipe) are untouched by this - only this one
                    // custom recognizer stands down.
                    including: isCurrentTabAtRoot ? .all : .subviews
                )
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LMTabBar(selectedTab: $selectedTab)
        }
    }
}

private struct LMTabBar: View {
    @Binding var selectedTab: Int

    private let items: [String] = [
        "house.fill",
        "target",
        "list.number",
        "person.crop.circle.fill",
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { index in
                Button {
                    // No withAnimation here - MainTabView's own
                    // .animation(value: selectedTab) drives this, so tapping
                    // and swiping produce the same slide motion.
                    selectedTab = index
                } label: {
                    ZStack {
                        if selectedTab == index {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.accent.opacity(0.15))
                                .frame(width: 48, height: 40)
                        }
                        Image(systemName: items[index])
                            .font(.system(size: 19, weight: selectedTab == index ? .semibold : .regular))
                            .foregroundStyle(selectedTab == index
                                             ? Theme.ink
                                             : Color.gray.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .background(
            Capsule()
                .fill(Color.white)
                .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 4)
        )
        .padding(.horizontal, 40)
        .padding(.bottom, 12)
    }
}