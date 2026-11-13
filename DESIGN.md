---
name: LifeMaxxing
description: A calm, warm-minimal daily-habit tracker with light game mechanics (XP, streaks, rank) layered on top.
colors:
  warm-cream-bg: "#FAF0E8"
  pure-surface: "#FFFFFF"
  warm-tan-surface: "#F0E4D4"
  near-black-ink: "#1A1A1A"
  warm-gray-text: "#8A8A8A"
  soft-tan-border: "#E8DDD0"
  terracotta-accent: "#E8916A"
  alert-red: "#FF4444"
  category-fitness-peach: "#F7C8A8"
  category-screen-blue: "#B4C8E0"
  category-focus-lavender: "#C0B8E0"
  category-personal-sage: "#B4D4A8"
  category-reflection-rose: "#E0B4C4"
  category-spiritual-gold: "#E8D4A8"
typography:
  body:
    fontFamily: "AvenirNext-Regular"
    fontSize: "14-17pt (scales per context, no fixed hierarchy name)"
  medium:
    fontFamily: "AvenirNext-Medium"
  semibold:
    fontFamily: "AvenirNext-DemiBold"
  bold:
    fontFamily: "AvenirNext-Bold"
rounded:
  pill: "9999 (Capsule)"
  card: "16-18pt"
  field: "14pt"
  badge: "7-12pt"
spacing:
  tight: "8pt"
  default: "12-14pt"
  section: "20-24pt"
components:
  button-primary:
    backgroundColor: "{colors.near-black-ink}"
    textColor: "#FFFFFF"
    rounded: "{rounded.pill}"
    height: "52-54pt"
  button-secondary:
    backgroundColor: "{colors.pure-surface}"
    textColor: "{colors.near-black-ink}"
    rounded: "{rounded.pill}"
  card:
    backgroundColor: "{colors.pure-surface}"
    rounded: "{rounded.card}"
    padding: "14-20pt"
---

# Design System: LifeMaxxing

## Overview

**Creative North Star: "A warm, quiet notebook that happens to keep score."**

LifeMaxxing is not a gamer HUD. It's a calm, paper-warm habit tracker — closer to Headspace or Streaks than to a game launcher — where XP, streaks, and rank exist as a gentle motivational layer, not the visual headline. The palette is cream and white with a single warm terracotta accent used sparingly; category identity comes from soft, desaturated pastels, never saturated primary colors. Surfaces are flat white cards with soft, diffuse shadows on a warm cream canvas — never stark white-on-white, never a cold gray system background.

Confirmed visual rejection: the Community feature (built most recently) broke from this system — it introduced an off-palette purple (`#7A5CF5`) as its accent, and leaned on generic/default SwiftUI chrome (plain `List`, `.insetGrouped` style, stock `NavigationLink` rows) instead of this app's established bespoke card components. That is the gap this design system exists to close: Community must read as built by the same hand as Home, Quests, and Profile, not bolted on.

**Key Characteristics:**
- One accent color (terracotta), used sparingly — never as a dominant fill
- Soft pastel category colors at reduced opacity, never full-saturation
- Flat white cards on warm cream, soft diffuse shadows, no borders-as-decoration
- Bespoke card/row components throughout — no bare SwiftUI `List`/`Form` chrome
- Pill shapes for every button and status badge; rounded rectangles (not sharp corners) for cards and fields

## Colors

Warm and restrained: one cream neutral family, one accent used at low frequency, and soft pastels that carry category/context identity instead of saturated hues.

### Primary
- **Terracotta** (`#E8916A`): the single interactive accent. Streak flame icons, "Log it" pill backgrounds (at 12% opacity), pressed-button state, rank badge background (at 18% opacity), progress bar fill. Used sparingly — most of any given screen carries no accent color at all.

### Neutral
- **Warm Cream** (`#FAF0E8`): the page background, everywhere, via the `lmBackground()` modifier. Never pure white or system gray.
- **Pure Surface** (`#FFFFFF`): card and sheet backgrounds, sitting on top of the cream page background — this contrast (not a border) is what separates a card from its page.
- **Warm Tan Surface** (`#F0E4D4`): secondary fill for icon badges, inactive stat tiles, "unselected" states.
- **Near-Black Ink** (`#1A1A1A`): primary text, and the fill for primary buttons (not pure black).
- **Warm Gray** (`#8A8A8A`): secondary/supporting text, timestamps, placeholder text.
- **Soft Tan Border** (`#E8DDD0`): the only border color in the system — thin (1-1.5pt), used on fields and secondary buttons, never on cards (cards separate via shadow + surface contrast, not borders).

