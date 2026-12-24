# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

LifeMaxxing is a "Solo Leveling"-inspired iOS app: users complete daily goals across categories (Fitness, Screen Discipline, Study/Work, Personal Goals, optional Reflection/Spiritual Journey), earn XP, build per-category streaks, rank up through a tier ladder (Chud 1 → Chad), add friends, and compare progress on a leaderboard.

The repo has two independent halves with no shared build tooling:
- `backend/` — AWS SAM project (Cognito, API Gateway HTTP API, Lambda, DynamoDB)
- `ios/` — SwiftUI app, project generated from `project.yml` via xcodegen

A full architecture/roadmap writeup (DynamoDB schema rationale, API route table, auth flow, anti-cheat design) lives in conversation history with the project owner — the `template.yaml` and shared layer are the executable source of truth for all of it.

## Commands

### Backend (`backend/`)

```bash
node --test tests/unit/*.test.js   # run all unit tests (npm test does the same)
sam validate --region us-east-1    # lint/validate template.yaml
sam build                          # build all Lambdas + the shared layer
sam local invoke CompleteTaskFunction -e events/completeTask.json   # invoke one function locally

./scripts/deploy-dev.sh            # deploy to lifemaxxing-backend-dev (no extra confirmation)
./scripts/deploy-prod.sh           # deploy to lifemaxxing-backend (PRODUCTION) - requires typed confirmation; only with explicit authorization from the project owner
```

Run a single test file: `node --test tests/unit/xpRules.test.js`. Tests use Node's built-in `node:test`/`node:assert` — no test framework dependency.

See "Environment separation (dev vs prod)" below before running either deploy script or touching `template.yaml`/`samconfig.toml`/Cognito/auth code.

### iOS (`ios/`)

```bash
xcodegen generate                                              # regenerate LifeMaxxing.xcodeproj from project.yml
xcodebuild -resolvePackageDependencies -project LifeMaxxing.xcodeproj
xcodebuild -scheme LifeMaxxing -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' build
```

`LifeMaxxing.xcodeproj` is gitignored and must be regenerated with `xcodegen generate` after pulling or after editing `project.yml`. Never hand-edit the `.xcodeproj` — edit `project.yml` instead.

## Architecture

### Request flow (non-negotiable security model)

```
SwiftUI app → Cognito (auth only, no AWS credentials issued) → API Gateway HTTP API
  (Cognito JWT Authorizer) → Lambda (one function per route) → DynamoDB
```

The iOS app **never** writes `totalXP`, `rank`, or streak fields directly, and never gets AWS credentials (no Cognito Identity Pool exists in this stack). Every mutation goes through a Lambda that derives values server-side from raw "I did X" events. When touching `backend/lambdas/completeTask/index.js` or adding any new mutating route, preserve this: the request body must never contain XP/streak/rank values, only identifiers (`categoryId`, `idempotencyKey`).

Identity in every Lambda comes from `event.requestContext.authorizer.jwt.claims.sub` (see `getUserSub` in the shared layer) — never from a client-supplied `userId` field.

### Backend layout

