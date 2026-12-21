import SwiftUI

// MARK: - Button Styles

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(configuration.isPressed ? Theme.accent.opacity(0.85) : Theme.ink)
            .frame(height: 52)
            .overlay(
                configuration.label
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(.white)
            )
            .frame(maxWidth: .infinity)
            // Without this, a .disabled() button looks pixel-identical to an
            // enabled one - taps silently do nothing with no visual cue why,
            // which read as the button being broken rather than gated.
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.2), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.2), value: isEnabled)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Capsule().fill(Theme.surface)
            Capsule().strokeBorder(Theme.border, lineWidth: 1.5)
            configuration.label
                .font(Theme.font(17, .regular))
                .foregroundStyle(Theme.textPrimary)
        }
        .frame(height: 54)
        .frame(maxWidth: .infinity)
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(.spring(response: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Text Field
// Callers apply .keyboardType() / .textInputAutocapitalization() as modifiers;
// they propagate through the SwiftUI environment to the inner text field.

struct ThemedTextField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    var iconName: String? = nil

    init(_ placeholder: String, text: Binding<String>, isSecure: Bool = false, iconName: String? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.isSecure = isSecure
        self.iconName = iconName
    }

    var body: some View {
        HStack(spacing: 12) {
            if let icon = iconName {
                Image(systemName: icon)
                    .font(Theme.font(17, .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 20)
            }
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(Theme.textSecondary)
                }
                Group {
                    if isSecure {
                        SecureField("", text: $text)
                    } else {
                        TextField("", text: $text)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}

// MARK: - Polaroid Photo Picker

/// A tappable "photo slot" that IS the exact same physical object a
/// submitted photo becomes - same tilt, same washi tape, same cream paper,
/// same size as `CommunityGoalFeedView.polaroid(photoUrl:caption:)`. Before
/// a photo's taken, the picture window shows greyed out with the task's
/// own prompt ("Take a Gym Photo") centered in it; the same frame just
/// fills in once there's a photo, rather than switching to a different
/// shape once it's "real" - what you see while choosing is what you get.
struct PolaroidPhotoFrame: View {
    let image: UIImage?
    let title: String
    var subtitle: String? = nil
    /// A thin green ring around the photo once one's attached - some
    /// callers use this to read as "confirmed," others don't need it.
    var showsConfirmedBorder: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(4.0 / 5.0, contentMode: .fill)
                    } else {
                        // The same grey the real polaroid's own photo slot
                        // uses while an already-submitted image is still
                        // loading (see `polaroid(photoUrl:caption:)`'s
                        // AsyncImage placeholder) - this is that same slot,
                        // just waiting on a photo to exist at all yet.
                        Color(hex: "E8E8E4")
                            .aspectRatio(4.0 / 5.0, contentMode: .fill)
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(Theme.textSecondary)
                            VStack(spacing: 2) {
                                Text(title)
                                    .font(Theme.font(15, .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                if let subtitle {
                                    Text(subtitle)
                                        .font(Theme.font(12))
                                        .foregroundStyle(Theme.textSecondary.opacity(0.7))
                                        .multilineTextAlignment(.center)
                                        // A hard cap, not just fixedSize - a
                                        // Button's label hugs its content by
                                        // default, so this subtitle's own
                                        // single-line intrinsic width could
                                        // otherwise drive the whole frame
                                        // wider than the device itself.
                                        .frame(maxWidth: 200)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(Theme.accentGreen, lineWidth: 2)
                        .opacity(showsConfirmedBorder && image != nil ? 1 : 0)
                )
                .padding(.horizontal, 18)
                .padding(.top, 18)

                // The same footprint as the submitted polaroid's caption
                // strip, just blank - there's no caption yet to show, but
                // the skeleton still has to end up the same final size.
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
            }
        }
        .buttonStyle(.plain)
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
            PolaroidWashiTape().offset(y: -5)
        }
    }
}

/// Extracted from `CommunityGoalFeedView.washiTape` so the exact same tape
/// renders on both the pre-submission skeleton and the submitted photo -
/// not just a visually-similar copy.
struct PolaroidWashiTape: View {
    var body: some View {
        Rectangle()
            .fill(Color(hex: "D1B583").opacity(0.6))
            .frame(width: 68, height: 24)
            .overlay(
                Rectangle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5)
            )
            .rotationEffect(.degrees(-3))
            .shadow(color: .black.opacity(0.1), radius: 1, x: 0, y: 1)
    }
}

// MARK: - Stat Tile

struct StatTile: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.font(19))
                .foregroundStyle(Theme.textPrimary)
            Text(label)
                .font(Theme.font(11, .regular))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(color.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Settings Row

struct SettingsRow: View {
    let icon: String
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.surfaceSecondary)
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(Theme.font(12, .regular))
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(label)
                .font(Theme.font(14, .regular))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(Theme.font(11, .regular))
                .foregroundStyle(Theme.textSecondary.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - Section Header

struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Theme.font(16))
            .foregroundStyle(Theme.textPrimary)
    }
}

// MARK: - Community XP Flyout

/// A quick, chrome-free "+N XP" number that darts from the middle of the
/// screen straight to the bottom-left corner, then disappears - the
/// community-XP equivalent of XPRewardOverlay's mascot-eats-the-XP moment,
/// deliberately much simpler and visually distinct from it. Community XP
/// lives in its own pool (communityXP on the community membership row)
/// separate from the app's main totalXP/rank, so this intentionally never
/// reuses the mascot/confetti treatment real completions get - nothing
/// here should read as "you ranked up."
struct CommunityXPFlyout: View {
    let amount: Int
    var onComplete: () -> Void = {}

    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            // Same color as the normal-completion "+XP" label on the main
            // page (XPRewardOverlay.normalContent), sized closer to that
            // moment's bigger floating number instead - no capsule, no
            // background, no fade/shrink, just the number staying fully
            // visible until it reaches the corner and is gone.
            Text("+\(amount) XP")
                .font(Theme.font(28, .bold))
                .foregroundStyle(Theme.textPrimary)
                .position(
                    x: animate ? 30 : geo.size.width / 2,
                    y: animate ? geo.size.height - 40 : geo.size.height / 2
                )
                .onAppear {
                    withAnimation(.easeOut(duration: 0.5)) {
                        animate = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
                        onComplete()
                    }
                }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}