### Category Pastels (contextual, not a brand palette)
Each goal category carries its own soft, desaturated pastel at ~75% opacity — Peach (Fitness, `#F7C8A8`), Soft Blue (Screen Discipline, `#B4C8E0`), Lavender (Focus/Study, `#C0B8E0`), Sage (Personal Goals, `#B4D4A8`), Rose (Reflection, `#E0B4C4`), Gold (Spiritual, `#E8D4A8`).

### Wider Ad-hoc Pastel Vocabulary (confirmed, not exhaustive)
Beyond the named tokens, individual screens draw one-off soft pastels for specific, local roles rather than reusing a fixed secondary palette: warm yellow `#FFE07A` (pending/locked states, paired with dark amber text `#7A5C00`/`#7A3C10`), light purple `#C5B5F5` (friend-avatar-initials fallback circles, specifically — `FriendsListView`, `UserProfileView`), soft blue `#A8D4F5`/`#C8D8EC` (a stat tile, an add-friend icon), medal gold/silver/bronze `#FFD700`/`#C0C0C0`/`#CD7F32` (leaderboard ranks 1-3), neutral `#E8E8E4` (shimmer/skeleton placeholders, avatar-fallback backgrounds), green `#4CAF50` (valid-input state in a settings form — the one place an actual green, not terracotta, appears). These are legitimate, established, low-frequency choices — the point is each appears in essentially one role, once, not repeated across a feature as its de facto brand color.

### Named Rules
**The One Repeated Accent Rule.** Terracotta is the only color reused as a dominant, repeated accent across many elements of one feature. One-off pastels for a specific local role (an avatar fallback, a medal color, a locked-state badge) are fine and already established — what's not fine is a feature inventing its *own* recurring accent color the way Community did with purple (`#7A5CF5`/`#C5B5F5` reused as the de facto brand color across 10+ icons, buttons, and badges). The test: would removing this color make five+ different elements in the same feature suddenly match nothing? If yes, it's become an invented second brand, not a contextual pastel.

**The No Bare Chrome Rule.** Never ship a stock `List`, `.insetGrouped` style, or default `NavigationLink` row as a finished screen. Every list-shaped surface in the established app (Settings rows, Friends list, Quests) is a bespoke `VStack` of custom row views on a cream/white card, not a native grouped list.

## Typography

**Body Font:** AvenirNext (Regular/Medium/DemiBold/Bold/Heavy via the `Theme.font(size, weight)` helper)
**Character:** Warm and humanist, not geometric/techy — deliberately not the system SF Pro default, which is the app's one confirmed, deliberate departure from stock iOS type.

### Hierarchy
There is no fixed named scale (Display/Headline/Title) — sizes are chosen per context via `Theme.font(_ size:, _ weight:)`, observed range 11-37pt. Common anchors: 27-37pt Regular for hero/empty-state headlines, 16-19pt for card titles and primary values, 14-15pt Regular for body/row text, 11-13pt for secondary/meta text and badges.

### Named Rules
**The Helper-Only Rule.** Every piece of type goes through `Theme.font()`, never a raw `.font(.system(...))` or hardcoded point size outside it — this is what keeps the AvenirNext identity consistent across 20+ screens.

## Layout

Single-column, card-stacked layouts inside a `ScrollView`, 20pt horizontal page padding, 20-24pt vertical rhythm between major sections, 8-14pt internal rhythm within a section. No multi-column grids except small fixed grids (e.g. a 7-day week strip, an emoji picker). Bottom content clears the custom pill tab bar via `safeAreaInset`, never manual bottom padding guesses.

## Elevation & Depth

Flat-by-default with soft, ambient shadows marking a surface as "raised" above the cream page — never a hard drop shadow, never a stroke used as the primary depth cue.

### Shadow Vocabulary
- **Card rest** (`color: .black.opacity(0.04-0.06), radius: 6-12, y: 2-4`): the default for every card, row, and tile sitting on the cream background.
- **Tab bar** (`color: .black.opacity(0.08), radius: 16, y: 4`): slightly heavier, since the tab bar floats over scrolling content.

### Named Rules
**The Ambient-Only Rule.** Shadows are soft and low-opacity (≤0.08 alpha) in every observed case — never a crisp, dark, "Material-style" elevation shadow.

## Shapes