- `backend/template.yaml` — single source of truth for all infra: Cognito User Pool/Client, HTTP API + JWT authorizer, 6 DynamoDB tables (all `PAY_PER_REQUEST`/on-demand), 13 Lambda functions with per-function least-privilege IAM (`Policies.Statement`, never a wildcard `dynamodb:*`).
- `backend/layers/shared/nodejs/node_modules/lifemaxxing-shared/` — the shared Lambda layer, plain CommonJS (no build step; `sam build` copies it as-is since there's no `Metadata.BuildMethod` on the layer resource — don't add one without checking it won't `npm ci`-wipe this hand-placed module). Modules:
  - `xpRules.js` — base XP per category, the streak multiplier curve (caps at **1.30x on day 7** — this is fixed, do not change without explicit instruction), per-category (55 XP) and total daily (125 XP) caps, `calculateAwardedXP()`.
  - `rankLadder.js` — the 11-rank ladder and `computeRank()`. Chad Light/Chad require XP **and** consistency (active days, qualifying streak lengths, elite weeks) — `meetsConsistency()` gates these, so hitting the XP threshold alone is intentionally not enough.
  - `identity.js`, `serverClock.js`, `http.js`, `dynamoClient.js` — auth claim extraction, server-side date logic (never trust client timestamps), JSON response helpers, DynamoDB Document Client + table-name env lookups.
  - Lambdas import this via `require('lifemaxxing-shared')` — resolves through the layer's `NODE_PATH` at runtime, not a local `node_modules`.
- `backend/lambdas/<name>/index.js` — one handler per API route (see route table in `template.yaml` Events blocks), plus `postConfirmation/` which is a Cognito Lambda trigger (not an API route) that creates the initial `Users` profile item right after email verification.
- `backend/lambdas/completeTask/index.js` — the core engine. Order of operations matters and is enforced via a single `TransactWriteItems` call: conditional idempotency write to `DailyLogs` → streak calc → multiplier → per-category cap → total daily cap → round → atomic write across `DailyLogs`/`XPEvents`/`CategoryStats`/`Users` → rank recompute. The conditional write's `ConditionExpression: attribute_not_exists(PK)` is what blocks duplicate same-day-same-category submissions; don't bypass it.
- `backend/tests/unit/` — pure-function tests for `xpRules.js`/`rankLadder.js` only (no AWS mocking/integration tests yet). These encode the reference doc's worked examples (e.g. a 7-day Fitness streak workout = 39 XP) — treat test failures here as a balance regression, not a test bug, unless you're deliberately rebalancing.

DynamoDB tables all use a generic `PK`/`SK` + `GSI1PK`/`GSI1SK` naming convention (not domain-specific attribute names) specifically so a future `GSI2` (season leaderboard) can be added to `Users` later without a migration — `seasonXP`/`currentSeasonId` attributes already exist on every user item, unused, for this reason. Don't "clean up" these unused-looking fields.

Friends leaderboard is **derived live** (Friendships `Query` + Users `BatchGetItem`, sorted in Lambda) rather than a denormalized leaderboard table — this is a deliberate choice to avoid fan-out writes on every XP change, not an oversight.

**Known maintenance debt — unpinned Lambda dependencies (not yet fixed):** `getAvatarUploadUrl`, `getCommunityFeed`, `getCommunityFeedUploadUrl`, `getCommunityGoalFeed`, `getCommunityGoalUploadUrl`, `getFriendsFeed`, `getMe`, `getUploadUrl`, and `getUserProfile` each have a `package.json` with caret-ranged `@aws-sdk/*` dependencies and no `package-lock.json`. `sam build`'s `npm install` re-resolves these fresh every time, so any prod deploy run after enough time has passed (AWS SDK v3 packages release very frequently) will show these 9 functions' `Code` as "Modify" in the changeset even when nobody touched their source — confirmed 2026-12-24 when a deploy that only intended to touch `UpdatePersonalGoalFunction` also picked up unrelated dependency-version drift on these 9, verified via byte-diffing their deployed `index.js` against local source (identical) and their `node_modules/@aws-sdk/*/package.json` versions (newer in a fresh build than what was running in prod). Worked around for that deploy by substituting prod's exact currently-running build output for these 9 functions before creating the changeset, rather than fixing the root cause. Proper fix, not yet done: add a `package-lock.json` (or pin exact versions, no `^`) per function so builds are reproducible and deploys stay isolated to what actually changed.

### iOS layout

MVVM. `App/` (AppState + Constants — `Constants.swift` branches every backend-facing value on `#if DEBUG`/`#else` between the dev and prod stacks' real `sam deploy` outputs; see "Environment separation" below), `Models/` (Codable structs mirroring Lambda JSON responses 1:1), `Views/` (grouped by feature: Onboarding, CategorySetup, Home, Profile, Friends), `ViewModels/` (`@Observable` classes owning networking + state), `Services/` (`AuthService` wraps Amplify Swift for Cognito SRP auth — don't hand-roll SRP; `APIClient` is the single place that attaches the Cognito **Access token** (not ID token) as `Authorization: Bearer`; `TasksAPI`/`ProfileAPI`/`FriendsAPI` are thin per-domain wrappers over `APIClient`).

UI must only ever render XP/streak/rank values that came back in a decoded server response (e.g. `CompleteTaskResult`) — never compute or guess them client-side, matching the backend security model above.

`AuthService.configure()` builds the Amplify `AuthCategoryConfiguration` programmatically from `Constants` (no `amplifyconfiguration.json` file) — if you add Amplify plugins/config, keep building nested `JSONValue` literals via an explicit intermediate `let` with a type annotation; inlining them deeply nested directly as a function argument fails Swift's type inference (`JSONValue` vs `Any` ambiguity).

### Environment separation (dev vs prod)

Two independent CloudFormation stacks exist in the same AWS account, from one parameterized `template.yaml` (no forked backend codebase): `lifemaxxing-backend` (production, real users) and `lifemaxxing-backend-dev` (empty, disposable). Isolation is structural, not just convention — separate Cognito User Pools, separate DynamoDB tables, separate API Gateway endpoint, separate S3 bucket, separate CloudWatch log groups, separate EventBridge-scheduled jobs (each only ever references its own stack's table ARNs). `template.yaml`'s `EnvironmentName` parameter (default `prod`) plus its `IsProd` condition is what the dev stack's resources key off of — see the `!If [IsProd, ...]` pattern on `CognitoUserPoolDomain`/`CognitoUserPool.UserPoolName`/`SharedLayer.LayerName` and the `CognitoHostedUIDomain` output. Any future property you make environment-dependent must follow the same pattern: the `IsProd` branch's evaluated value must stay byte-identical to today's literal, so a prod deploy of an updated template is guaranteed a no-op diff on that resource — never risk a `Replacement: True` on `CognitoUserPool` (would orphan/delete every real user's account).

**Standing rules — follow for all backend/infra/auth work from here on:**
- All new features, bug fixes, and experimental backend changes get deployed to `lifemaxxing-backend-dev` first. Never deploy to production without the project owner's explicit authorization for that specific deploy.
- Never modify, delete, or copy production user data for development purposes. Dev starts empty and stays empty of real user data by construction — don't backfill it from prod.
- Debug iOS builds must use the dev stack's values; Release/TestFlight builds must use prod's. This is enforced today by `Constants.swift`'s `#if DEBUG`/`#else` split — don't introduce a second place that hardcodes a base URL/Cognito ID outside it.
- Whenever you modify `template.yaml`, `samconfig.toml`, or any Cognito/auth-related code, verify environment isolation didn't regress before considering the change done: confirm dev's and prod's table names/Cognito pool IDs/API URLs are still distinct, and that no resource lost its `!If [IsProd, ...]` branch.
- Test backend changes in dev (`./scripts/deploy-dev.sh`, then exercise the routes) before promoting the same change to prod.

**Deployment commands:**
```bash
./scripts/deploy-dev.sh      # sam deploy --config-env dev - frictionless, iterate freely
./scripts/deploy-prod.sh     # sam deploy (default profile) - requires typing a confirmation phrase first
```
Both wrap the underlying `sam deploy` / `sam deploy --config-env dev` (still usable directly if needed) with explicit, unmistakably-named entry points so "which environment am I about to hit" is never ambiguous. `deploy-prod.sh` is the deliberate friction point for the "never deploy to prod without explicit authorization" rule above — don't remove its confirmation prompt or add a flag that skips it non-interactively.

**Cost posture for dev**: on-demand billing everywhere (same as prod), no provisioned capacity, no NAT gateway. Dev's CloudWatch log retention is set via `./scripts/set-dev-log-retention.sh` (14 days) rather than template-managed `AWS::Logs::LogGroup` resources, to keep the template diff with prod minimal — re-run that script after deploying any *new* Lambda function to dev (a fresh function's log group starts at "never expire" until the script runs once against it). Dev's two scheduled jobs (`DailyMaintenanceFunction`/`WeeklyMaintenanceFunction`) only ever scan dev's own (normally-empty) tables, so they cost near-zero regardless of how long dev sits idle.

