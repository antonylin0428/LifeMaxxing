# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Primary users are people who want daily-habit accountability — fitness, screen-time discipline, study/work, personal goals, and an optional reflection/spiritual practice — and are drawn in by game mechanics (XP, streaks, rank-up) as motivation, not because they're already deep into gaming/anime culture. Confirmed via user: "broad wellness audience with game mechanics," closer in spirit to Headspace/Streaks than to a hardcore gamer app. The "Solo Leveling"-inspired rank ladder (Chud → Chad) is flavor and framing on top of an otherwise mainstream self-improvement product, not the core draw.

## Product Purpose

Users complete daily goals across categories, earn server-computed XP, build per-category streaks, and rank up through a tier ladder. They can add friends and compare progress on a leaderboard, and (new) join or create "Communities" — smaller accountability groups with their own custom goals, their own XP/leaderboard, and invites.

## Positioning

Gamified habit tracking where the numbers are trustworthy: every XP/streak/rank value is computed server-side from raw completion events, never guessed or computed client-side, which is both an anti-cheat measure and a trust mechanism for the social/competitive layer (leaderboards, communities) actually meaning something. The rank-ladder framing (anime-inspired tier names) gives the otherwise-familiar habit-tracker mechanic a distinct identity without being the product's core appeal.

## Operating Context

Daily, short touchpoints: open the app, see today's goals, mark things done, glance at streak/rank progress. Communities are a lighter-weight, occasional touchpoint — checking a group's leaderboard, completing a community goal, inviting a friend — not a primary daily destination like the personal Quests/Home tabs.

## Capabilities and Constraints

- Native iOS, SwiftUI, MVVM. No web surface.
- UI must only ever render XP/streak/rank/community-XP values returned by the server — never computed or guessed client-side.
- Existing light design system already established and applied across ~20 screens (Home, Quests, Profile, Friends, Onboarding, etc.) before Communities existed: off-white background, colored category cards, black pill buttons, custom pill-shaped tab bar. The Community feature (built most recently) does not yet follow this system — it uses an off-palette purple accent and generic SwiftUI chrome (plain `NavigationLink`/`List` styling) instead of the established card-based components. This is the specific gap the current redesign work addresses.
- Community creation is a paid, consumable one-time-purchase credit (not yet live — payment infra exists but isn't connected to a real App Store product). Joining a community is always free.

## Brand Commitments

Name: LifeMaxxing. Rank ladder runs from "Chud 1" through "Chad" (renamed from "Low Tier Normie 1-3" in a later pass) — established copy, not to be changed by this redesign. Existing accent color is a warm coral/orange (`Theme.accent`, hex `E8916A`), not the purple currently used in the Community screens.

## Evidence on Hand

- `ios/LifeMaxxing/App/Theme.swift` — the authoritative existing design tokens (colors, font helper, `cardStyle()`/`lmBackground()` modifiers).
- `ios/LifeMaxxing/Views/Home/`, `Views/Quests/`, `Views/Profile/` — established, already-redesigned screens to match (per project memory: "Light design system... applied to all 20 iOS screens in Jul/Aug 2026").
- `ios/LifeMaxxing/Views/Communities/` — the screens needing this redesign pass: `CreateCommunityView`, `MyCommunityListView`, `CommunityDetailView`, `CommunitySettingsView`, `CommunityPaywallView`, `CreateEditGoalView`, `CommunityGoalFeedView`, `InviteToCommunitySheet`, plus the new community section in `Views/Quests/QuestsView.swift`.

## Product Principles

1. Trustworthy numbers: every stat shown is server-truth; the UI never implies a value the backend didn't actually compute.
2. Calm over intense: game-mechanic flavor (ranks, XP, streaks) sits on top of a mainstream, approachable wellness product — the visual language should never read as aggressive gamer-core.
3. One system, not two: Communities is a feature of the same app as Home/Quests/Profile, not a visually distinct sub-app — it must read as built by the same hand.
4. Daily-glance ergonomics: screens are designed for quick, frequent check-ins, not long dwell sessions — clarity and scan-ability outrank density or decoration.

## Accessibility & Inclusion

No product-specific accessibility requirement has been established yet.
