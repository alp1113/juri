# Jüri improvement plan

Requested 8 September 2026 after the product review. Preserve existing work and
the charcoal/gold visual identity. Built and verified in this order.

## 1. Correctness and identity
- [x] Account-scoped local storage; no cross-account imports or publishing.
- [x] Cancel stale account work during sign-out/account changes.
- [x] Persist club changes on the server before updating the device.
- [x] Complete community rating reads, without the newest-1,000 cutoff.
- [x] Regression tests for account isolation, sync, and pagination.

## 2. Navigation and first experience
- [x] Browse before authentication; authenticate when contributing.
- [x] Five readable destinations: home, discussion, discover, activity, profile.
- [x] Discovery contains rankings, clubs, statistics, and games.
- [x] Preserve tab state; focused matchday entry points and honest empty states.

## 3. Visual polish and accessibility
- [x] Deliberately framed portraits, including photos without cutouts.
- [x] Compact recurring page headers and content-first layouts.
- [x] Legible chips, navigation, metadata, and flexible larger text.
- [x] Remove duplicate/development copy and contextual action mislabels.

## 4. Contribution and social payoff
- [x] Supporter takes and comparison entry points on home.
- [x] Club-first searchable player picker and contextual composition.
- [x] Match-level takes and discussion alongside performance takes.
- [x] Reply/reaction activity inbox with read state and links to discussion.
- [x] Shareable verdict cards and addressable destinations.
- [x] Real community man-of-the-match polls with results.
- [x] Focus early participation on shared recent fixtures.

## 5. Moderation and delivery
- [x] Private moderator queue with authenticated, authorized actions and audit.
- [x] Document moderator assignment and operating responsibility.
- [x] Additive backend migration, checked against existing schema.
- [x] Default/pilot tests, static analysis, web and iOS builds.
- [x] Visual walkthrough at phone dimensions and larger text.

## Verification (8 September 2026)

- `dart analyze lib test` — no issues.
- `flutter test` — 139 passed.
- `flutter test --dart-define=PILOT_MODE=true` — 139 passed.
- `flutter build web --dart-define=PILOT_MODE=true` — succeeded.
- `flutter build ios --simulator --debug` — succeeded.
- Large-text coverage: `experience_test` at 200% system text (five tabs plus
  statistics, clubs and games) and `match_ratings_test` at 2× through the
  match board, fixture and rating form.
- `20260908230000_community_experience.sql` applied to the linked Supabase
  project `nvfywqnmlhnlkcwtddye`.
- A built web load was opened at phone-sized Chrome. After the pagination
  cursor fix, community reads completed in one page. The Flutter web canvas
  did not expose tab semantics to this browser harness, so the five-tab
  walkthrough is the widget suite above rather than a click-through of
  `build/web`.

## Still a human responsibility

- Insert the operating account into `public.moderators` (see
  `docs/moderation.md`). Until that row exists, Profil will not show
  Moderasyon.
- Account deletion, KVKK copy, custom SMTP and App Store distribution were
  outside this plan.
- Android verification still needs an Android SDK on this machine.
- Community scores are still aggregated on the device from a full review
  download. That is fine for the pilot; it is not how a league-scale read
  should work.