### SwiftUI navigation: never `NavigationLink(destination:)`, and watch where `navigationDestination(for:)` lives

This cost a full day of debugging (a screen that intermittently wouldn't load, or loaded then froze solid a moment later) before being root-caused, so the rule is non-negotiable:

1. **Never write `NavigationLink(destination: SomeView(...))` for a destination that owns its own `@State`** (a view model, etc.) — especially inside a `ForEach`. This older API eagerly *reconstructs* the destination (and re-initializes its `@State`) on every re-render of the row/parent, not just when tapped. For a stateful destination this can spiral into tens of thousands of reconstructions per second, pegging the CPU and sometimes preventing the push from ever completing. Always use `NavigationLink(value: someHashableValue)` paired with a matching `.navigationDestination(for: T.self) { ... }` instead.
2. **Where you declare `.navigationDestination(for:)` matters just as much as using it.** Declaring it directly on a view that is itself a pushed, frequently-re-rendering destination (e.g. on a detail screen whose `@Observable` view model changes often) reproduces the same bug one level removed: the destination-resolver closure gets re-registered on every re-render, and SwiftUI re-resolves the already-displayed child in a feedback loop. Register `.navigationDestination(for:)` as high up the navigation stack as practical — ideally on the tab-root view (see `QuestsView.swift` / `MyCommunityListView.swift`'s `.navigationDestination(for: Community.self)` and `.navigationDestination(for: CommunityGoalNavigationTarget.self)`), not on an intermediate screen. If the destination needs data that's only available deeper in the hierarchy (e.g. a goal's parent `communityId`, which `CommunityGoal` itself doesn't carry), bundle it into a small `Hashable` wrapper struct pushed as the nav value instead of registering the destination lower down — see `CommunityGoalNavigationTarget` in `Models/CommunityGoal.swift`.

**Symptom checklist** if a screen is misbehaving like this: it can look completely normal in a screenshot (a single frame renders fine) while the device is actually pinned at ~100% CPU on one core, unresponsive to input. A screenshot alone will not catch it. Diagnose with `ps -p <pid> -o %cpu=` sampled over a few seconds (idle should read ~0%), and if elevated, `sample <pid> 2 -file out.txt` to get an actual stack trace of the hot thread — grep it for repeated `init`/`body.getter` calls on the same view type to confirm a reconstruction loop before assuming anything else.