Two shape vocabularies, used consistently by role: **Capsule (pill)** for every button and status/streak badge — the full-pill shape is the system's "this is interactive or a status" signal. **Continuous rounded rectangles** (14pt for fields, 16-18pt for cards, 7-12pt for small icon badges) for every container. Never a sharp (0pt) corner, never a rectangle used where a pill role is implied (e.g. a button must never be a rounded-rect when a pill is the established shape for that role).

## Components

### Buttons
- **Shape:** Capsule (pill), full width, 52-54pt height.
- **Primary** (`PrimaryButtonStyle`): fill `near-black-ink` at rest, `terracotta` at 85% opacity when pressed; white label text; subtle scale-down (0.97) + spring animation on press.
- **Secondary** (`SecondaryButtonStyle`): white fill, 1.5pt `soft-tan-border` stroke, ink text.
- **Small/inline action pills** (e.g. Accept/Decline, Join): same capsule logic at a smaller height (~32-40pt) — ink-filled for the affirmative action, bordered/ghost for the negative or secondary one. Never a plain SwiftUI `Button` with default styling.

### Cards / Containers
- **Corner:** 16-18pt continuous radius.
- **Background:** pure white surface on the cream page.
- **Shadow:** see Elevation — the card-rest shadow, never a border as the primary separator.
- **Internal padding:** 14-20pt.
- Built via the shared `cardStyle()` view modifier wherever the shape matches its defaults; bespoke card views (`QuestCard`, `StatTile`) follow the same radius/shadow/padding values by convention even when not using the modifier directly.

### Inputs / Fields
- **Style (`ThemedTextField`):** white fill, 14pt continuous radius, 1pt `soft-tan-border` stroke, optional leading SF Symbol icon in `warm-gray-text`, 52pt height.
- No visible focus ring beyond the system default caret/selection — the system hasn't established a custom focus treatment.

### Icon Badges
- Small (26×26-34×34pt) rounded-square (7-12pt radius) filled with `warm-tan-surface` or a category pastel, holding a centered SF Symbol. Used to lead a settings row, a goal row, or a stat.

### Status / Streak Badges
- Capsule, low-opacity accent or category-color fill (12-18%), small icon + short text. Example: the flame-streak counter, the "Done today ✓" badge, the rank pill ("🏆 Chud 2").

### Empty States
- Centered column: icon (29-37pt, `warm-gray-text` at reduced opacity) → title (Regular, 17-21pt) → one-line supporting text (`warm-gray-text`) → optional pill CTA. Generous vertical padding (32-40pt).

### Navigation
- Custom floating pill-shaped tab bar (`LMTabBar`) for the 4 top-level sections (Home, Quests, Leaderboard, Profile) — white capsule, soft shadow, floats above scroll content via `safeAreaInset`. No native `.navigationTitle` on tab-root screens (deliberately removed — see project history); each tab builds its own header inline (e.g. Home's "Hello, {name}" header) instead of relying on the system nav bar title. Pushed detail screens (settings, detail views) DO use `.navigationTitle` + inline display mode, since those benefit from the system back button and title.

### Error / Status Banner
- `ErrorBanner`: full-width, `alert-red` (`#FF4444`) fill, 12pt radius, white icon + text. The one place a saturated, non-palette color (red) is sanctioned, reserved strictly for errors.

## Do's and Don'ts

### Do:
- **Do** use `Theme.*` tokens and the `Theme.font()` helper for every color and type decision — never a raw hex or `.font(.system(...))` outside `Theme.swift`.
- **Do** build every button as a Capsule via `PrimaryButtonStyle`/`SecondaryButtonStyle` or the same pill-shape convention at smaller sizes.
- **Do** use `cardStyle()` or its exact radius/shadow/padding values for any container that holds grouped content.
- **Do** reuse `SettingsRow`, `StatTile`, `ErrorBanner`, `ThemedTextField`, `SectionHeader` instead of rebuilding equivalents.
- **Do** keep the terracotta accent rare and intentional — it should read as "the one warm highlight," not a dominant color.

### Don't:
- **Don't** introduce a new accent color for a feature (the Community purple is the confirmed anti-pattern this system corrects).
- **Don't** use a native SwiftUI `List`/`Form`/`.insetGrouped` style, or a stock `NavigationLink` row with no custom label, as a finished UI — always a bespoke card/row view.
- **Don't** use sharp (0pt) corners or a rectangle where the established shape language calls for a pill (buttons, status badges).
- **Don't** add a drop shadow with opacity above ~0.08 or a hard, Material-style elevation — depth stays soft and ambient throughout.
