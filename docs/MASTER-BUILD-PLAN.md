# Biteaze F&B Growth Platform — Master Build Plan

**The definitive build document.** Version 1.1 · 3 July 2026 (v1.0 same day; v1.1 incorporates an 8-critic adversarial review — 83 findings triaged and applied: Meta API-shape corrections, erasure-proof HMAC ID scheme, slot-reservation frequency governor, contribution-margin economics, program-level holdout methodology, consent-split capture flows, ops/churn/growth model, M16–M18 modules). Supersedes and absorbs the never-committed `BITEAZE-FNB-MARKETING-SYSTEM.md` (the two docs that reference it now point here). Companion docs: [SUPABASE-TO-FIREBASE-REPLATFORM.md](./SUPABASE-TO-FIREBASE-REPLATFORM.md) (substrate mechanics — still valid except §3's tenancy shape, superseded by §2.2 here) and [DONATELLOS-OUTLET-PLAN.md](./DONATELLOS-OUTLET-PLAN.md) (outlet-1 runbook — still valid).

**What we are building:** a WhatsApp-first marketing-automation platform for F&B brands — Reelo-class feature set (CDP + segmentation + campaigns + auto-journeys + loyalty + feedback/reviews + QR capture + referrals), operated **done-for-you** by the Biteaze agency, plus one module Reelo does not have: **cross-brand partnership marketing** (local brands cross-promoting to each other's consented lists). Built on the `wacrm` fork in this repo (Next.js 16.2.6 / React 19.2.4), replatformed to Firebase (`androidbilling-f801b`, isolated named Firestore DB `whatsapp`, asia-south1).

**How to read this:** §1–2 lock the product and architecture decisions (each alternative gets a one-line reason it lost). §3 is the complete data model. §4–8 are engineering specs per subsystem. §9 is UI. §10 is the Meta ops runbook. §11 is the phased build sequence with exit gates — an implementing agent starts there and drills back into the spec sections. §12–15: economics, risks, owner decisions, named investigations. Numbers marked ⚠ are planning defaults from research (sources in the digests) — verify against live Meta docs at build time; the ones that changed twice in 12 months will change again.

---

## 1. Product definition

### 1.1 Positioning (decided)

**Done-for-you retention engine for Indian F&B, sold on measured incremental revenue.** Reelo sells software the owner must operate (their G2/Capterra complaints: "results aren't instant", learning curve, slow support, no weekend coverage). We sell the outcome: Biteaze operates the system, and the monthly report shows *incremental* revenue vs a holdout control — a number Reelo doesn't compute (their "204× ROI" is redeemed revenue ÷ message cost, ignoring discount cost and baseline visits).

- **Alternative lost — self-serve SaaS Reelo clone:** loses on distribution (Reelo has the Petpooja marketplace and 22–32k restaurants; we have a founder network), and the ₹999–3,500/mo price bracket is already commoditized by AiSensy/WATI.
- **Alternative lost — white-label Reelo (fork B in the Donatello's plan):** stays available as fallback, but surrenders the engine, the data, and the margin; the research confirmed the CSV + QR path gives us enough of Petpooja to run independently.

**Pricing (decided, owner can tune):** ₹10,000/outlet/month retainer (band ₹8–15k, keyed to consented-contact-base size — start Donatello's at ₹8k) + WhatsApp message costs rebilled at (Meta cost + 10% handling) **+ 18% GST on the whole invoice** (the markup forfeits pure-agent GST treatment under CGST Rule 33, so GST applies to the full rebilled line, and the agency books reverse-charge GST on Meta's import invoices — CA scope in I-4). Anchors: Reelo Growth ₹3,250/outlet/mo DIY; our labor replacement justifies 2.5–4×; Toast's "AI agent + success manager" pilot (+8% avg sales) validates the operated model. Cross-brand module: +₹1,000/outlet/mo add-on once live. **Never use in decks:** "98% open rates", "218×/204× ROI". Anchor to a conservative **3–5× ROI band** and *incremental-vs-holdout* framing — computed on **contribution margin, not revenue** (§12).

**Pricing-model register (alternatives recorded):**
- **Default: flat retainer** (above). Predictable for both sides; the measurement system is the renewal weapon, not the billing basis.
- **Hybrid floor + performance** (documented option for skeptical prospects): ₹6k/mo floor + 10% of holdout-verified incremental revenue, capped ₹18k/mo total — credible only because §5.3's holdout machinery exists; offer only where POS data quality supports it.
- **Pilot terms for clients #2–5:** 60 days at ₹5k with pre-agreed success criteria that auto-convert to full retainer (owner item O-10).
- **Rejected — pure rev-share:** measurement disputes, adverse selection, cash-flow volatility; agencies rarely sustain it.
- **Rejected — Reelo-style free self-serve tier:** every tenant costs real Meta onboarding + ops attention, and DIY tooling contradicts the operated positioning. The `orgs.plan='free'` enum value is reserved for exactly two internal uses: partner-lite merchants (§7) and agency demo orgs — never a public tier.
- **Channel decision — WhatsApp-only for customer messaging.** SMS lost (DLT registration overhead, ₹-per-SMS with worse engagement; documented trigger to revisit: >5% of contacts unreachable via 131026). Email lost for customers, but **transactional email (Resend or SES) ships in Phase 3** for owner-facing client reports and invoices.

### 1.1b Agency growth motions (the pipeline §11's economics assume)

1. **Client referral:** one month retainer free per referred outlet that signs — ₹10k CAC, an order of magnitude under alternatives.
2. **Partner-lite → full-tier funnel:** every cross-brand partner venue watching redemptions arrive is a warm lead; build the in-product moment ("you sent Donatello's 23 customers — see what running this for your own shop looks like").
3. **Channel partners:** Petpooja dealers/resellers, F&B consultants, restaurant-association chapters at 10–15% of first-year retainer.
4. **The case-study factory** (§11 Phase 2 deliverable, owner item O-8): Donatello's 90-day proof pack — pre/post repeat-visit rate, capture rate, pooled incremental revenue vs holdout at honest 3–5× framing, review delta, 60-second owner video, WhatsApp-forwardable one-pager. Consent-to-publish + logo rights signed in the MSA **before go-live** (hardest to get after results are merely okay).
5. **Target (tracked in §1.4):** ≥2 signed clients from outside the founder network by end of Phase 3.

### 1.2 The four planes (unchanged from the original design, now fully specified)

1. **Reactive lifecycle plane** — webhook-driven: inbound messages, QR opt-ins, feedback replies, redemptions. Rides free service windows.
2. **Scheduled campaign plane** — journeys and broadcasts: birthdays, winbacks, dead-hour fills, festivals. Pays marketing-template rates; every send passes the gate.
3. **Nightly intelligence plane** — Cloud Functions rollups: customer metrics/RFM, lifecycle transitions, campaign ROI vs holdout, quality monitoring.
4. **One send gate** — `evaluateSend()` — every business-initiated message from every subsystem passes exactly one gate (consent, suppression, frequency, quiet hours, margin guardrails, holdout, quality state). No exceptions; this is the platform's spine.

### 1.3 Module inventory (what "all-inclusive" means, concretely)

| # | Module | Reelo parity? | Phase |
|---|---|---|---|
| M1 | Contact capture: Smart QR → wa.me, staff-attributed QRs, CSV import, POS ingest, Zomato opt-in ingest | parity + | 1 |
| M2 | Consent & suppression engine (DPDP-grade ledger, STOP, 131050, Meta prefs webhook) | **better** | 1 |
| M3 | POS ingestion: Petpooja CSV (hostile-input parser) → orders/covers/daypart | parity (their API vs our CSV) | 1 |
| M4 | Customer intelligence: metrics rollup, RFM, lifecycle stages, lapse-gap model | parity + (transitions as triggers) | 1–2 |
| M5 | Broadcast campaigns v2: wizard, coupon offers, scheduling, server-side queue | parity | 2 |
| M6 | Auto-journeys ("AutoPilot"): welcome→visit-2, winback ladder, birthday/anniversary, expiry reminders, post-visit | parity | 2 |
| M7 | Loyalty: cashback wallet + visit-stamps, margin-guarded rewards, OTP/staff redemption, expiry engine | parity + margin guardrails | 4 (lite in 1) |
| M8 | Feedback → review funnel: post-visit rating, detractor interception, Google review ask (no gating) | **better** (compliant) | 1 |
| M9 | Attribution & ROI: phone-locked codes, POS reconciliation, per-journey 10% holdout, incremental revenue reports | **better** | 1–2 |
| M10 | Referrals: two-sided, WhatsApp-native share, paid-visit-validated rewards | parity | 4 |
| M11 | Gamification: spin-the-wheel capture, scratch-card rewards, streak challenges targeting dead dayparts | parity + | 4 |
| M12 | Prepaid membership/wallet (₹5,000 → ₹6,500 credit), staff QR leaderboard | parity | 4+ |
| M13 | **Cross-brand partnership network** (§7) | **unique** | 5 |
| M14 | WhatsApp Flows: booking, feedback form, birthday-club signup | leapfrog (Reelo lacks) | 2–4 |
| M15 | Agency console: multi-org operations, cross-org inbox, client reporting, credits/billing | n/a (internal) | 3 |
| M16 | **Managed CTWA acquisition**: agency-run Click-to-WhatsApp ad budgets, `ctwa_clid` capture, Conversions-API feedback from POS-verified redemptions | **unique** (POS-truth ad optimization) | 3 |
| M17 | Task-scoped AI concierge: menu/hours/booking/loyalty Q&A on inbound, human handoff | leapfrog | 3 |
| M18 | Google Wallet loyalty pass: live balance + geofenced "you're nearby" nudges (₹0, no template cap) | leapfrog | 4 |

### 1.4 Success metrics (the numbers the platform itself must report)

Per outlet: opt-in capture rate (% of bills → consented contact; target >40% with staff incentive), repeat-visit rate and days-between-visits delta, % of customers reaching visit 4 (the ~95%-retention habit line), **pooled program-level incremental contribution vs holdout with confidence interval** (§5.3 — the headline; per-campaign numbers are redemption counts, labeled non-incremental), campaign redemption rate (plan on 3–7% own-brand, 1–3% partner offers), free-window message share (>45% year-1, 60% stretch), review velocity + average rating, quality rating (stay Green). Per agency: MRR, **measured operator hours per outlet (target ≤1h/outlet/mo by end of Phase 3)**, **month-6 logo retention ≥80%**, message-cost pass-through reconciliation, ≥2 non-founder-network clients by end of Phase 3.

---

## 2. Locked architecture decisions

### 2.1 Substrate — Firebase on `androidbilling-f801b`, named DB `whatsapp` (unchanged)

As per the replatform doc. Non-negotiable guardrails stand: `firebase.json` pins `"database": "whatsapp"`; nothing here ever deploys to `(default)` (EazePOS). New facts from research that shape the build: **the named DB has no free tier** (the project's one free DB is `(default)`), and **only 2nd-gen Cloud Functions triggers work on named DBs** — all Firestore triggers in this plan are v2 with the `database: 'whatsapp'` option. Infra cost is a rounding error (~$25–40/mo at 1M sends vs ~$10k/mo Meta bill) — optimize for delivery correctness, never for Firestore pennies.

### 2.2 Tenancy — **brand (`org`) is the tenant; outlet and channel are sub-entities** (supersedes replatform §3's account=outlet)

The inherited wacrm shape (1 user = 1 account = 1 outlet = 1 WABA config) contradicts every external gravity well the research found: Meta messaging limits are **per Business Portfolio ≈ per brand** (since 7 Oct 2025), the DPDP data fiduciary is the **brand's legal entity**, per-user marketing caps follow the **customer** (not the number), and chain loyalty must redeem cross-outlet (Reelo's Jumboking runs 140 stores brand-scoped). Re-keying tenants later touches every document, index, and rules file — it is the one un-deferrable decision.

**Decision:** every document carries `orgId` (tenant key), plus `outletId` and (on messages) `channelId` where applicable, from the first Firestore write — even while Donatello's is 1 org : 1 outlet : 1 channel. What we defer (cheap later): org-switcher UI, agency console, per-outlet role scoping, rollup dashboards.

- **Alternative lost — keep account=outlet, bolt an org layer on later:** merging per-outlet customer docs later is a destructive dedupe of loyalty balances and consent provenance.
- **Alternative lost — subcollections under `orgs/{orgId}/…`:** loses nothing functionally but diverges from the replatform doc's ported repo layer and complicates composite indexes; top-level collections with an `orgId` field + deterministic doc IDs achieve the same isolation with simpler rules. (Messages and broadcast recipients stay as subcollections under their parents — natural read patterns, as already planned.)

**Roles:** keep wacrm's `owner|admin|agent|viewer` per org (via a top-level `memberships` collection, §3), and add a platform-level `agencyRole: 'admin'|'operator'` custom claim for Biteaze staff — role *class* only in claims (1,000-byte cap; never enumerate tenant IDs).

### 2.3 WhatsApp number topology — **one marketing number per brand, client-owned portfolio (Tech Provider), agency-hosted bridge for clients 1–5**

- Per-outlet numbers add **zero reach** (per-user marketing cap follows the human) and **zero capacity** (portfolio-shared limits since Oct 2025). Default: 1 number per brand; split per-region only when 80 MPS throughput or language segmentation forces it (never at our scale soon).
- End-state: we are a **Meta Tech Provider** (mandatory for ISVs since 30 Jun 2025); each client onboards via **Embedded Signup** into **their own portfolio** — they own WABA/number/quality/templates, attach their own card (Tech Providers cannot rebill Meta), and we hold system-user access. Our real switching costs at churn are **operational, not data custody** (the client is the DPDP fiduciary and the MSA's data-export clause returns their data): tuned running journeys, the holdout/ROI measurement history (unreproducible elsewhere), template quality standing, and the operator relationship. Meta never migrates chat history — real but thin. Retention is engineered via the §12 churn levers, not lock-in.
- Bridge (client #1, ≤5 clients): host the WABA in the **agency's portfolio** with the **agency's card**, rebilled with margin — Standard Access suffices for portfolio-owned WABAs, so client #1 does not wait on App Review. **Fresh SIM for Donatello's API number** (manual registration of a live Business-App number deletes its chat history; Coexistence — keeping the owner's app — is only available via Embedded Signup, which we adopt at Tech Provider stage).
- **Alternative lost — ride a BSP (AiSensy/360dialog):** 10–26% message markup, no differentiation, and the engine is the product we're building. Falls back in only one scenario: client-card friction kills deals (then 360dialog's flat-fee billing rail, no-markup, is the named fallback).

### 2.4 Send infrastructure — **Cloud Tasks queue per phone number** (kills the browser-orchestrated sender)

The current broadcast engine runs in the browser tab (`src/hooks/use-broadcast-sending.ts`) with in-memory rate limits (`src/lib/rate-limit.ts`) — stranded broadcasts on tab close, no retries, no server-side pacing. Replacement (full spec §4):

- **Cloud Tasks**, one queue per business phone number: `maxDispatchesPerSecond: 40` (headroom under Meta's 80 MPS default), `maxConcurrentDispatches: 50`, named tasks `{campaignId}--{contactId}--{attempt}` for enqueue dedup (attempt suffix is load-bearing: Cloud Tasks rejects re-creation of a recently executed task name, so retries/operator-retry increment `attempt` on the recipient doc; dedup protection is only needed for attempt 0), native retry with backoff, native pause/resume. Cloud Tasks *is* the distributed rate limiter — no Redis (≈$36/mo minimum, VPC pain; revisit only past ~500 MPS).
- **Worker shape (v2 constraint):** the send-worker is an **HTTP endpoint** (Cloud Run or HTTP function) receiving Cloud Tasks HTTP-target tasks with OIDC service-account auth — NOT `onTaskDispatched`, which binds exactly one auto-created queue per deployed function with deploy-time static rate limits and cannot serve N dynamic per-channel queues. Channel onboarding creates its queue via the Cloud Tasks Admin API (`@google-cloud/tasks` `CreateQueue`, per-channel `maxDispatchesPerSecond`) and stores `queuePath` on the channel doc; `UpdateQueue` is also how the §8.3 YELLOW-quality "halve dispatch rate" is implemented.
- **Webhooks:** dedicated Cloud Run service (`min-instances: 1`), verify signature, `create()` a raw event doc with **deterministic ID** `hash(wamid + statusType)` (free idempotency vs Meta redelivery), return 200 in <1s, process via 2nd-gen Firestore trigger. Never post-response work on serverless (the current fire-and-forget `processWebhook` dies on Cloud Run).
- **Status merges are rank-guarded** (`queued=0 sent=1 delivered=2 read=3` + terminal `failed`), never strict state machines — Meta statuses arrive out of order.
- **Alternatives lost:** Pub/Sub (no rate control, no scheduled delivery, no per-task dedup); Firestore-trigger fan-out (at-least-once duplicates = double-billed spam); keeping Next.js API routes as the send path (no pacing, request timeouts).

### 2.5 Scheduling — **~4 shared Cloud Scheduler jobs + Cloud Tasks `scheduleTime`**

Shared crons (never per-outlet jobs): ① every-5-min due-scanner (journeys/broadcast schedules beyond the 30-day Cloud Tasks horizon, from a `journeyDue` collection), ② nightly per-org intelligence rollup (timezone handled in code), ③ hourly ops sweep (stuck runs, template quality, reconciliation), ④ daily janitor (TTL support, expiry reminders builder). Journey steps due ≤30 days enqueue directly with `scheduleTime` + named task dedup. Replaces the externally-pinged `GET /api/automations/cron` + `GET /api/flows/cron` (and their shared `AUTOMATION_CRON_SECRET`).

### 2.6 The single send gate — `evaluateSend()` (new, the most important function in the codebase)

Today there are **four parallel Meta-send implementations** (`/api/whatsapp/send`, `/api/whatsapp/broadcast`, `src/lib/automations/meta-send.ts`, `src/lib/flows/meta-send.ts`) and none checks consent, frequency, quiet hours, or quality. Decision: one server-side module `src/lib/messaging/gate.ts` exporting `evaluateSend(ctx): Allow | Deny(reason) | Defer(until)` — called for *every* business-initiated message.

**Config resolution (defined before the checks can mean anything):** gate parameters live in `orgProfiles/{orgId}` (org-level defaults: `quietHours`, `maxMarketingMsgsPerContactPerWeek`, `globalHoldoutPct`, languages) with `outletProfiles/{outletId}` as overrides that apply only when the send context carries an `outletId` (resolution: outlet override → org default). The **margin guardrail resolves against the offer's `outletId`** — `outletId` is REQUIRED on every offer object; org-wide offers use `min(marginBps − minRetainedMarginBps)` across the org's outlets. Holdout precedence: `campaign.holdoutPct` if set, else org `globalHoldoutPct`; a `measured: boolean` flag on the campaign/journey decides whether the holdout check runs at all.

Checks, in order (cheapest first, all reads O(1) by deterministic doc ID):

1. **Suppression** — `suppression/{orgId}_{contactHash}` exists → Deny(`suppressed`).
2. **Consent** — `contact.consent.state !== 'opted_in'` for marketing category → Deny(`no_consent`). Utility in an open service window bypasses this check only for transactional content. Partner campaigns additionally require purpose `partner_offers`.
3. **Minor protection** — `dob` includes a year and computed age < 18 → Deny(`minor`) for all marketing (DPDP §9(3) prohibits targeted advertising at children absolutely — ₹200cr tier). DOB-with-year is the only age signal; documented as best-effort posture in §8.1.
4. **Frequency slot** — marketing category draws from **one weekly slot pool per contact shared by broadcasts AND journeys** (default 1 marketing template/contact/week). Mechanism is **reservation, not post-send counting** (a post-send counter races: two concurrent dispatchers both pass, both send): the dispatcher/journey scheduler reserves `frequencySlots/{orgId}_{contactHash}_{weekKey}` in a transaction at enqueue time; released on permanent failure or holdout-deny. Known-in-advance high-priority sends (`date_annual` journeys, e.g. birthdays) reserve their slot at `journeyDue` creation up to 7 days ahead, so lower-priority sends find the week already full — this is how journey `priority` (numeric) actually arbitrates; priority cannot win retroactively. The campaign wizard pre-flight shows how many recipients are already slot-blocked. Also: if a 131049 was logged for the contact today, Defer(+24h).
5. **Quiet hours** — resolved quiet window (default 21:30–10:00 IST) → Defer(next window open).
6. **Quality circuit-breaker** — channel `qualityRating !== 'GREEN'` or `campaignsPaused` → Defer for marketing; sends flagged `transactional: true` (utility/service — redemption confirmations, J4 feedback ask) continue. Template `status === 'PAUSED'` → Phase 1: Deny(`template_paused`) + ops alert; Phase 2+: rotate to sibling `variantGroup` variant.
7. **Holdout** — deterministic `holdoutBucket` (0–99, frozen per contact) < resolved holdout pct × 100 AND `measured: true` → Deny(`holdout`) *and log holdout membership for the ROI job*.
8. **Margin guardrail** — offer object present: `offer.depthBps > (resolved marginBps − minRetainedMarginBps)`, or a `free_item` of plate value without `conditions.minPaidCovers` satisfied at redemption config → hard Deny(`margin_guardrail`). Enforced at campaign creation in the UI first (with compliant alternatives proposed); the gate is the backstop. This is what makes "never discount the buffet plate" structural.
9. **Suppress-the-loyal (offer-bearing sends only)** — the doctrine's second half: *never discount the already-coming*. Default audience exclusion: `lifecycleStage == 'active' AND recencyDays < medianVisitGapDays` → Deny(`already_coming`) unless the operator explicitly overrides (override logged). Burning COGS on non-incremental visits is what quietly destroys the incremental number the business is sold on. Upgrades to `p_alive`-based suppression when §5.5 BG/NBD ships.

The send-worker re-runs the **full gate** (including the frequency reservation check) inside the reservation transaction at send time — dispatcher pre-filter is an optimization, not the enforcement point. Every Deny/Defer writes a `sendDecisions` log entry (reason, campaignId, contactId) — debuggability + the DPDP processing log.

### 2.7 Analytics — precomputed by Cloud Functions, never ad-hoc (unchanged, now specified)

Firestore can't do `ntile`/joins/windows. Nightly `recomputeCustomerMetrics` (per org, timezone-aware) writes `customerMetrics/{orgId}_{contactHash}`; `rollupProgramIncrementality` + `rollupCampaignRoi` write the ROI docs (§5.3); dashboards read precomputed docs + Firestore aggregation COUNT queries (1 read/1k index entries); live campaign progress uses 10–20 sharded counters per campaign, folded into a `stats` field every 30–60s. Mirrors EazePOS's `dailyAnalyticsRollup` pattern.

### 2.8 Meta API client — keep and harden `src/lib/whatsapp/meta-api.ts`

Keep the named-args single-file client (good bones: send builders, template CRUD, resumable upload). Harden: bump pinned `v21.0` → current stable at build time; add **typed error taxonomy** (stop discarding Meta error codes — parse `error.code`/`error_subcode` into a `MetaApiError` with `code`, `retryable`, `permanent` flags); add per-call timeout via `AbortSignal.timeout(15_000)`; capture `statuses[].errors[]` in the webhook types (today's types omit them, so 131049/131026/131050 never reach recipient rows). Error handling table in §4.4.

**MM Lite hedge:** Meta's **Marketing Messages Lite API** (launched April 2025 — Meta-side delivery optimization, built-in click tracking) is signaled as the future home of marketing sends, with Cloud API marketing support expected to phase down during 2026 ⚠. Structure `src/lib/messaging/sender.ts` to **route by message category** (marketing → MM Lite adapter when adopted; utility/service → Cloud API) so the migration is one adapter, not a rewrite. Named investigation I-7; risk register §13. MM Lite's engagement-timed delivery also partially obsoletes the home-grown send-time optimization deferred in §5.5.

### 2.9 Encryption & secrets

Keep AES-256-GCM app-layer encryption for WABA tokens (`src/lib/whatsapp/encryption.ts`) with two upgrades: **key id prefix** (`v2:{keyId}:iv:ct:tag`) enabling rotation, and move `ENCRYPTION_KEY` + `FIREBASE_SERVICE_ACCOUNT` + `META_APP_SECRET` into **Google Secret Manager** (Functions v2 `defineSecret`) — `.env.local` only for local dev. Retire the legacy CBC fallback after a one-time re-encryption pass. System-user tokens (agency portfolio bridge) are "never-expire" — encrypt at rest, scope minimal (`whatsapp_business_messaging` + `whatsapp_business_management`), audit token use.

---

## 3. Domain model (Firestore `whatsapp` DB — complete)

Conventions: top-level collections; every doc carries `orgId`; money is integer minor units (paise) `*_minor`; timestamps are Firestore `Timestamp`; deterministic IDs noted per collection are load-bearing (idempotency/O(1) checks). The Postgres migrations `027–030` remain the semantic reference for the F&B fields; enum vocabularies live in TypeScript validators (`src/types/` + zod-style guards) since Firestore has no enums. TTL policies noted inline.

### 3.1 Identity & tenancy

| Collection | ID | Shape (key fields) |
|---|---|---|
| `orgs/{orgId}` | auto | `name, legalName, gstin?, plan ('pilot'\|'retainer'\|'free' — 'free' reserved for partner-lite + demo orgs, §1.1), billingMode ('agency_bridge'\|'own_portfolio'), metaBusinessId?, defaultCurrency 'INR', createdAt` — the brand = tenant = DPDP fiduciary |
| `orgProfiles/{orgId}` | =orgId | org-level gate defaults (§2.6 config resolution): `quietHours, maxMarketingMsgsPerContactPerWeek (def 1), globalHoldoutPct (def 0.15 for orgs <5k contacts, else 0.10), primaryLanguage, languages[], inboxOwnership 'agency'\|'owner'` |
| `outlets/{outletId}` | auto | `orgId, name, address, geo (lat,lng), googlePlaceId? (review polling, §6.4), posType 'petpooja'\|'manual'\|'none', posRestaurantId?, timezone 'Asia/Kolkata', serviceWindows JSON, active` |
| `outletProfiles/{outletId}` | =outletId | per-outlet overrides + the migration-027 config: `outletType, market, dataSources[], avgOrderValueMinor, marginBps, minRetainedMarginBps, cuisines[], languages[], quietHours?, maxMarketingMsgsPerContactPerWeek?, rfmThresholds, lapseDays, attributionWindows, config` |
| `channels/{channelId}` | auto | `orgId, phoneNumberId (UNIQUE, tenant-resolution key for webhook POSTs), wabaId, displayName, displayNameStatus, accessTokenEnc, pinEnc?, queuePath (Cloud Tasks queue, created at onboarding via Admin API), qualityRating 'GREEN'\|'YELLOW'\|'RED'\|'UNKNOWN', messagingTier, portfolioOwner 'agency'\|'client', registeredAt, campaignsPaused bool, lastQualityEventAt` — **no per-channel verify token**: Meta webhook GET verification carries no phone_number_id; one app-level `META_WEBHOOK_VERIFY_TOKEN` lives in Secret Manager |
| `staff/{id}` | auto | `orgId, outletId, name, pinHash, role 'cashier'\|'manager', active` — powers QR attribution (§6.1), `/redeem` auth (§6.2), leaderboards (§6.3, M12) |
| `memberships/{uid}_{orgId}` | deterministic | `uid, orgId, role 'owner'\|'admin'\|'agent'\|'viewer', outletIds? [], invitedBy, createdAt` — replaces `profiles.account_id` as membership truth |
| `profiles/{uid}` | =uid | `name, email, avatarUrl, defaultOrgId` (client users); agency staff carry `agencyRole` custom claim instead |
| `invitations/{id}` | auto | port of `account_invitations`: `orgId, tokenHash, role, expiresAt, acceptedBy?` |
| `apiKeys/{id}` | auto | port of 026: `orgId, keyHash, keyPrefix, scopes[], lastUsedAt, expiresAt, revokedAt` |

### 3.2 Customers & consent

| Collection | ID | Shape |
|---|---|---|
| `contacts/{orgId}_{contactHash}` | **deterministic**, `contactHash = truncHMAC-SHA256(phoneNormalized, pepper)` | `orgId, phone (E.164 — a scrubbable FIELD, never in the ID), phoneNormalized, bsuid? (store from webhooks when Meta ships it), name, email?, gender?, dob? (MM-DD + optional year), anniversary?, language 'en'\|'hi'\|… (captured via J1 quick-reply or script detection on first inbound; org primary as fallback), tagIds[], customValues map, source ('qr_table'\|'qr_bill'\|'ctwa'\|'pos_csv'\|'zomato_optin'\|'referral'\|'walk_in'\|'import'), sourceStaffId?, ctwaClid? (ad attribution, §6.1/M16), consent {state 'opted_in'\|'opted_out'\|'pending'\|'legacy_notice_sent', lastEventAt, purposes ['marketing','partner_offers'?]}, lastMarketingDeliveredAt, last131049At?, mergedInto? (tombstone pointer), createdAt` — **ID scheme rationale (erasure-proof, decided at schema freeze, un-migratable later):** raw phone in a deterministic doc ID cannot be erased (Firestore IDs are immutable) and a plain SHA-256 of a 10-digit mobile is brute-forceable; the peppered HMAC (pepper in Secret Manager) keeps O(1) idempotent upserts while making the ID pseudonymous. Same `contactHash` keys `suppression`, `customerMetrics`, `loyaltyBalances`, `frequencySlots`. **Erasure** = scrub the contact doc's PII fields; suppression tombstone keeps only the HMAC. **Merge op** (phone change, server-only `mergeContact(oldId, newPhone)`): new doc copies profile; consent does NOT transfer unless the new number opted in (re-confirm, logged); loyaltyLedger gets `transfer` entries; the OLD frozen `holdoutBucket` wins (frozen means frozen); old doc becomes `{mergedInto}` tombstone checked by the webhook upsert path; historical recipients/consentLog/messages are immutable and keep oldId |
| `consentLog/{id}` | auto | **append-only** (029 verbatim): `orgId, contactId, event 'opt_in'\|'opt_out', purpose, source, consentText, noticeVersion, artifact (inbound wamid / QR id / form id), capturedAt` — rules: create-only, no update/delete; the DPDP evidence ledger |
| `suppression/{orgId}_{contactHash}` | **deterministic** | `reason 'opt_out'\|'meta_pref_optout'\|'hard_bounce'\|'complaint'\|'manual', createdAt` — O(1) gate check; survives erasure (retention needed to honor the opt-out — DPDP §12-defensible because the key is a peppered HMAC, not the phone) |
| `customerMetrics/{orgId}_{contactHash}` | deterministic | migration-030 semantics + additions: `firstOrderAt, lastOrderAt, lastEngagedAt, orderCount, totalSpendMinor, aovMinor, recencyDays, avgCovers, beverageAttachRate, favoriteDaypart, favoriteItems[] (top item names + category counts from fnbOrders.items — item-level segment targeting), rScore, fScore, mScore, rfmSegment, lifecycleStage 'lead'\|'new'\|'promising'\|'active'\|'slipping'\|'at_risk'\|'lapsed'\|'lost', previousStage, stageChangedAt (the transition trigger), medianVisitGapDays, lapseRatio, churnRisk, ltvMinor, visitCountByOutlet map, lastFeedbackRating?, isMessageable (denormalized), holdoutBucket 0–99 (frozen), nextOccasionAt?` |
| `segments/{id}` | auto | saved audiences (Reelo "Smart Groups" parity): `orgId, name, filter (closed grammar: predicates over enumerated customerMetrics/contact fields — lifecycleStage, rfmSegment, recencyDays, orderCount, totalSpendMinor, favoriteItems contains, tagIds contains, consent.purposes contains, lastFeedbackRating, favoriteDaypart — ops: eq/in/gte/lte/contains, AND of ORs), countCache + countAt (nightly rollup or COUNT query), createdBy` — campaign dispatch snapshots matching contact ids; each predicate maps to a §3.6 composite index |
| `frequencySlots/{orgId}_{contactHash}_{weekKey}` | **deterministic** | `reservedBy (campaignId\|journeyId), priority, reservedAt` — the §2.6 slot-reservation truth; transaction-created |
| `tags/{id}`, `customFields/{id}`, `contactNotes/{id}` | auto | ports; tag M:N denormalized into `contact.tagIds[]` |

### 3.3 Conversations & messaging

| Collection | ID | Shape |
|---|---|---|
| `conversations/{id}` | auto | port: `orgId, contactId, channelId, status, assignedTo?, lastMessageText/At, unreadCount, serviceWindowExpiresAt` (**new** — computed from last inbound; powers free-window engineering), `ctwaWindowExpiresAt?` (72h FEP) |
| `conversations/{cid}/messages/{id}` | auto | port: `wamid, senderType, contentType, text/mediaUrl, status + statusRank, errorCode?, interactiveReplyId?, campaignId?, journeyRunId?` |
| `webhookEvents/{hash}` | **deterministic** — webhook-svc explodes each POST into one doc per entry/change item; ID = `sha256(wamid+statusType)` for message/status items, `sha256(field + naturalKey + eventTimestamp)` for non-wamid items (template name+language+event, user_preferences contact+value, capability updates) | raw Meta payload item, `processedAt?` — audit + replay + dedup; **TTL 30 days** |
| `templates/{id}` | auto | port of `message_templates` + `variantGroup` (per-campaign-type AND per-language variants — send-worker resolves contact.language → variant, org-primary fallback), `pauseCount` (Meta ladder: pause #1 = 3h, #2 = 6h, #3 = DISABLED/terminal), per-template `qualityScore` |
| `campaigns/{id}` | auto | replaces `broadcasts` — **broadcasts only** (journey sends bypass the dispatcher, §5.2): `orgId, outletScope ('org'\|outletIds[]), channelId, partnershipId?, templateRef {name, variantGroup}, variables map, offer? (→ §5.4 offer object), audience (segmentId\|inline filter), scheduleAt?, measured bool, holdoutPct?, status 'draft'\|'scheduled'\|'dispatching'\|'sending'\|'sent'\|'paused'\|'cancelled'\|'failed', counts {queued, sent, delivered, read, replied, failed, capped131049, heldOut, slotBlocked}, statsShards subcoll, costEstimateMinor, createdBy` |
| `campaigns/{id}/recipients/{contactHash}` | =contactHash | `status ladder + rank, attempt (task-name suffix), wamid?, errorCode?, sentAt/deliveredAt/readAt/repliedAt, gateDecision ('allowed'\|deny reason), offerCodeId?, billedCategory 'marketing'\|'utility'\|'free_window', estCostMinor (stamped at send — feeds cost reconciliation)` |
| `sendDecisions/{id}` | auto | gate log (§2.6); **TTL 400 days** (≥1y DPDP processing-log retention) |
| `pricingRates/{country}_{category}_{effectiveDate}` | deterministic | admin-editable Meta rate card (rates are volatile ⚠) — source for `estCostMinor` and invoices |
| `orgCosts/{orgId}_{monthKey}` | deterministic | nightly cost rollup by billedCategory — reconciled vs Meta invoice (Meta-net, pre-GST) in the agency console |
| `billingLedger/{id}` + `orgBilling/{orgId}` | auto/=orgId | retainer + message pass-through entries (campaignId/wamid refs), GST-compliant invoice generation (pass-through is a taxable line, §12) |

### 3.4 F&B events & attribution

| Collection | ID | Shape |
|---|---|---|
| `fnbOrders/{id}` | auto; **unique guard** `posDedup = sha256(outletId+source+externalId)` stored + queried before insert | migration-028 verbatim: `orgId, outletId, contactId?, source 'petpooja_csv'\|'manual'\|…, externalId (bill no), billDate, orderType, covers, daypart, grossAmountMinor, discountAmountMinor, discountReason?, netAmountMinor, beverageAmountMinor, items[] embedded {name, category 'buffet'\|'food'\|'beverage'\|'dessert'\|'addon', qty, unitPriceMinor, lineTotalMinor}, paymentType, placedAt, attributedCampaignId?, attributedSendId?, attributionMethod 'code'\|'phone'\|'time_window'\|null` |
| `fnbVisits/{id}` | auto | 028 verbatim: engagement without a bill (`qr_scan, reservation, review_left, birthday_signup, ctwa_lead, walk_in, redemption`) |
| `offerCodes/{code}` | **=code** (e.g. `DON-K7F3Q2`, ≤15 chars) | `orgId, outletId?, contactId, campaignId, partnershipId?, offerSpec, issuedAt, expiresAt, status 'issued'\|'redeemed'\|'expired'\|'void', redeemedAt?, redeemedBy (staffId), billMatchStatus 'unmatched'\|'probable'\|'exact'` |
| `campaignRoi/{campaignId}` | =campaignId | nightly rollup: treated/holdout sizes, conversions each, `liftAbs, incrementalVisits, incrementalRevenueMinor, messageCostMinor, offerCogsMinor, netMinor` |
| `posImports/{id}` | auto | import run log: file hash, rows read/inserted/deduped/errored, unmatched-phone count — the ops surface for M3 |

### 3.5 Journeys, loyalty, partnerships (shapes summarized; full specs §5–§7)

- `journeys/{id}` — journey definition: trigger (`lifecycle_transition`\|`event`\|`date_annual`\|`schedule`), nodes[] embedded (see §5.2 node set), active, measured + holdoutPct, **priority (numeric — slot arbitration via advance reservation, §2.6.4)**, **transactional (bool — bypasses `campaignsPaused`, utility templates only)**.
- `journeyRuns/{id}` (per-contact run state — the recipient-equivalent for journey sends) + `journeyDue/{id}` (`runAt`-scanned queue; ≤30-day steps go straight to Cloud Tasks `scheduleTime`) + `journeyStats/{journeyId}_{monthKey}` (sharded-counter rollup) + `journeyRoi/{journeyId}_{monthKey}` (nightly, from attributed orders).
- `loyaltyPrograms/{orgId}` (one per brand: mode `'cashback'|'stamps'`, earnRate, expiryDays 45, reminderDaysBefore 7, minSpendMinor, dailyRedemptionCap, redemptionCapPctOfBill, excludedPaymentTypes ['zomato','swiggy'], welcomeCreditMinor — endowed progress; **explicit deferral: points + tiers post-Phase 4, gated on first multi-outlet chain client**), `loyaltyLedger/{id}` (append-only earn/burn/expire/transfer entries), `loyaltyBalances/{orgId}_{contactHash}` (denormalized; also drives the M18 Google Wallet pass object updates).
- `partnerships/{id}` + `partnershipProposals/{id}` — §7.
- `referrals/{id}` — referrer contactHash, code, invitee events, reward state machine (`invited → visited(paid bill matched) → rewarded`).
- `feedback/{id}` — rating 1–5, dimensions, text, `interceptedAt?` (detractor alert), `reviewAskSentAt`.
- `reviewSnapshots/{outletId}_{date}` — daily Google Places API poll (rating, review count) per `outlets.googlePlaceId` — the data path for review velocity (§6.4).
- `grievances/{id}` — `orgId, contactHash?, type, openedAt, dueAt (≤90d SLA), status, resolutionNote` (§8.1).
- `flows/{id}` + `flowRuns/{id}` + `flowRunEvents` — port per replatform §3 mapping (nodes embedded, orgId stamped) — the conversational layer §5.2 keeps.
- `pipelines/{id}`, `deals/{id}` — ported per replatform mapping (O-7: hidden from F&B nav, kept functional).
- `qrCodes/{id}` (§6.1), `offerCodes/{code}` (§3.4), `posImports/{id}` (§3.4), `auditLogs/{id}` (§8.2), `contentLibrary/{id}` (§9 — occasion/goal-keyed bundles: approved template + offer + audience preset, per language; + the India festival calendar dataset).

### 3.6 Firestore security rules & indexes (posture)

All writes go through server code (Admin SDK bypasses rules) — rules exist to gate **client reads** for the realtime inbox and dashboards: membership check via `memberships/{uid}_{orgId}` `get()` + `agencyRole` claim short-circuit; `consentLog`/`loyaltyLedger`/`webhookEvents` are **never client-readable**; `create`-only where append-only. Composite indexes (initial set, `firestore.indexes.json`): `customerMetrics(orgId, lifecycleStage, isMessageable)`, plus one per §3.2 segment predicate — `customerMetrics(orgId, rfmSegment)`, `(orgId, recencyDays)`, `(orgId, orderCount)`, `(orgId, favoriteDaypart)` — `fnbOrders(orgId, placedAt desc)`, `fnbOrders(outletId, billDate)`, `campaigns(orgId, status, scheduleAt)`, `journeyDue(runAt)`, `offerCodes(orgId, status, expiresAt)`, `conversations(orgId, status, lastMessageAt desc)`. Run `firebase-security-rules-auditor` skill on the ruleset before first deploy (it deploys per-database — the `whatsapp` pin protects EazePOS).

### 3.7 Config, secrets & provisioned-infrastructure inventory

**Secret Manager** (consumed via Functions v2 `defineSecret` / Cloud Run secret mounts; `.env.local` for local dev only): `ENCRYPTION_KEY` (WABA token AES-GCM, key-id-prefixed), `CONTACT_HASH_PEPPER` (§3.2 HMAC — rotation impossible without re-keying, treat as permanent), `FIREBASE_SERVICE_ACCOUNT`, `META_APP_SECRET` (webhook HMAC), `META_WEBHOOK_VERIFY_TOKEN` (app-level GET verification), `SESSION_COOKIE_SECRET`, `CLAUDE_API_KEY` (M17/AI copy).
**Plain config per surface:** Next.js app — `NEXT_PUBLIC_FIREBASE_*`, `META_APP_ID`, Graph API version pin; webhook-svc — project/DB ids, event-collection name; Functions — region `asia-south1`, `MESSAGING_DRY_RUN`, `WHATSAPP_TEMPLATES_DRY_RUN`.
**Provisioned GCP resources** (each mapped to the phase creating it): Cloud Tasks queues (one per channel — created by channel onboarding via Admin API; naming `wa-send-{channelId}`; invoker SA with `cloudtasks.enqueuer` + OIDC token to call the send-worker) [P1]; Cloud Run `wa-webhook-svc` (min-instances 1) [P1]; Cloud Scheduler ×4 (`wa-due-scan` */5min, `wa-nightly-intel` per-org 02:30 local computed in code, `wa-ops-sweep` hourly, `wa-janitor` daily) [P1]; GCS backup bucket `whatsapp-db-exports` + daily export job [P0]; Firestore TTL policies (webhookEvents 30d, sendDecisions 400d) [P1]. **Deleted:** `AUTOMATION_CRON_SECRET` + the externally-pinged cron routes (retired by §2.5).

---

## 4. The messaging engine (spec)

### 4.1 Send pipeline (replaces all four current senders)

```
campaign.status → 'dispatching'                    (UI or scheduler sets it)
  └─ [Fn dispatcher, v2 Firestore trigger]
       pages audience query → for each contact:
         evaluateSend() pre-filter (consent/suppression/frequency/holdout — cheap denials never enqueue)
         BulkWriter create campaigns/{id}/recipients/{contactId} (status 'queued', gateDecision)
         enqueue Cloud Tasks named task `{campaignId}--{contactId}` (queue = channel's queue)
       set status 'sending', counts.queued
  └─ [send-worker: HTTP endpoint, Cloud Tasks HTTP target + OIDC auth (§2.4)]
       re-read campaign.status (cancel interlock — 1 read/send)
       evaluateSend() FULL re-run inside the frequency-reservation transaction (§2.6)
       resolve contact.language → template variant; per-recipient variables + offer code
       sendTemplateMessage() via meta-api.ts (later: MM Lite adapter for marketing, §2.8)
       success → recipient {status:'sent', wamid, billedCategory, estCostMinor}; lastMarketingDeliveredAt
       retryable error (130429/429/5xx) → 5xx to Cloud Tasks (backoff retries, attempt++ on re-enqueue)
       permanent error → recipient {status:'failed', errorCode}; release frequency slot; 200 to queue
```

**Journey sends bypass the dispatcher**: they fire per-contact from triggers, calling the shared `src/lib/messaging/sender.ts` directly with ctx `{journeyId, journeyRunId, stepId}`; run state lives on `journeyRuns`, stats in `journeyStats` — `campaigns` docs are broadcasts only (no 'journey_step' campaign type). Inbox 1:1 sends use the same sender. Idempotency: the recipient/run doc's `wamid` presence short-circuits re-sends on task retry after a success-then-crash.

### 4.2 Webhook pipeline

Dedicated **Cloud Run service `wa-webhook-svc`** (not the Next.js app: independent scaling, no framework in the ACK path, dashboard deploys can't drop webhooks). `min-instances: 1`, 512 MiB, 30s timeout, answers <1s. POST: verify `X-Hub-Signature-256` (keep `timingSafeEqual`, fail closed) → explode the payload into one `webhookEvents` doc per entry/change item (deterministic IDs per §3.3) → 200. **GET verification:** Meta's verification request carries only `hub.mode`/`hub.verify_token`/`hub.challenge` — no phone_number_id — and the callback URL + token are configured once per Meta App, so verification is a single constant-time compare against the app-level `META_WEBHOOK_VERIFY_TOKEN` secret (kills the current O(N)-decrypt-all-tenants scan; per-channel verify tokens were a wacrm-era mistake). Tenant resolution happens only on POST via `metadata.phone_number_id`.

**Event processor** (v2 `onDocumentCreated` on `webhookEvents`): route by field —
- `statuses[]` → rank-guarded merge onto message + recipient docs; **persist `errors[]`** (`errorCode`, title) — 131049 (per-user cap) marks recipient `capped`, bumps `contact.last131049At`, schedules one retry task at +24h (never same-day); 131050 (user opted out of marketing) → write `suppression` + `consentLog(opt_out, source:'meta_pref')`; 131026/131048 → permanent fail; increment campaign counter shards.
- `messages[]` → tenant-resolve by `phone_number_id` → contact upsert via `contactHash` exact key (port `src/lib/contacts/dedupe.ts` — the SQL suffix-LIKE prefilter has no Firestore equivalent and the deterministic ID replaces it; check `mergedInto` tombstones) → conversation update + `serviceWindowExpiresAt = now+24h` (+ CTWA `referral` → `ctwaWindowExpiresAt = now+72h`, store `ctwa_clid` on the contact for M16 ad attribution, consentLog artifact with ad metadata) → **STOP-keyword check first** (per-org-market list: `stop|unsubscribe|बंद|रोकें` + Tamil/Arabic for the org's markets → suppression + confirm) → **engagement UX**: if an automated reply will fire, call mark-read + typing-indicator, send after a 1.5–3s natural delay → keyword handlers (`balance`/localized → loyalty balance reply, free in-window) → keyword/flow/journey dispatch (flows keep priority; consumed messages suppress content triggers — preserve wacrm semantics; M17 concierge is the Phase-3 fallback handler) → broadcast-reply flagging.
- **Inbound call webhooks** (Business Calling API events): refresh `serviceWindowExpiresAt` — an inbound call opens a free window even unanswered (voice ops themselves rejected, §6.10).
- `message_template_status_update` / `_quality_update` → template doc, tracking `pauseCount` against Meta's ladder (pause #1 = 3h, #2 = 6h, #3 = DISABLED/terminal): Phase 1 = mark paused + ops alert; Phase 2+ = auto-rotate `variantGroup` siblings with auto-restore on unpause; DISABLED → permanent retirement from the group. New/unpaused templates may be **PACED ~7 days** — slow initial delivery is not a quality incident (§8.3 pre-flight notes it).
- **`user_preferences` field** (the real webhook field name — subscribe in App Dashboard at setup; payload `category:"marketing_messages"`, `value:"stop"|"resume"`): `stop` → `suppression` (reason `meta_pref_optout`) + `consentLog(opt_out, source:'meta_pref')`; `resume` → delete the `meta_pref_optout` suppression row only (never resurrect contacts suppressed for other reasons) + `consentLog(opt_in, source:'meta_pref')`.
- `business_capability_update` / quality webhooks → `channels` doc (`qualityRating`, `messagingTier`); YELLOW → alert + halve queue rate (`UpdateQueue`); RED → `campaignsPaused = true` (circuit breaker; §2.6 step 6 enforces — only `transactional` sends continue).

### 4.3 Free-window engineering (cost architecture, not a feature)

Every template ends in a quick-reply button (`Claim 🎁`, `Book a table`, `Show menu`) — a tap opens a free 24h service window and raises Meta engagement (which raises our per-user cap headroom). Post-visit feedback, loyalty confirmations, redemption instructions ride **free utility-in-window or service messages**. The composer/journey engine consults `conversation.serviceWindowExpiresAt`: window open → send free-form/utility (₹0); closed → template (paid) only if the gate allows. **"Show menu" answers with a catalog message, not an image** (Phase 2): sync a lightweight per-org catalog (menu categories, high-margin add-ons, membership SKUs) via the Business Management API and reply with single/multi-product messages — free in-window, browsable, cartable; offer templates deep-link to catalog sections. (Full order-to-POS ordering bot: explicitly deferred until the first delivery/QSR client — Donatello's is dine-in buffet.) Target: **>45% of all platform messages ride free windows in year 1; 60% stretch** (dashboard metric; §12's cost model uses the 45% floor — keep the two numbers in lockstep).

### 4.4 Meta error taxonomy (build into `MetaApiError`)

| Code | Meaning | Handling |
|---|---|---|
| 130429 | throughput (80 MPS) reached | retryable — 5xx to Cloud Tasks, backoff |
| 131049 | per-user marketing cap (ecosystem ~2/day ⚠) | soft-fail: mark `capped`, retry +24h once, prioritize engaged users next time; not charged |
| 131050 | user opted out via Meta prefs | suppression + consent log; never retry |
| 131056 | pair rate limit (too many to same user) | retry with long backoff |
| 131026 | undeliverable (not on WhatsApp / blocked) | permanent fail; after 2 occurrences mark contact `unreachable` |
| 131048 | spam-rate limit on number | pause campaigns, alert ops — quality emergency |
| 131037 | display name not approved | block sends at channel level, surface in onboarding UI |
| 132015 | template paused (3h/6h ladder) | Phase 1: halt + alert; Phase 2+: rotate variant, auto-restore on unpause |
| 132016 | template DISABLED (3rd strike — terminal) | retire template, remove from variantGroup, ops alert |
| 100/190 | auth/token invalid | channel `status:'token_error'`, ops alert, halt queue |

### 4.5 Broadcast throughput & tiers

Respect `channels.messagingTier`: dispatcher chunks audience so a day's unique business-initiated recipients stay under the **portfolio-level** tier. Current ladder (post-Oct-2025): new unverified portfolio **250/day** → **2,000** via any ONE of {business verification, partner verification, 2,000 delivered high-quality template messages outside CS windows within 30 days} → auto-scaling **10,000 → 100,000 → unlimited** (re-evaluated every 6h; upgrade needs ~≥50% utilization over 7 days at stable quality). Meta has announced removal of the 2K/10K mid-tiers (verified businesses go straight to 100K/day), rollout Q1–Q2 2026 — **likely already live at build time; confirm at Phase 0 (I-3)**; if live, chunking needs only two regimes: 250 (new unverified portfolio) and 100K+. **Bridge clients inherit the verified agency portfolio's limit on day 1** (limits are portfolio-shared; a number added to a portfolio inherits its current limit) — the 250 cap bites only future own-portfolio Embedded Signup clients before they verify. The "drip 250–300/day" mode remains a canned campaign feature — but as a **quality warm-up tactic for cold audiences** (per-number quality and per-user caps still apply), not a Meta hard limit.

### 4.6 API route inventory (server surface — auth model per route)

| Route | Auth | Phase | Notes |
|---|---|---|---|
| `POST /webhook` + `GET /webhook` (wa-webhook-svc, Cloud Run) | Meta HMAC / verify-token | 1 | §4.2 |
| `POST /tasks/send` (send-worker) | Cloud Tasks OIDC SA | 1 | §4.1 |
| `POST /api/campaigns` · `POST /api/campaigns/[id]/(launch\|pause\|cancel)` · `GET /api/campaigns/[id]/preflight` | session + role agent+ | 1–2 | preflight returns audience count, slot-blocked count, est. cost, tier headroom |
| `GET/POST /api/segments` | session agent+ | 2 | filter grammar §3.2 |
| `POST /api/ingest/petpooja` | session agent+ (agency) | 1 | multipart; Phase 2 adds mailbox auto-ingest |
| `POST /api/redeem/validate` · `POST /api/redeem/commit` | staff PIN → short-lived signed cookie scoped to outletId (staff have no Firebase accounts) | 1 | §6.2 |
| `GET/POST /api/qr` + `GET /api/qr/[id]/kit.pdf` | session agent+ | 1 | §6.1 |
| `POST /api/contacts/merge` · `POST /api/contacts/[id]/erase` | session admin+ / agencyRole | 1 | §3.2, §8.1 |
| `GET /n/[orgId]` (privacy notice) · QR landing | public | 1 | §8.1 |
| `GET/POST /api/journeys` + toggle | session admin+ | 1–2 | |
| `GET/POST /api/partnerships/*` (propose/accept/report) | session owner/admin | 5 | §7 |
| `/api/agency/*` (fleet board, org CRUD, billing, reports) | `agencyRole` claim | 3 | |
| `/api/account/*`, `/api/invitations/*`, `/api/v1/*` (public API), `/api/whatsapp/templates/*` | as today, re-auth'd via `getOrgContext()` | 0–1 | keep |
| **Retired**: `/api/whatsapp/broadcast` (dispatcher replaces), `/api/automations/cron`, `/api/flows/cron` (scheduler replaces), `/api/whatsapp/send` → thin wrapper over shared sender for inbox 1:1 | — | 1 | disposition of every legacy route decided here |

---

## 5. Marketing intelligence layer (spec)

### 5.1 Nightly `recomputeCustomerMetrics` (Cloud Function, per org, ~02:30 local)

Reads `fnbOrders` + `fnbVisits` + `consentLog` + message engagement; writes `customerMetrics`. Core algorithm (from the retention-science digest — visit-based, per-customer cadence):

```
median_gap = median(inter-visit gaps)          # needs ≥3 visits; else cohort median for the outlet
lapse_ratio = days_since_last_engagement / max(median_gap, cohort_median_gap)
stage:  visits==0 → lead | visits==1 → new | visits 2–3 → promising
        visits≥4 & ratio<1.5 → active   | 1.5–2 → slipping | 2–3 → at_risk | >3 → lapsed
        (lapsed beyond outlet_profile.lapse_days.lost → lost)
rfm: r/f/m quintiles within org when n≥rfmThresholds.min_n_for_quintile, else fixed bands
     (buffet: F carries the signal — M separates group-bookers)
write previousStage + stageChangedAt on change  →  the transition event stream
```

**Stage transitions are the trigger engine** (Punchh/Paytronix pattern): journeys subscribe to `lifecycle_transition` events (e.g. `active→slipping` fires the nudge, `at_risk` entry fires winback tier 1). The "get to visit 4" doctrine (return rate ~95% after visit 4 ⚠) makes `new→promising→active` the highest-priority journey lane.

### 5.2 Journey engine (evolves `automations` + `flows`, not a third system)

Decision: **extend the automations engine into the journey engine** (its steps-tree, pending-queue, and validation are 70% there) and keep Flows as the *conversational* layer (inbound bot sessions). Additions to automations (exact gaps found in the codebase map):

- **New triggers** (the dead `time_based`/`tag_added` dispatchers get built): `lifecycle_transition {from?, to}`, `event {type: qr_scan|qr_optin (consent-confirmed join, §6.1)|first_order|feedback_left|redemption|referral_joined}`, `date_annual {field: dob|anniversary, daysBefore: 7}`, `schedule {cron-ish, timezone}` — all dispatched by the intelligence plane / scheduler, not the webhook.
- **New step types**: `send_template` with offer attachment (exists as engine step; gains gate + offer codes), `wait {until: duration|next_daypart|optimal_send_time}` (pending queue → Cloud Tasks), `ab_split {variants: [{weight, branch}]}` (deterministic hash on runId), `issue_offer_code`, `issue_loyalty_credit`, `notify_staff` (owner WhatsApp alert), `end_if {condition}` (e.g. "visited since trigger" — the essential winback exit check).
- **Per-contact dedupe**: `once per contact per journey per N days` (new `journeyRuns` uniqueness guard) — the current engine re-fires on every trigger.
- **Reliability**: pending rows get `leaseUntil` + retry count (the current `running` orphan bug); execution moves off the webhook request path onto task-queue invocations.
- Flows gain `send_template` and timed-`wait` nodes + a `startFlowRunForContact()` API (the `manual` trigger's missing half) so journeys can hand a contact into a conversational flow.

**The five default journeys, on by default for every org (the "AutoPilot" appliance):**

| Journey | Trigger | Sequence (all gate-checked) |
|---|---|---|
| J1 Welcome → visit 2 | `event:first_order` or `event:qr_optin` | T+2h thank-you (free window) **+ language quick-reply (हिंदी/English → contact.language) + partner-offers ask ("Want offers from our neighbourhood partners too?" → consentLog `partner_offers` on tap — must run from Phase 1 or M13 launches with zero eligible audience)** → T+7d "come back" template + small add-on offer → T+21d endowed-progress reminder ("you already have ₹50 credit") |
| J2 Winback ladder | `lifecycle_transition → at_risk` / `→ lapsed` | tier 1: nudge, no offer (slipping) → tier 2: free high-margin add-on (at_risk) → tier 3: richer add-on + daypart hook (lapsed); `end_if visited`; escalate offer value with absence (Paytronix) |
| J3 Birthday/anniversary | `date_annual, daysBefore 7` (slot reserved at journeyDue creation — §2.6.4) | "birthday guest eats free with 4+ paid covers" (`conditions.minPaidCovers: 4`) + T-1d reminder |
| J4 Post-visit feedback | **real-time events only for same-day asks** (`qr_optin`, `redemption`, staff-logged visit); CSV-derived orders fire J4 only when imported ≤24h after billDate (else skip the ask, still update metrics — >48h asks cut response ~40% and read as spam) | rating buttons 1–5 → **the Google review deep link goes to ALL raters identically** (no gating); detractors (≤3) *additionally* get `notify_staff` + a make-good voucher **in a separate resolution thread that never mentions or links the review** (compensating at the review moment reads as gating-adjacent) |
| J5 Expiry salvage | loyalty credit `expiresAt−7d` (janitor cron) | "your ₹120 cashback expires Sunday" — breakage → visit trigger (+ M18 wallet-pass update, second free channel) |

**Trigger-source doctrine:** journeys that promise same-day timing may only subscribe to real-time events; POS-CSV events are batch-lagged by definition. The **CSV import cadence is an ops SLA: 2×/week minimum, daily during active campaigns** — tracked in the agency-console ops queue with a missed-import alert (§6.2, §12.1).

### 5.3 Holdout & ROI (the honest-attribution machine)

- `holdoutBucket` frozen per contact; default holdout **15–20% for orgs under ~5k contacts** (0.15 default in `orgProfiles`), 10% above. Measured plays exclude bucket < pct×100 at the gate, logging holdout membership.
- **The headline metric is PROGRAM-level pooled incrementality, not per-campaign lift.** Because the holdout bucket is frozen and shared, holdout members receive *no marketing ever* — each campaign's lift-vs-holdout measures "campaign + program halo," so summing per-campaign `incrementalRevenueMinor` double-counts. And per-blast samples are noise at outlet scale (900/100 split: SE of lift ≈ 2.4pp — a 3pp lift is z≈1.3). Therefore: `campaignRoi/{campaignId}` reports **redemption counts + redeemed revenue, explicitly labeled non-incremental**; the honest number is the monthly + cumulative **treated-ever vs holdout comparison with a confidence interval**, computed by the nightly `rollupProgramIncrementality` per org — and month-1 client reports show redemptions only, with incrementality earning its place from month 2–3 as the CI tightens.
- **Symmetric detection (bias kill):** lift compares only **phone-matched (or phone+time) conversions in BOTH arms** — holdout members never receive codes, so counting code-matched conversions on the treated side inflates lift by construction. Code matches are used solely for redemption reporting and offer-COGS accounting. The bill-phone-capture rate (from `posImports`) is surfaced as a data-quality caveat on every ROI report.
- `incrementalContribution = liftAbs × N × avgCheck × contributionMargin − offerCogs − messageCost` — contribution, not revenue (§12).
- Attribution resolution order (for redemption reporting): `code` (Discount Reason / redemption event) > `phone` (bill phone = messaged contact within `attributionWindows`) > `time_window` (probabilistic, labeled). View-through beyond that is *not claimed* — "verified redeemed revenue" is the per-campaign headline; pooled incremental contribution is the program headline.

### 5.4 The offer object & margin guardrails

Every campaign/journey offer is a typed object: `{kind: 'free_item'|'addon_bundle'|'daypart_price_tier'|'cashback_credit'|'plate_discount_pct', outletId (REQUIRED — margin resolution, §2.6), itemCategory, valueMinor, cogsMinor, depthBps, conditions {minPaidCovers?, validDayparts?, expiresAt}}`. Validation at creation: `plate_discount_pct` requires `depthBps ≤ marginBps − minRetainedMarginBps` (Donatello's: ≤500bps ⇒ effectively banned — the UI shows *why* and proposes compliant alternatives: free dessert ₹30 COGS / weekday-lunch price tier / mocktail attach); a `free_item` of **plate value** requires `conditions.minPaidCovers ≥ 1` (the birthday play is economically sound *only* because the free plate pulls paid covers — the redeem surface enforces it at validation). The doctrine has two halves, both structural: **never discount the plate** (this check) and **never discount the already-coming** (§2.6 step 9). A **sales differentiator** — Reelo has caps but no margin model.

### 5.5 v2 intelligence (deferred, thresholds named)

BG/NBD `p_alive` scoring — only after an org crosses 500 customers with 2+ visits (batch Cloud Function; expose as sort key, never a gate). Per-contact send-time optimization — after 90 days of engagement timestamps (until then: 60–90 min pre-meal defaults; India lunch ~11:30–12:15, dinner ~17:30–19:00, A/B-tuned per outlet). AI campaign copy (Claude API, `claude-sonnet-5` for copy: cost-effective for short template drafts) — Phase 3, with human approval gate in the wizard; templates still go through Meta review.

---

## 6. Module specs (capture, POS, loyalty, feedback, referrals, gamification)

### 6.1 M1 Capture — Smart QR system

`qrCodes/{id}`: `orgId, outletId, name ('Table 12'|'Bill sticker'|'Staff: Ramesh'), staffId?, placement, reward (offer object), audienceRule 'new_only'|'all', expiresAt?, scans, capturedContacts, landingConfig`. Rendered as `wa.me/{channelPhone}?text={prefilled}` where prefilled embeds a short QR token (`Hi! Claim my dessert 🎁 [Q7K3]`).

**Consent is split from the reward (the QR scan alone is NOT consent):** a prefilled "claim my dessert" message is an affirmative action to claim a dessert — it fails DPDP's specific/informed standard and Meta's named-business opt-in standard for *ongoing marketing*, and conditioning the reward on marketing consent strains "free/unconditional". Flow: inbound QR message → contact upsert (`source:'qr_table'`, `sourceStaffId`, `consent.state:'pending'`) → reply **inside the free 24h service window** with the reward + notice link (`/n/{orgId}`) + an explicit quick-reply button *"Yes, send me offers from Donatello's"* → **only the button tap** writes `consentLog opt_in` (artifact = the button-reply wamid) and flips `consent.state:'opted_in'` → J1 enrollment (which adds the language + partner-offers asks). Pending contacts still get service-window replies; they never get marketing templates.

Per-QR analytics = Reelo parity; staff-attributed QRs power the capture-rate leaderboard (staff incentive is the #1 capture lever; instrument capture AND consent-conversion rates from week 1). Physical kit: table tents, bill stickers, aggregator-bag stickers (captures the whole table, not just the payer). **CTWA ingest** stores the full `referral` metadata (`ctwa_clid`, ad id, headline) on contact + `fnbVisits(ctwa_lead)` — feeding the M16 acquisition report (per-QR, per-ad, per-staff capture → downstream attributed revenue) and the Conversions-API emitter (§6.11).

### 6.2 M3 Petpooja CSV ingestion (server-side, replaces nothing — new)

New route `POST /api/ingest/petpooja` (multipart upload from the ops console); **Phase 2 promotes auto-ingest** (dedicated mailbox or Drive folder per outlet, auto-parsed, exceptions-only ops queue) — manual upload does not survive 10 outlets (§12.1). Cadence SLA: **2×/week minimum, daily during active campaigns**; the export is performed by the owner's staff on a written runbook (agency remote-login fallback), and a missed-import alert fires in the agency console. Parser requirements (from real-world export parsing — build all of these, they are observed, not hypothetical): decode `utf-8-sig`; accept `.csv`, `.xlsx`, and `.xls`-that-is-actually-HTML; scan first ~35 rows for the header row; case-insensitive fuzzy header matching; strip `₹`, mojibake `Γé╣`, and comma separators from numerics; collapse line-item rows to one bill keyed on Bill/Invoice No (bill-level fields repeat per line — take MAX, never SUM); drop `Cancelled`/`Complimentary` statuses (but count Complimentary line items as redemption evidence); normalize phone to E.164. **Idempotency key: `sha256(outletId + billDate + billNo)`** (bill numbers reset; date disambiguates). Two source reports: *Item Report With Customer/Order Details* (has Customer Phone/Name, Order Type, Covers) and *Dynamic Report* per-bill CSV configured to include **`Discount Reason`** — our attribution anchor. POS-backfilled contacts are `consent.state:'pending'` — **a phone on a bill is not consent**, and note the harder truth (§8.1): even the "Reply YES for offers" conversion template is itself a business-initiated template to a never-opted-in number — a Meta-policy gray zone and quality hazard. Primary path = capture opt-in **at source** (bill QR + cashier ask). If the conversion template is used, it is a **documented risk decision**: small daily caps (≤50/day), neutral utility wording, block-rate monitoring with auto-halt. Import run report → `posImports` (including bill-phone-capture rate — the §5.3 data-quality caveat).

**Redemption loop (no Petpooja API needed):** offer code sent on WhatsApp → staff opens the **redeem surface** (mobile web page `/redeem` on the dashboard, PIN-gated per staff) → enters code or customer phone → server validates (exists, unexpired, unredeemed, caps, min-covers) → shows instruction card: *"Apply: 1 free garlic bread. Enter Discount Reason: `DON-K7F3Q2`"* → cashier keys it into Petpooja as a custom discount/comp with the code as reason text → next CSV import reconciles `Discount Reason ≈ code` → `billMatchStatus:'exact'`. Match confidence tiers: reason-text = exact; phone = high; amount+time (±45 min) = probable. Named investigation I-2 (§15) covers the Petpooja marketplace partnership for a real-time feed.

### 6.3 M7 Loyalty (brand-scoped, margin-guarded)

Mode per brand: **cashback** (default — UPI-era India psychology: instant, tangible; Reelo's model) or **visit-stamps** (better for pure-buffet cadence; Donatello's choice, owner-decision O-3). Mechanics: auto-enroll at first captured order/consented QR join; **welcome credit on join with a stated reason** (endowed progress: 34% vs 19% completion in the canonical study); earn on `netAmountMinor` excluding `excludedPaymentTypes` (Zomato/Swiggy bills earn nothing — Reelo's knob, keep it); instant WhatsApp confirmation (free window); expiry 45 days with J5 salvage at −7; redemption caps (per-day, % of bill) + min spend; **rewards are add-ons/experiences from the margin-guarded catalog; plate-value rewards only with `minPaidCovers`** (§5.4). Redemption: staff redeem surface (§6.2) + customer-OTP hardening optional (Reelo's anti-fraud primitive). First reward ≤3 visits away (>10-visit programs see ~50% lower engagement ⚠).

**Self-service balance:** inbound keyword `balance`/`points` (+ localized variants) replies with the `loyaltyBalances` doc — free in-window, and every check is an engagement signal. No web page needed; WhatsApp-native is on-brand. **M18 Google Wallet pass (Phase 4):** issue a loyalty pass via the Google Wallet API save-link inside the welcome message; pass object updates on every `loyaltyBalances` write; enable **Nearby Passes geofence notification** on the outlet's lat/lng — a ₹0, template-cap-free "you're near Donatello's with ₹120 credit" lock-screen nudge WhatsApp itself cannot deliver, and a second free channel for J5. Apple Wallet: rejected for now (marginal iPhone share in this segment).

### 6.4 M8 Feedback → reviews (compliant by design)

J4 sends same-day from real-time events only (§5.2; BrightLocal: 48% expect the ask by next day; >48h cuts response ~40% ⚠). Interactive 1–5 buttons → `feedback` doc. **Everyone** gets the Google review deep link (review *gating* violates Google policy + FTC-equivalent risk — Reelo gates; we don't, and we say so in sales). Detractors (≤3) additionally: `notify_staff` to owner's WhatsApp within seconds (include table/bill if known) + make-good voucher **in a separate resolution thread, decoupled from the review ask** (§5.2). **Review data path (named):** v1 = daily **Google Places API** poll of rating + review count per `outlets.googlePlaceId` → `reviewSnapshots/{outletId}_{date}` (janitor cron; no client OAuth needed — sufficient for velocity/average trends in the client report); v2 = Google Business Profile OAuth in the onboarding wizard for review text + reply-SLA tracking. Dashboard: rating trend, review velocity, response-SLA tracker (+1 star ≈ 5–9% revenue for independents — headline metric).

### 6.5 M10 Referrals

Per-contact code + `wa.me` share deep link with prefilled message. Two-sided: invitee gets a first-visit add-on offer; referrer gets loyalty credit **only after the invitee's first *paid* bill is matched in POS data** (fraud gate: new phone + bill match), bonus on invitee visit 2. Expect ~2–3% participation ⚠ — a compounding channel, not a launch spike.

### 6.6 M11 Gamification (margin-safe chance mechanics)

(a) **Capture**: table-tent QR "Spin for a treat" — spin-the-wheel web view (post-opt-in), prizes weighted toward high-margin/low-COGS items, every spin wins something small (a loss = wasted contact). Web-popup benchmark ~9% vs ~3.5% forms ⚠; in-venue intent should beat it. (b) **Retention**: post-visit scratch-card reveal for the *next-visit* reward (variable rewards stretch a fixed budget). (c) **Streaks/challenges targeting dead dayparts**: "3 weekday lunches this month → free buffet upgrade" — fills sunk capacity, mirrors Chipotle's visit-3-in-90-days play. All rewards are offer objects → margin guardrails apply.

### 6.7 M12 Prepaid membership (Phase 4; manual-ops pilot possible in Phase 2 if I-4 clears early)

"Pay ₹5,000 → ₹6,500 buffet credit" — upfront cash + lock-in, and the strongest possible revenue proof for the Phase-1 gate story. Payment: WhatsApp `order_details` with Razorpay/PayU UPI (works in India today; ignore consumer WhatsApp Pay). Redemption draws down a wallet in `loyaltyLedger`. Staff QR leaderboard for selling memberships (Reelo's clever offline loop). **Competitive note (corrected):** Reelo shipped its Membership module in ~Sept 2025 and has public case studies — verify their current take-rate before using any "unlike Reelo" line in decks; our differentiation is flat-fee bundling into the retainer. **Two structural invariants (RBI PPI Master Directions — these keep M12 authorization-free as a closed-system PPI):** (1) prepaid credit is issued by and redeemable at **one brand only** — never cross-brand, structurally excluded from §7 partnership offers; (2) membership payments settle **directly to the restaurant's account** (Razorpay Route/direct merchant) — Biteaze never holds customer float (the 2026 draft PPI norms explicitly deny closed-PPI status to platforms). I-4 keeps the GST-on-voucher (time-of-supply, face-value vs paid-value) question.

### 6.8 M14 WhatsApp Flows

Static (navigate) Flows first — no backend endpoint needed: birthday-club signup (name+DOB), feedback form (structured dimensions), table-booking request (party size, slot). Completion benchmarks 55–70% vs 8–15% web forms ⚠, zero incremental Meta cost inside windows. Dynamic (data_exchange, RSA-keyed endpoint) Flows deferred to Phase 4 (live slot availability).

### 6.9 Zomato opt-in ingest (opportunistic, Phase 3)

Zomato's pilot shares customer phone (number only) post-order with 30–50% opt-in ⚠. Build: import surface → contacts with `source:'zomato_optin'`, `consent.state:'pending'` → conversion journey under the same §6.2 risk-decision constraints (capped, monitored) — **and require Zomato's opt-in artifact/wording first** (what exactly did the customer consent to? folded into I-5's stop condition) before any template goes out. Also the best "own your customer, stop renting from aggregators" sales narrative (15–30% commissions).

### 6.10 Considered and rejected (recorded so they stay rejected)

- **WhatsApp Groups/Communities for customer marketing** — no consent ledger, no suppression path, no `evaluateSend()` gate, spam-report blast radius onto the shared number's quality rating, Business Solution Terms gray zone. Rejected outright.
- **Address messages** — irrelevant for dine-in; revisit with the first delivery-first client (pairs with catalog/MPM ordering).
- **Voice ops (Business Calling API)** — adds operator load with no measured lift path; rejected for operations. Exception kept: inbound-call webhooks refresh the free service window (§4.2). Revisit on first client demand.
- **WhatsApp Channels API integration** — no official Business Platform API exists (gray-market clients only). Kept as a **manual ops playbook item** (§10): create the client's Channel from the owner's Business App, agency posts 2–3×/week, every QR landing + template footer links "Follow our Channel" — a ₹0 organic surface for festival menus and drops that would otherwise burn capped ₹0.86 templates. (Donatello's fresh-SIM API number can't run a Channel — use the owner's existing consumer-facing number's app.)
- **Apple Wallet passes** — marginal iPhone share in this segment; Google Wallet only (M18).
- **Reelo-style free self-serve tier** — recorded in §1.1.

### 6.11 M16 Managed CTWA acquisition (Phase 3 — the missing revenue line)

Restaurants already pay >35% effective aggregator take; the agency running ₹5–15k/mo Meta CTWA budgets is the natural acquisition companion to the retention engine — **and our POS-verified attribution is the moat**: almost no competitor can feed *offline redemption truth* back into ad optimization. Build: (a) `ctwa_clid` captured from webhook referral (§6.1); (b) a **Conversions API emitter** Cloud Function firing purchase/redemption events (`ctwa_clid`, `action_source='business_messaging'`) from the nightly attribution resolver — without this, Meta's Advantage+ learning penalizes delivery and CTWA is an attribution black hole; (c) a "CTWA welcome" journey exploiting the full 72h free window; (d) acquisition-sources report (per-ad/per-QR/per-staff → downstream revenue). Priced +₹3–5k/outlet/mo ad-management fee + ad spend pass-through. Ads run from the **client's own ad account** (runbook item).

---

## 7. M13 Cross-brand partnership module (the differentiator — full spec)

**Design doctrine (from coalition-loyalty history):** every shared-currency coalition studied (Payback/Zillion, Plenti, Air Miles, Flybuys NZ) collapsed on asymmetric value flows, central-ledger liabilities, and anchor exits. **We do not build a shared points currency.** We build **pairwise reciprocal offer exchange**: no central ledger, no cross-brand points, no floating liability. Hyper-local coalitions that survive (mall programs like NexusONE) share our shape: one operator, geographic coherence, zero POS dependency.

**Compliance doctrine (DPDP + WhatsApp Business Solution Terms — both force the same design):** customer lists never move between brands. Brand A sends brand B's offer **from A's own WABA to A's own consented list**, as A's own co-branded campaign ("Our friends at Kanchi Silks…"). A generic "local deals" WABA sending for many merchants violates Business Solution Terms — never build it.

- **Consent purpose `partner_offers` is collected from Phase 1** (J1 quick-reply ask, QR landing line, birthday-club Flow checkbox — §5.2/§6.1), because it can only be collected going forward: starting capture at Phase 5 would launch the flagship module with a near-zero eligible audience. A one-time backfill ask to existing opted-in contacts runs before Phase 5 goes live, and the partner marketplace UI shows each org's **eligible-audience count**.
- **Redemption is a service interaction, not consent** (same defect-class as the QR fix in §6.1): the redemption inbound creates B's contact as `consent.state:'pending'`, validates the code, and the confirmation (free window) carries B's notice link + an explicit opt-in button ("Get offers from Kanchi Silks?"). Only the button tap writes B's `consentLog opt_in`. The **new-to-brand metric counts all redemptions**; B's remarketing funnel gets only the opted-in subset.
- Contacts without `partner_offers` are excluded from partner sends by the gate (§2.6 step 2).

**Objects:**

```
partnershipProposals/{id}: {fromOrgId, toOrgId, message, proposedTerms, status}
partnerships/{id}: {
  orgIds: [a, b], status: 'active'|'paused'|'ended',
  terms: {
    aSends: offerSpecFromB, bSends: offerSpecFromA,      // each an offer object (§5.4)
    sendCaps: {perOrgPerMonth}, reciprocityRatio,          // value-balanced, not count-balanced
    redemptionCaps: {perCustomer: 1, perCampaign, perDay},
    validityWindow, blackoutDays, funding: 'self-funded'   // v1: no money moves
  },
  acceptedBy: {a: {uid, at}, b: {uid, at}},               // two-sided e-accept before any send
  reciprocityLedger: {a: {sent, redeemed, newCustomers}, b: {...}}
}
```

**Partner discovery — "the platform is the clean room":** both merchants are tenants, so overlap analysis needs no third party. A platform function computes peppered-hash phone intersection across two orgs' contacts and returns **aggregates only** — with two hard invariants asserted in code, not prose: k-anonymity suppression (overlap shown as "<50" below k=50) and aggregate-only output (no individual ever crosses). Hashed phones remain personal data, so the matchmaking analytics purpose is covered by naming **"aggregate partner-matchmaking analytics (no individual data shared)"** as an enumerated purpose in the standard org notice template from **Phase 1** (§8.1) — all contacts are then covered before Phase 5 ever runs the function. UI: partner marketplace cards (distance, category complementarity, audience-size band, overlap %, eligible partner-offers audience) → propose → counterparty reviews creative + caps → both e-accept → sends unlock.

**Execution:** partner campaigns are ordinary campaigns (same gate, same holdout option) with `partnershipId`; codes are single-use, ≤15 chars (WhatsApp copy-code button limit), partner-prefixed (`DON-`/`KAN-`); template = Meta **coupon-code template** or **limited-time-offer template** (countdown in-chat), image header = co-branded creative. **Template framing:** written as A's own recommendation ("Our friends at…" — A's brand primary, redemption instructions at B), never B's ad verbatim — this keeps A inside "messaging on its own behalf" under Business Solution Terms AND survives Meta template review, which can reject third-party-brand promotion (keep a variant-wording queue for rejections). Per-campaign creative sign-off by **both** orgs extends `acceptedBy` — the logged evidence that A runs the campaign as its own. Redemption at the partner venue via the same staff redeem surface — fraud stack (single-use lock, caps, staff PIN, velocity alerts, audit log) shared with M7/M9. **Prepaid/wallet credit is never redeemable cross-brand** (PPI invariant, §6.7).

**Measurement & balance:** headline = **new-to-brand redemptions** (redeeming phone ∉ B's contact set snapshotted at send) + 30/60/90-day repeat rate of acquired customers — the renewal-decision report. Monthly reciprocity report; imbalance (A drove 40, B drove 8) → platform throttles the over-benefiting side's next send or suggests offer-value rebalance. v1 settlement: **no money moves** — each venue funds the giveaway it serves (its CAC), and A's send cost is A's contribution to the exchange (what the reciprocity ledger balances). **Honest CPA math:** partner offers to a cold-ish audience convert *below* own-brand campaigns — plan on **1–3% redemption** (not 5–15%); at ₹1.018/msg GST-inclusive and ~70% new-to-brand share, B's effective CPA per new customer ≈ **₹40–170 + offer COGS** — still well under the ₹75–150+ aggregator commission on a *single* order, and the acquired relationship is owned, not rented. v2 (deferred): per-verified-new-customer bounty netted monthly, platform takes a cut (Cardlytics precedent).

**Cold-start (a real mini-plan, not a sentence):** the agency *is* the network — we onboard complementary local merchants (salon, boutique, bookstore near each F&B client) at a **partner-lite tier** (capture + partner module only, no POS). Hard problems addressed: (1) **eligibility filter — recruit only merchants already active on the WhatsApp Business App** and onboard via Coexistence (keeps their app + history) so we never fight the from-zero WABA verification battle with a micro-merchant; (2) **capture ramp before exchange** — a partner-lite merchant needs its own consented list to reciprocate: recruiting starts at **Phase 4 start** so the ramp (target ≥300 consented contacts) completes before Phase 5 build finishes; (3) **pricing** (owner item O-9): free for 90 days, then ₹1,500–2,500/mo. **Kill/validate gate:** if <3 partner-lite merchants are signed and capturing within 6 weeks of recruiting start, defer M13 and reallocate the Phase 5 build weeks. Cross-vertical is deliberate: no cannibalization between a sari shop and a buffet.

---

## 8. Compliance & security

### 8.1 DPDP Act 2023 posture (Rules notified **13 Nov 2025**, G.S.R. 846(E); consent-manager provisions 13 Nov 2026; substantive obligations enforceable **13 May 2027** — re-verify at each phase gate, MeitY can alter timelines)

We build DPDP-shaped **now** — early compliance is a sales moat, and the §5(2) transition provision covers *consented* pre-Act contacts with a one-time notice. **Scope correction (do not overstate the safe harbor):** §5(2) applies only to data collected **with consent** before commencement — it does NOT legitimize never-consented POS/Zomato numbers; those follow the §6.2 capture-at-source path. Roles: each brand = **Data Fiduciary**; Biteaze = **Data Processor** under written DPA (template in the MSA; lawyer review = owner item O-6). The platform implements:

1. **Consent ledger** (`consentLog`) — timestamp, source, purpose granularity (marketing / partner_offers / **aggregate partner-matchmaking analytics** — enumerated in the notice from Phase 1, §7), exact notice text + version, artifact. Append-only, 400-day+ retention.
2. **Notice** — standalone plain-language privacy notice page per org (`/n/{orgId}`, linked from QR landing + templates), English + Hindi at minimum (users may demand any Eighth-Schedule language — template system, not hardcoded copy).
3. **Withdrawal as easy as consent** — STOP keyword (multi-language per org market), Meta `user_preferences` webhook, one-tap opt-out button in every marketing template footer where layout allows.
4. **Erasure job** — on request/withdrawal: contact doc PII fields scrubbed; the peppered-HMAC doc IDs (§3.2) mean no plaintext identifier survives in any key; suppression tombstone keeps only the HMAC (retention defensible as necessary to honor the opt-out); messages content-scrubbed; consentLog survives (audit). ≤90-day grievance SLA tracker via `grievances/{id}` with due-date alerting.
5. **Data-principal rights beyond erasure**: **access** (DSAR job compiling per-contact summary — profile, consent history, message categories, loyalty ledger — delivered via WhatsApp/PDF inside the 90-day SLA) and **correction** (profile edit on request, logged). **Per-org data export** for client offboarding (contacts + consentLog + fnbOrders + loyaltyLedger as JSON/CSV to a signed GCS URL, agency console) — implements the O-6 data-export clause.
6. **Breach runbook — two tracks** (DPDP Rule 7): (a) intimation to the Data Protection Board without delay + detailed report within 72h (facts, cause, mitigation, responsible parties, recurrence prevention); (b) **notification to each affected data principal without delay** — plain-language description, likely impact, protective steps, contact point — deliverable via the WhatsApp service channel we already own, with template pre-drafted.
7. **Legacy-notice blast** — canned utility template for *consented* imported lists ("we hold your number for X; reply STOP to withdraw"). Never-consented lists (POS backfill, Zomato) take the §6.2 risk-gated conversion path instead.
8. **Children:** DPDP §9(3) absolutely prohibits targeted advertising at minors — the gate's minor check (§2.6 step 3) plus: birthday-club Flow declines and does not store DOBs indicating <18 (avoids processing a child's data without verifiable parental consent). Best-effort posture (DOB-with-year is the only signal), documented as such.

WhatsApp needs **no DLT/TRAI registration** (TCCCPR covers SMS/voice only). If SMS fallback ever ships: DLT headers, 10:00–21:00 window — separate project, not planned.

### 8.2 Application security (hardening the fork)

- **AuthN/Z:** Firebase Auth + session cookie (EazePOS pattern, replatform §5); every route handler resolves `{uid → memberships → orgId, role}` via a single `getOrgContext()` (replaces `getCurrentAccount()`); public API keeps scoped keys (`requireApiKey`), rate-limited via Firestore counter (in-memory limiter dies on Functions).
- **Webhook:** HMAC verify fail-closed (keep), + replay tolerance via deterministic event IDs.
- **SSRF:** `send_webhook` automation step gets an egress allowlist (deny RFC-1918/metadata IPs, protocol+DNS pinning) — it currently validates protocol only.
- **Secrets:** Secret Manager (§2.9); no secrets in `.env` on deployed surfaces; service-account key rotation quarterly.
- **Rules:** default-deny; client reads only for inbox/dashboard projections; `firebase-security-rules-auditor` pass + emulator rules tests in CI before every rules deploy; `firebase.json` DB pin protects EazePOS (never remove).
- **Audit:** `auditLogs/{id}` for privileged actions (member changes, key creation, campaign launch, partnership acceptance, erasure) — 1-year retention (DPDP processing-log requirement).
- **PII minimization:** flow-run events already store `text_length` not text (keep); media proxy URLs authenticated; no customer PII in logs.
- **Backups:** daily Firestore export of the `whatsapp` DB to a GCS bucket (30-day retention) — scheduled export job (it's a new DB; EazePOS's backup does not cover it).

### 8.3 Quality-rating protection (the business's real rate limit)

Dashboard surfaces per-channel Green/Yellow/Red + block-rate trend. Automatic behaviors: YELLOW → halve queue dispatch rate (Cloud Tasks `UpdateQueue`) + ops alert; RED → `campaignsPaused` — **exactly these continue:** utility/service messages, redemption confirmations, the J4 feedback ask, i.e. sends flagged `transactional: true`; **all marketing-category sends stop regardless of journey priority**. Template PAUSED → §4.2 ladder handling. Pre-flight on every campaign: audience engagement mix (warn if >40% of audience hasn't engaged in 90 days — the classic quality-killer; recommend drip mode), template quality score + **pacing note** (new/unpaused templates may be PACED ~7 days — slow delivery ≠ quality incident), day's remaining tier headroom, slot-blocked recipient count, language-variant coverage for the audience.

---

## 9. UI/UX plan

**Process:** per the design-stack contract, run `/impeccable init` + `document` to create root `PRODUCT.md` + `DESIGN.md` before Phase 2 UI work; product surfaces (dashboards, wizards, consoles) use restrained CSS/Motion (no GSAP); WCAG 2.1 AA verified pairings; Biteaze brand accent = **one new `html[data-theme="biteaze"]` block + one `THEMES` entry** (the theming system was built for exactly this) + sweep the ~12 files with hard-coded palette colors (broadcast `categoryColors`, `ROLE_CHIP`, pipeline seed hexes, node colors, `quick-actions` tints) onto tokens; replace hard-coded "wacrm"/"CRM Template for WhatsApp" branding (`sidebar.tsx`, `layout.tsx` metadata, `icon.tsx`, `themeColor #020617`).

**Information architecture (target left-nav, evolving the current one):**

| Nav item | Content | Reuses |
|---|---|---|
| Home | "Revenue recovered this month" hero, incremental-vs-holdout, repeat-rate trend, capture rate, quality status | rebuilt dashboard (drop deals/pipeline cards) |
| Customers | contact table + **segment browser** (lifecycle cards with live counts → drill-in), profile w/ visit timeline + loyalty + consent state | `contacts/page.tsx` + new segment layer |
| Campaigns | list w/ revenue + redemptions per campaign; **wizard v2**: goal preset → audience (segment cards w/ counts + est. cost + holdout note) → template/offer (margin guardrail inline) → schedule (send-time defaults) → review (cost estimate, tier headroom) | broadcasts wizard, heavily extended |
| Journeys | AutoPilot cards (J1–J5 toggles + per-journey incremental report), journey editor (extended automation builder), conversational Flows (xyflow canvas — strongest existing asset) | `automations/`, `flows/` |
| Loyalty | program config, member stats, redemption log, staff leaderboard | new |
| Feedback | ratings feed, interception inbox, review velocity | new |
| QR & Capture | QR builder (Reelo's 9-step compressed to 4), per-QR analytics, staff attribution | new |
| Partners | marketplace, proposals, agreements, reciprocity reports | new (Phase 5) |
| Inbox | as-is (3-pane realtime) — port realtime to `onSnapshot` | `inbox/` |
| Reports | monthly client report (the agency artifact): pooled incremental contribution + CI, redemption tables (labeled non-incremental), review delta — auto-generated, auto-delivered via WhatsApp + email | new |
| Settings | + WhatsApp connection (Embedded Signup flow replaces raw credential entry for clients; keep manual mode for agency ops), consent/notice config, margin profile | `settings/` |

**Inbox ops (the done-for-you surface the SLA promise depends on):** free-window engineering means every "Claim 🎁" tap creates an inbound chat someone must answer fast — slow responses damage quality rating AND waste the free window. Spec: routing rules (flow/bot answers first; M17 concierge as Phase-3 fallback; unanswered >10 min during service hours → `notify_staff` to owner + agency ops-queue entry), off-hours auto-acknowledgment, per-org canned-response library, **first-response-time as a fleet-board metric**, and a **cross-org unified inbox** in `/agency` filtered to unanswered conversations. Inbox ownership (owner-handled vs agency-handled) is set per org in the onboarding wizard (`orgProfiles.inboxOwnership`) — the weekend SLA is either staffed or explicitly narrowed to automated detractor/quality alerts (owner decision inside O-2 pricing tier).

**Content library + festival calendar (`contentLibrary`, Phase 2–3):** canned bundles — Meta-approved template + offer object + audience preset — keyed by occasion/goal and language, plus a static India festival calendar dataset feeding the agency ops queue ("Diwali campaign due for 12 orgs") and the wizard's goal-preset step. **Cross-org playbook cloning**: launch a proven play fleet-wide with per-org variable substitution — the single biggest operator-hours lever (§12.1).

**Agency console** (Phase 3, `/agency` route group, `agencyRole` gated): org switcher (from `memberships`), fleet health board (per-org quality, tier, capture rate, MRR), ops queues (imports due, template rejections, grievances, campaign approvals), client-report generator. **Onboarding wizard** (new client): org + outlet profile → margin profile → channel (Embedded Signup or bridge) → QR kit generation (print-ready PDF) → default journeys review → first-campaign checklist. Mobile-first for two surfaces only: staff redeem page (`/redeem`) and owner report views — everything else is desktop-first.

---

## 10. Meta ops runbook (critical path — start day 1, it gates everything)

1. **Day 1 (agency):** Meta Business Portfolio; **Business Verification** with GST-in-trade-name (or Udyam + utility bill; personal PAN/Aadhaar never pass); verify domain; business email on own domain; live product site. Typical 2–5 days, worst 2–4 weeks.
2. **Day 1 (parallel):** Meta app (Business type, WhatsApp product); test number works immediately for dev.
3. **Client #1 (Donatello's):** fresh SIM → number registered on Cloud API under agency portfolio WABA; display name "Donatello's Pizzeria" (no location/promo words — 131037 blocks all sends until approved; pre-flight validator in onboarding UI); system-user token (never-expire, both scopes); templates submitted (minutes–48h). **Go-live realistic: 7–10 calendar days.** Because messaging limits are **portfolio-scoped**, the number inherits the *verified agency portfolio's* limit on day 1 (2,000/day minimum; 100K+ under the 2026 tier removal) — there is **no 250/day wall for bridge clients**; the 250 floor applies only to future own-portfolio Embedded Signup clients pre-verification (step 6). Still open the audience gently (drip mode as a *quality* warm-up — per-number quality rating and per-user caps are unaffected by the portfolio tier).
4. **Immediately after client #1 is live:** begin **Tech Provider track** — App Review for Advanced Access (`whatsapp_business_messaging` + `whatsapp_business_management`: two distinct screencasts — send via our UI, create template via our UI; privacy policy + data-deletion URLs; app Live), then **Access Verification** (the schedule risk: multi-week to months, opaque auto-denials, 84–90-day lockout after ~7 denials — verified domain + live site + business email are the known unlocks). Target: Embedded Signup ready before client #4.
5. **Billing:** agency card on agency WABAs (bridge clients, rebilled + margin); own-portfolio clients attach their own card during Embedded Signup (cards only — no UPI/netbanking; INR lock; GST number required). Card friction fallback: 360dialog billing rail.
6. **Standing rules:** ≤5 clients ever share the agency portfolio (shared tier + quality blast radius + ToS gray zone); every new client → own portfolio once Embedded Signup is live (own-portfolio clients start at 250/day until they verify or complete the 2k-delivered quality path — the launch-drip feature targets *them*); Coexistence (keep the owner's Business App, 6-month history sync, 20 msg/s cap) becomes the default onboarding for restaurants already on the app.
7. **WhatsApp Channel (manual playbook, no code):** create the client's Channel from the owner's Business App at onboarding; agency posts 2–3×/week (festival menus, drops, events — content that would otherwise burn capped marketing templates); every QR landing + template footer links "Follow our Channel". No API integration until Meta ships an official one (§6.10).
8. **CTWA (with M16):** ads run from the client's own Meta ad account; agency manages; the 72h-FEP reply playbook is part of onboarding.

---

## 11. Phased build sequence

Phases have **exit gates**, not dates (solo-operator + agent-driven development; rough effort noted). Every phase gate is split: an **engineering gate** (agent-verifiable — unblocks the next phase's build) and a **business gate** (owner-tracked — governs go-to-market). Each workstream references the spec section and the exact code it touches. An implementing agent: read this section, open the referenced spec section, build, verify against the engineering gate. **Framework note:** all Next.js work must consult `node_modules/next/dist/docs/` first (AGENTS.md — APIs differ from training data).

### Phase 0 — Substrate (effort ~1–1.5 weeks) — *partially done*
- ✅ Firebase foundation (config, adapters, deps).
- **W0 Deploy-surface guardrails (do this FIRST — shared project with EazePOS production):** scaffold the Functions workspace with a **dedicated codebase id** — `firebase.json`: `"functions": [{ "codebase": "whatsapp", "source": "functions" }]` — so `firebase deploy --only functions:whatsapp` is the *only* allowed functions deploy and can never list/overwrite/prune EazePOS's functions; prefix all function names `wa-*`; add the same guardrail language §2.1 uses for the DB pin. Scaffold the `wa-webhook-svc` Cloud Run deploy (asia-south1, CI). Create the GCS backup bucket + daily `whatsapp`-DB export job.
- Provision `whatsapp` DB (`firestore:databases:create whatsapp --location asia-south1`), web app config; secrets → Secret Manager (§3.7 inventory), `.env.local` for local dev.
- **Auth swap** (replatform §5–6 step 3): Firebase Auth + session cookie; replace `getCurrentAccount()` **in the shared wrappers** `src/lib/auth/account.ts` + `src/lib/auth/api-context.ts` with `getOrgContext()` (its ~5 direct route call sites then convert mechanically); **replace `src/middleware.ts` with `proxy.ts`** (Next 16 renamed the convention — middleware is deprecated per `node_modules/next/dist/docs`) doing session-cookie presence check + redirects only; full verification stays in route handlers.
- **Schema freeze** (§3): TS types + validators for every §3 collection — including `staff`, `segments`, `frequencySlots`, `orgProfiles` — with `orgId`/`outletId`/`channelId` stamped from write #1 and the **peppered-HMAC contact-ID scheme (§3.2) locked now (un-migratable later)**; repo layer `src/lib/repo/*` (thin Admin-SDK data access, one module per domain).
- Data-access port, module by module: contacts → conversations/messages → templates → **channels (the `whatsapp_config` port, encrypted tokens — the exit gate needs it)** → **the inbound webhook route's Firestore writes** (interim dual-substrate: webhook writes messages/conversations to Firestore while automations/flows dispatch stays Supabase-backed until their Phase-1 port — stated so no one half-ports it); realtime inbox → `onSnapshot` (4 files); **`src/lib/storage/upload-media.ts` → Firebase Storage** (chat media + avatars — inbox media breaks without it); presence → Firestore heartbeat docs (or drop — 1-day decision).
- Meta ops runbook steps 1–2 kicked off (calendar-gated, not code-gated).
- **Engineering gate:** login works on Firebase; inbox send/receive (incl. media) round-trips on the test number reading channel creds from Firestore; no auth/contacts/inbox/media path requires Supabase.

### Phase 1 — Donatello's wedge (effort ~4–5 weeks)
- **W1 Send engine v1** (§4): per-channel Cloud Tasks queues (Admin API creation at channel onboarding), dispatcher, HTTP send-worker (OIDC), `wa-webhook-svc`, event processor (incl. `user_preferences`, template ladder Phase-1 behavior, typing-indicator UX), error taxonomy, rank-guarded statuses, counter shards, `pricingRates` + per-send cost stamping. Retire `use-broadcast-sending.ts` client orchestration (wizard now just creates the campaign doc).
- **W2 Consent & gate** (§2.6, §8.1): consentLog, suppression, STOP handler (multi-language), **frequency-slot reservation** (`frequencySlots` transactions), quiet hours, minor check, suppress-the-loyal exclusion, `evaluateSend()` wired into worker + journey sender; notice pages `/n/{orgId}`; erasure + DSAR jobs.
- **W3 Capture** (§6.1): QR objects, wa.me token parsing, **consent-split reply flow** (reward + notice + opt-in button), staff model + attribution, QR kit PDF, CTWA referral capture (`ctwa_clid`).
- **W4 POS ingest + redemption** (§6.2): hostile-input parser (needs the sample export — owner item O-1), `fnbOrders`/dedup, `posImports` console with capture-rate stats, `/redeem` surface (staff-PIN auth per §4.6) + offer codes with `conditions` enforcement.
- **W5 Intelligence v1** (§5.1, §5.3): nightly metrics rollup (incl. `favoriteItems`), lifecycle stages + transitions, holdout buckets, `rollupProgramIncrementality` + `rollupCampaignRoi` (redemptions), symmetric-detector attribution resolver.
- **W5.5 Engines port**: automations → journey engine + flows/flowRuns/flowRunEvents to Firestore (replatform §3 mapping, orgId stamped) — prerequisite for W6 and for Cleanup.
- **W6 Journeys v1** (§5.2): triggers (`lifecycle_transition`, `event`, `date_annual` with advance slot reservation), steps (`send_template`+offer, `wait`, `end_if`, `notify_staff`), J1 (with language + partner-offers asks) + J4 live (free-window plays first), then J2 winback + the two flagship paid plays (dead-hour lunch fill, birthday-group with `minPaidCovers`).
- **Engineering gate:** full pipeline round-trip on the test number; a `MESSAGING_DRY_RUN` campaign over fixture contacts produces a correct ROI report from fixture orders; every §2.6 branch covered by tests; webhook fixture corpus replays clean.
- **Business gate (owner-tracked, months 2–3):** pooled program incremental contribution − message cost − offer COGS − retainer > 0 at the CI lower bound (§5.3, §12); capture rate >25% of bills; owner receives the monthly report; **Donatello's converts from pilot terms to a paid retainer ≥₹8k/mo** (willingness-to-pay is the single largest unvalidated assumption — if this fails, the mandated response is a pricing/positioning revisit per O-2, not more feature build).

### Phase 2 — Productize the engine (effort ~3–4 weeks)
- Campaign wizard v2 + segment browser (`segments` grammar), offer objects + margin guardrails in UI (§5.4), scheduled campaigns (real scheduler — `scheduled_at` is currently vestigial), template variant groups + rotation + **carousel template support** (template-CRUD work, cheap — Reelo parity), quality dashboard + circuit breakers (§8.3), A/B split step, WhatsApp Flows: feedback + birthday club (§6.8), **catalog/MPM menu replies** (§4.3), J3 + J5, **CSV auto-ingest** (mailbox/Drive, exceptions-only queue — §12.1), `contentLibrary` v1 + festival calendar, `PRODUCT.md`/`DESIGN.md` + Biteaze theme, **M12 manual-ops pilot if I-4 cleared**.
- **Engineering gate:** an operator runs a full campaign cycle (create → schedule → send → report) without touching code; a template pause auto-rotates without a failed campaign; CSV lands without manual upload.
- **Business gate:** the **Donatello's proof pack ships** (§1.1b — 90-day pre/post, publishable, owner video, consent-to-publish signed per O-8).

### Phase 3 — Multi-brand + acquisition (effort ~3–4 weeks)
- **Commercial precondition (before console build starts):** one additional client signed at target pricing (LOI + first invoice).
- Agency console + org switcher + **cross-org inbox** (§9), onboarding wizard (incl. inbox-ownership, placeId, Channel playbook), Embedded Signup integration (Tech Provider — calendar-gated by Access Verification), per-org billing ledger + GST-compliant pass-through invoicing + Meta-invoice reconciliation (§3.3 cost model), auto-generated auto-delivered client reports + transactional email (Resend), **cross-org playbook cloning**, **M16 Managed CTWA** (ctwa_clid → CAPI emitter → acquisition report), **M17 task-scoped concierge** (Claude API `claude-sonnet-5`, strict menu/hours/booking/loyalty scope, human-handoff keyword, per-org knowledge doc; Jan-2026 business-bot rules compliant), Zomato ingest (§6.9, gated on I-5 artifact), AI copy assist (§5.5).
- **Engineering gate:** client #2 onboarded end-to-end in <1 day operator time; per-org Meta-net costs reconcile vs Meta invoice within 2%; concierge resolves >50% of inbound non-STOP messages without operator touch.
- **Business gate:** **measured operator hours ≤1h/outlet/month steady-state**; ≥2 non-founder-network clients signed (§1.4).

### Phase 4 — Loyalty suite (effort ~3 weeks)
- Full loyalty engine (§6.3) with ledger + balances + expiry, balance keyword, **M18 Google Wallet pass + geofence**, redemption hardening (OTP), referrals (§6.5), gamification: spin/scratch/streaks (§6.6), membership v1 full (§6.7, PPI invariants), dynamic Flows (booking). **Partner-lite recruiting starts now** (§7 cold-start: eligibility filter, capture ramp target ≥300 contacts).
- **Engineering gate:** earn→balance→redeem→expire cycle + wallet-pass update round-trips in dry-run; referral reward state machine fixture-tested.
- **Business gate:** loyalty-attributed repeat-rate lift measurable vs pre-loyalty baseline at Donatello's + 1 more outlet.

### Phase 5 — Cross-brand network (effort ~2–3 weeks)
- **Validate gate first (from §7):** ≥3 partner-lite merchants signed and capturing within 6 weeks of recruiting start — else defer M13 and reallocate.
- §7 in full: proposals/agreements, overlap clean-room function (k-anonymity + aggregate-only invariants asserted in code), partner campaign type through the same gate, redemption→pending→opt-in-button flow, reciprocity ledger + monthly report, partner_offers backfill campaign, partner-lite onboarding (Coexistence path).
- **Engineering gate:** a full reciprocal cycle in dry-run: propose → accept → both sends → cross-redemptions → reciprocity report.
- **Business gate:** one live partnership (Donatello's × one non-F&B local brand) with ≥1 new-to-brand customer measured on each side and both owners renewing for month 2.

### Phase 6 — Intelligence deepening (continuous)
- BG/NBD (`p_alive` upgrade for suppress-the-loyal + winback ranking), send-time optimization (unless MM Lite makes it moot — I-7), offer-depth learning, pooled cross-org benchmarks ("outlets like yours see…"), Petpooja real-time feed if I-2 lands, GBP OAuth review-reply tracking.

### Cleanup (rolling; complete when its exit condition holds — not a phase boundary)
Decommission Supabase (replatform §6 step 7): delete `src/lib/supabase/*`, `supabase/migrations/*`, `@supabase/*` deps. **Exit condition: zero `@/lib/supabase` imports remain in `src/`** — requires W5.5 (engines), the Phase-0 media/presence ports, and the deals/pipelines port (§3.5, O-7) to have landed. Pipelines/deals: ported, hidden from F&B nav.

### Testing & verification (all phases)
- Vitest unit: gate decision matrix (every §2.6 branch incl. slot races via transaction tests), parser fixtures (real Petpooja exports incl. mojibake/HTML-xls), attribution resolver (symmetric-detector property: holdout and treated arms use identical detection), lapse/RFM math, status-rank merges, reciprocity/caps, offer-object validation.
- **Cloud Tasks has no emulator:** abstract enqueue behind `src/lib/tasks/queue.ts` with an in-process fake (immediate/scheduled dispatch) for integration tests + one smoke test against a real dev-project queue per phase gate.
- **Meta fixture corpus** at `fixtures/meta-webhooks/`: inbound message, statuses in scrambled order, every §4.4 error code, template pause/quality events, `user_preferences` stop/resume — replayed through webhook-svc in emulator tests.
- `MESSAGING_DRY_RUN` semantics: sender returns synthetic wamids AND enqueues synthetic status-event docs, so full-campaign sandbox runs exercise rank-merge, counters, and ROI paths end to end.
- Firebase emulator suite for rules + Functions; `firebase-security-rules-auditor` on every rules change. CI: typecheck + lint + tests + rules tests on PR (extend existing GitHub Actions).

---

## 12. Unit economics (planning model — conservative, contribution-margin-honest)

**Client all-in cost** (Donatello's-like, 3,000 contacts): retainer ₹8–10k + 18% GST (₹9.4–11.8k) + messages ~₹2.5k GST-inclusive ≈ **₹12–14.6k/month all-in**. Note: most restaurants are on the 5% GST no-ITC scheme, so the 18% GST on our invoice is a real cost to them, not recoverable — decks say "+GST" everywhere. Steady-state message mix at the §4.3 target: ~1,900 paid marketing + ~1,600 free-window (45% free floor — this figure and §4.3's must move together).

**Client break-even (the honest deck number):** at a ₹2,000 table (4 covers × ₹500) and ~35% contribution margin, ₹14.6k all-in needs **~21 incremental tables/month (~0.7/day)** — *contribution*, not revenue, covers cost. That is the number we defend; "3 tables pays for it" is the revenue-vs-margin sleight the plan bans. The §11 Phase-1 business gate includes the retainer for exactly this reason.

**Pitch example (rewritten honest):** winback to 1,000 lapsed = 900 treated after 10% holdout ≈ **₹1,120 client cost** (₹0.8631 × 1.10 × 1.18 per delivered msg), sent as a 200–300/day drip (cold audience — §8.3 pre-flight). At 2–3% redemption: 18–27 redemptions; assume **30–50% would have returned anyway** (baseline haircut, stated) → ~9–19 incremental tables → at ₹2,000 × 35% margin = **₹6.3–13.3k incremental contribution vs ~₹1.4k campaign cost (message + dessert COGS)** — inside the honest 3–5× band. After 2–3 months, replace the hypothetical with Donatello's own pooled holdout number.

**GST mechanics (bridge model):** Meta invoices Biteaze (import of services) → Biteaze pays 18% reverse-charge, claims ITC → invoices client (Meta net × 1.10) + 18% GST on the full line (markup forfeits pure-agent treatment — CGST Rule 33). Phase 3 reconciliation compares **Meta-net pre-GST** amounts, within 2%. The 10% handling (~₹250/outlet/mo) is a rounding error; **the retainer is the entire margin story**.

**GCP infra:** ~$25–40/mo at 1M sends/mo fleet-wide (rounding error vs the Meta bill). Reelo reference: ₹3,250/mo DIY + credits — we are ~3× priced for operated outcomes + holdout-proven ROI + support SLA (their #1 complaint).

### 12.1 Ops cost model & automation ladder (the labor claim, substantiated)

Realistic operator time per outlet: **6–10h/month in months 1–6** (CSV export chase + upload, campaign creation, report assembly + walkthrough, detractor follow-ups, template rejections, redemption disputes) trending to **≤1h/month by end of Phase 3** — but only because specific automation lands: CSV auto-ingest (Phase 2), cross-org playbook cloning (Phase 3), auto-generated auto-delivered reports (Phase 3), concierge inbox deflection (Phase 3, >50% target), exceptions-only ops queues. Per-task time budgets tracked in the agency console from Phase 1; **the ≤1h figure is a measured Phase-3 gate, not an assumption**. Hiring trigger: first ops associate when measured hours >80/month (~10–12 outlets pre-automation). The weekend SLA is staffed or narrowed to automated detractor/quality alerts (O-2).

### 12.2 Churn model (steady-state economics assume finite lifetimes)

Benchmarks: SMB SaaS runs 3–7% monthly logo churn; agency retainers ~18% annual at the good end; independent Indian restaurants themselves close at double-digit annual rates. Plan at **4%/month logo churn → LTV ≈ ₹2–2.5L/outlet**, not infinity. Levers, all specced: MSA 3-month minimum + quarterly billing + 30-day notice (O-6); the monthly incremental report as the **renewal ritual** (scripted month-3 review — the holdout number is the retention weapon); a **pause tier** save play (~₹2,500/mo keeps QR capture + J1/J4 running, preserving the list) so cancellation isn't destruction; month-6 logo retention ≥80% tracked in §1.4.

## 13. Risk register (top 8, each with mitigation in-plan)

1. **Meta per-user cap silently eats blasts (131049)** → capped-retry ladder, engagement prioritization, free-window share metric (§4.3–4.4).
2. **Quality-rating crash from one bad campaign** → circuit breakers, audience-engagement pre-flight, variant rotation (§8.3).
3. **Access Verification stalls Tech Provider for months** → agency-portfolio bridge holds ≤5 clients; start AV week 1 (§10).
4. **Petpooja changes/gates exports; cashier discipline fails on Discount Reason** → tiered attribution (phone/time fallback), capture-rate KPI, I-2 partnership track, fork-B (white-label) remains the documented fallback.
5. **Owner rejects margin guardrails ("just give 20% off")** → the guardrail UI proposes compliant alternatives; this is a sales-qualification filter, not just a feature.
6. **DPDP enforcement earlier/stricter than modeled** → we're building to the strict reading now; only the DPA legal review (O-6) is external.
7. **Reelo moves first** — they already shipped Membership (~Sept 2025) and could ship cross-brand or cut price → our moat is the operated model + holdout honesty + margin guardrails + network cold-start via agency; speed matters — Phase 5 within ~4 months; verify Reelo's current feature set before every deck (§6.7).
8. **Single-operator key-person risk** → runbooks in-repo (`docs/`), agent-executable specs (this doc), ops queues in the agency console, hiring trigger at measured >80 ops-hours/month (§12.1).
9. **Cloud API marketing path deprecates in favor of MM Lite during 2026** ⚠ → sender routes by category behind one adapter (§2.8); I-7 tracks the timeline each phase.
10. **Client churn outruns acquisition** → §12.2 levers (contract terms, renewal ritual, pause tier); month-6 retention ≥80% KPI; if breached, growth spend shifts from acquisition to retention mechanics.

## 14. Owner-decision items (defaults chosen; build proceeds on defaults)

- **O-1:** Obtain one sample Petpooja export pair (Dynamic Report + Item Report w/ Customer Details) from Donatello's — blocks W4 parser fixtures. *Default: request this week.*
- **O-2:** Retainer price point. *Default ₹10,000/outlet/mo + pass-through+10%.*
- **O-3:** Donatello's loyalty mode. *Default: visit-stamps with an early milestone — stamp 3 → free dessert/mocktail, stamp 8 → buffet-for-your-+1 with `minPaidCovers: 2` (first reward ≤3 visits away per §6.3; the +1 plate is margin-safe only because it pulls paid covers, §5.4). Cashback for higher-frequency future clients.*
- **O-4:** Agency legal entity + GST for Meta Business Verification (trade-name match). *Default: existing Biteaze Solutions LLP GST; verify name match in Business Manager.*
- **O-5:** Donatello's API number: fresh SIM procured by us or owner. *Default: we procure, we control.*
- **O-6:** Lawyer review of DPA/MSA templates (processor role, data-export clause, partner-offers consent wording, 3-month minimum + quarterly billing + 30-day notice terms). *Default: draft in-repo now, review before client #3.*
- **O-7:** Pipelines/deals module. *Default: port to Firestore per replatform mapping (cheap — collections already mapped), hide from F&B nav.*
- **O-8:** Consent-to-publish + name/logo/testimonial rights in the Donatello's MSA, **signed before go-live**. *Default: include; the proof pack (§1.1b) is a Phase-2 deliverable.*
- **O-9:** Partner-lite tier pricing. *Default: free for 90 days, then ₹1,500–2,500/mo (capture + partner module only).*
- **O-10:** Pilot terms for clients #2–5. *Default: 60 days at ₹5k with pre-agreed success criteria auto-converting to full retainer.*

## 15. Named investigations (with stop conditions)

- **I-1 Firestore region pricing delta** (asia-south1 vs nam5 rates) — stop: read the pricing page dropdown once during Phase 0 provisioning; adjust cost model if >±25%.
- **I-2 Petpooja marketplace partnership** — email support@petpooja.com + sales (+91 91043 69797) week 1; stop: credentials issued (integrate order feed, Phase 6) or 8 weeks of silence (CSV remains the path; revisit quarterly).
- **I-3 Meta 2026 tier changes** — the 2K/10K mid-tier removal was **announced** (rollout Q1–Q2 2026), likely live at build time — stop: confirm on our portfolio at Phase 0; if live, dispatcher chunking needs only two regimes (250 unverified-portfolio / 100K+).
- **I-4 Prepaid membership GST treatment** (voucher time-of-supply, ₹5,000-paid vs ₹6,500-face) + GST/RCM invoice mechanics for the bridge rebill — stop: written CA opinion before enabling M12 payments and before the first bridge-client invoice. (PPI question resolved by design: §6.7 invariants keep M12 a closed-system PPI.)
- **I-5 Zomato opt-in pilot scope** (still live? which cities? export format? **what exact consent wording/artifact does Zomato capture?**) — stop: one restaurant-partner dashboard check + artifact copy at Phase 3 start; no template to Zomato numbers before the artifact is in hand.
- **I-6 Coexistence constraints drift** (20 msg/s cap, eligibility) — stop: re-read Meta ES docs when Tech Provider AV clears.
- **I-7 MM Lite adoption & Cloud-API marketing deprecation timeline** — stop: read Meta's Marketing Messages API docs at Phase 1 start and re-check each phase; adopt via the §2.8 category-routing adapter when GA'd for India.

## 16. Keeping this document alive

This file is the master; update it **in the same PR** as any change that alters a decision here. `AI_CONTEXT.md` (repo root) carries the always-loaded summary and points here. Per-phase completion: tick the gate in §11 and update the Status block in `AI_CONTEXT.md`. The research corpus behind every number lives in the session digests; re-verify ⚠-marked numbers at the start of each phase that consumes them.

