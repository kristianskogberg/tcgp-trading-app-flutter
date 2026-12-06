# Monetization and marketing plan (launch)

Decided 2026-12-06. Tracking issue: #13. Terms follow `CONTEXT.md`.

## Strategy

The app is a peer-to-peer marketplace: it is only useful if a new user finds a **trade match** straight away. So **marketing comes first**. Monetization is a light, non-annoying way to pay that ships before launch.

Year-one money goal: **cover costs only**, about €400 a year at most (Apple developer fee, Supabase Pro if needed, domain, P.O. box).

## Monetization rules

These are fixed. Don't reopen them without the owner.

- **The core trading loop is always free and unlimited**: trade matches, chat, trade proposals, and notifications for proposals and messages. **No cap** on listings or wishlist entries: every entry is a possible match for someone else, so a cap reduces matches for everyone.
- **No ads. No subscriptions.** This is the main selling point.
- **Supporter unlock**: a one-time purchase at €4.99, plus optional tips at fixed amounts of €0.99, €2.99 and €9.99, which can be bought again. The stores don't allow tips of any amount the user types in. Tips sit in a "Leave a tip" section on the support screen, closed until tapped, below the unlock. They are cut first, with the metrics dashboard, if the build runs late.
- **Supporter perks**:
  - **Wishlist alerts**: a push notification when a new trade match appears for a wishlisted card. Not sent for every new listing, only when the trade is actually possible. Alerts close together are combined. Supporters can turn them off.
  - Themes, alternative app icons, extra match filters and sorting.
- **Supporter mark**: small, shown only on the player's profile and in the chat header. Never in match lists or search results.
- **Where supporter status comes from**: a purchase, the beta reward, or the launch offer, all stored in one Supabase flag that records the source.
- **Purchases go through RevenueCat**, free below $2.5k monthly revenue.

## Rewards

- **Beta reward**: supporter free forever, granted at launch, to accounts that:
  - were created before launch,
  - have at least 10 listings and at least 10 wishlist entries, and
  - have at least 1 completed trade.

  State these criteria in the beta recruitment post.
- **Launch offer**: the **first 100 players** to complete a trade within 7 days of launch get supporter free forever. No live counter in the app.
- **Completed trade**: a player marks their own side of an accepted trade proposal as complete. It counts for that player as soon as they mark it; the other player doesn't have to.

## Measuring

Use the app's own data in Supabase only. No analytics SDK, so no consent screen. The privacy policy says service data is analysed in aggregate.

- **Main number**: the share of new users who see at least one trade match in their first session.
- **Second**: completed trades per week.
- Also track: 7-day retention (from `profiles.last_active_at`) and sign-ups for each referral code (creators, PokeType, Reddit).

## Marketing

- **Headline**: *"Free trade matching for TCG Pocket. No ads. No subscriptions. Ever."* Line under it: *"Find trades in seconds."*
- **Positioning against competitors** (PokeTrade, PokeHub, Pocket Trader, Poke Trade Party): matching is free and unlimited (Pocket Trader puts it behind a subscription), with no ads or subscriptions, matches that respect card language and trade conditions, and trade proposals in the app.
- **App name**: not decided yet. The pattern is "<Brand> - for TCG Pocket". Never use "Pokémon" in the name or icon. Avoid names that look like a competitor's: "Poke…", "Pocket Trade(r)".
- **Unofficial disclaimer** in the store description and in the app: not affiliated with The Pokémon Company, Nintendo, Creatures or DeNA.
- **Shareable trade list**: a public web page for each user, to post in Reddit and Discord trade threads. It's the main free way to grow.
- **Closed beta**: 50–100 players, 3–4 weeks before launch, on Android closed testing and TestFlight. Recruit from Reddit, Discord and PokeType.
- **Launch day**: timed to a new Pocket set release, with:
  - Reddit and Discord posts, with moderator approval first
  - a PokeType in-app card, shown once, plus a line in PokeType's store description
  - 3–4 small Pocket creators at €50 each, each with their own referral code.

## Platforms, legal, tax

- iOS and Android at the same time, because Pocket trades work between the two.
- Android goes on the owner's existing personal Play account, created before November 2023 and so exempt from the 12-tester rule.
- **EU trader status** (Digital Services Act): use a P.O. box or virtual office address and a virtual phone number, not personal details.
- **Tax** (Finland):
  - Store income goes on the personal tax return as hobby or other earned income. Keep every receipt.
  - Fill in the W-8BEN tax form with Apple and Google.
  - The stores collect consumer VAT. No VAT registration is needed below €20,000 turnover a year.
  - Confirm with Vero before launch. Consider a sole trader business (toiminimi) if income grows well past costs.

## Timeline

Tentative target: a Pocket set release 8–10 weeks after 2026-12-06. The beta starts 3–4 weeks before launch day. If the build runs late, cut the metrics dashboard and the tips first.

## Build work (GitHub issues)

| Issue | What | Blocked by |
| --- | --- | --- |
| #14 | Supporter status in Supabase and the supporter mark | none |
| #15 | Complete trade button and `trade_completions` | none |
| #16 | Supporter unlock and tips through RevenueCat | #14 |
| #17 | Wishlist alerts for supporters | #14 |
| #18 | Launch metrics (last active, first trade match, referral codes, SQL) | none |
| #19 | Shareable trade list web page and deep links | none |
| #20 | Grant supporter for the beta reward and the launch offer | #14, #15 |
| #21 | Privacy policy and unofficial disclaimer | none |

## Owner checklist (no code)

- [ ] Choose the app name, then check both stores and the domain
- [ ] Buy the domain (for the shareable trade list)
- [ ] Get the P.O. box or virtual address and a virtual phone number, then declare trader status with Apple and Google
- [ ] Fill in W-8BEN in App Store Connect and Google Payments; confirm tax treatment with Vero
- [ ] Set up the products in App Store Connect, Play Console and RevenueCat
- [ ] Contact Reddit and Discord moderators before the beta post and before launch
- [ ] Recruit 3–4 small creators and give each one a referral code
- [ ] Add the PokeType cards (beta recruitment, then launch) and the store description line
- [ ] Pick the target set release and fix the beta start date
