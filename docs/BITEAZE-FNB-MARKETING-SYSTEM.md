# Biteaze F&B Marketing Expert — System Build Plan (Single Outlet)

> **What we're building:** turn the `wacrm` fork into a **fully-automated, self-optimizing F&B marketing expert** that runs ONE outlet end-to-end on WhatsApp and maximizes the owner's **real, holdout-measured ROI** — not opens, not "sends."
>
> **North star (every decision serves this):** maximize `incremental attributed revenue − message cost − discount cost`, measured against a persistent **holdout/control group**. Never optimize for vanity opens. Never claim "98% open rate" or "218× ROI" — the defensible band is **3–5× incremental ROAS**.
>
> **The key simplification:** one outlet = single tenant. `wacrm` is *already* single-tenant (`account_id` = one WhatsApp number = one outlet). **No multi-client layer is built.** 100% of effort goes into the marketing *intelligence*.

This plan is the integration of a 7-subsystem design pass (grounded in the real code) and a red-team that re-sequenced it around the real Day-1 constraint. **Read §1 first** — it's the corrected "do this now" sequence. The rest is the full target system.

---

## 1. The corrected build sequence — what to ship *now* (weeks, not months)

The architecture (§3–§8) is the v3 system. For one outlet that wants money fast, **don't build it all.** The binding constraint on Day 1 is not the queue or the ML — it's that **a single outlet has no opted-in list and no order-event stream yet.** Everything is downstream of fixing that. So:

### The minimal fully-automated ROI-positive core = **4 automations + coupon attribution + 1 holdout**

| Sprint | Ship | Why it's first | Risk / cost |
|---|---|---|---|
| **Sprint 0 — List + events + consent (the real foundation)** | Outlet Profile configured (AOV/margin/tz/currency) · `fnb_orders` with the idempotency key · consent log + suppression · webhook extended for CTWA `referral` capture + STOP/START + free-window stamping · **QR / Click-to-WhatsApp opt-in capture live**. *No sending engine yet.* | You cannot measure ROI before consented contacts + order events exist — and most outlets start with **neither**. This builds the list with *consented* names tied to *real orders*. | none — pure plumbing |
| **Sprint 1 — The free-window wedge (near-zero cost, near-zero risk)** | Durable queue + worker · `evaluateSend` gate **steps 1–4** (consent, quality breaker, frequency cap, free-window router) · **Order/COD confirmation (#3/#4)** · **Feedback → Google-review (#5)** · **Abandoned-cart (#2)** *only if POS/Shopify* · coupon-code table | These are **UTILITY / free-window** messages: ~zero message cost, ~zero quality risk. COD-confirm cuts RTO 30–35%→~20% = **hard cash on Day 1**; review-requests drive footfall the owner *feels*. This pays for the whole build before a single paid marketing template fires. | minimal |
| **Sprint 2 — Prove the paid engine makes *net* money** | Nightly `recompute_customer_metrics` (heuristic RFM/recency only) → **At-Risk** tag · **Win-back, single tier (#6)** with per-campaign holdout + unique-coupon attribution + margin-floor guard · one ROI screen (attributed / incremental / spend / net) + deliverability pill | One honest, holdout-measured paid play proves the marketing engine is ROI-positive. **At-Risk** (recency-lapsed proven spenders) is the highest-ROI segment. | the one paid play — gated & measured |

**Sprint 2 gate (the real "is it working" line):** the per-campaign holdout shows **`incremental revenue − message cost − discount cost > 0`** on the win-back, at Green quality rating. If yes, the engine is real and you scale. If no, you fix targeting/offer before adding anything.

### Defer until volume makes it real (with thresholds)

| Deferred piece | Becomes worth it at… |
|---|---|
| Global 1% program holdout | ~5–10k opted-in contacts (1% of a small list = no signal) |
| A/B/n experiments + bandits | ~1,000+ sends per campaign arm (below ~300/arm you "promote winners" off noise) |
| Propensity / churn / NBO **ML model** (keep the *heuristic*) | ~6+ months order history + thousands of customers; keep only if it beats "days-since-last-order" on holdout |
| AI copy-gen, NL→segment, LLM auto-reply | when running *many* outlets or changing segments weekly — vanity for one outlet |
| 4 of the 5 dashboards + 15-min MV refresh | multi-thousand contacts and 5+ active campaigns |
| Monthly CFO PDF automation | Phase 2 — it reports on data you won't have for 4–8 weeks |
| Full 16-campaign installer + 16×languages template submission | trim to the 4 core plays first; submitting 40 templates to Meta before proving one play is wasted review latency |

---

## 2. The Outlet Profile — the only thing the operator configures

One row drives which connectors run, which segments/cadences/offers are active, quiet hours, the cost model, and discount depth. It's what makes the system an *expert* that adapts instead of a generic blaster.

```sql
-- migration 027_outlet_profile.sql  (money is MINOR UNITS / BIGINT everywhere)
CREATE TYPE outlet_type_enum  AS ENUM ('dine_in','cloud_kitchen','cafe','qsr','d2c_food','bakery_dessert');
CREATE TYPE outlet_market_enum AS ENUM ('IN','AE','SA');
CREATE TYPE data_source_enum  AS ENUM ('pos','shopify','aggregator_only','manual_csv','walk_in','ctwa');

CREATE TABLE outlet_profile (
  account_id        UUID PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  outlet_name       TEXT NOT NULL,
  outlet_type       outlet_type_enum  NOT NULL DEFAULT 'dine_in',
  market            outlet_market_enum NOT NULL DEFAULT 'IN',
  data_sources      data_source_enum[] NOT NULL DEFAULT '{pos,walk_in,ctwa}',   -- a SET
  currency          TEXT NOT NULL DEFAULT 'INR' CHECK (currency ~ '^[A-Z]{3}$'),
  timezone          TEXT NOT NULL DEFAULT 'Asia/Kolkata',
  avg_order_value_minor   BIGINT NOT NULL DEFAULT 65000,        -- ₹650.00
  margin_bps        INT  NOT NULL DEFAULT 6500,                 -- 65% contribution margin
  min_retained_margin_bps INT NOT NULL DEFAULT 2000,            -- discount cap floor → max ~45% off
  cuisines          TEXT[] NOT NULL DEFAULT '{}',
  languages         TEXT[] NOT NULL DEFAULT '{en}',             -- first = primary template language
  service_windows   JSONB NOT NULL DEFAULT '{}',                -- {"lunch":["12:00","15:30"],"dinner":[...]}
  quiet_hours       JSONB NOT NULL DEFAULT '{"start":"21:00","end":"09:00"}',
  max_marketing_msgs_per_contact_per_week INT NOT NULL DEFAULT 2,
  global_holdout_pct      NUMERIC NOT NULL DEFAULT 0.10,
  lapse_days        JSONB NOT NULL DEFAULT '{"warn":30,"lapsed":60,"churn":90,"lost":180}',
  attribution_windows JSONB NOT NULL DEFAULT '{"coupon_d":14,"click_window_h":72,"time_window_h":48}',
  config            JSONB NOT NULL DEFAULT '{}',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- RLS: select = is_account_member(account_id); modify = is_account_member(account_id,'admin').
```

**Recommended default (point-it-and-go):** `dine_in · IN · INR · [pos,walk_in,ctwa] · AOV ₹650 · margin 65% · [en,hi] · 2 marketing/wk · lapse {30,60,90,180}`. For a delivery-led outlet: `cloud_kitchen · AOV ₹450 · margin 25% · lapse {12,25,45,90}`.

**How the profile specializes the system (the "expert" logic):**

| Profile lever | What it changes |
|---|---|
| `dine_in` | reservation + post-visit review lead; no cart-abandon; recency window wide (~30–45d); discount-tolerant (high margin) |
| `cloud_kitchen` / `qsr` | abandoned-cart + COD-confirm primary; recency tight (~14d); **thin margin → free-delivery over %-off, max discount depth 40%** |
| `cafe` | morning daypart + loyalty stamp; very high frequency (≤7d); 3–5pm coffee-fill; freq cap 3/wk tolerated |
| `d2c_food` | replenishment + COD-confirm (RTO); classic e-comm RFM; free-shipping-threshold offers |
| `bakery_dessert` | occasion (birthday/anniversary) pre-order; `next_occasion_at` is the headline feature; birthday free-dessert (low COGS) |
| `market=IN` | Hindi templates; COD/RTO plays ON; Diwali/Holi calendar; ₹0.86 marketing cost in ROI math; TRAI quiet hours |
| `market=AE/SA` | Arabic RTL; COD mostly OFF; **Ramadan iftar/suhoor dayparting**; Eid/National-Day calendar; Friday = weekend; **~5× marketing cost → higher propensity floor before any paid send** |
| `data_source=aggregator_only` | cart/COD/lifecycle **dark** (masked phones) → review + win-back only; anonymous orders still count in ROI denominators; time-window attribution only |
| `data_source=pos/shopify` | full deterministic order-event lifecycle + coupon/click attribution |

---

## 3. Architecture — four planes, one queue, one gate

```
            ┌──────────── OUTLET PROFILE (one row) ────────────┐
            │ switches segments / campaigns / cadences /        │
            │ offers / quiet-hours / cost-model / discount-depth│
            └─────────────────────┬─────────────────────────────┘
                                  │ read by every plane
 PLANE A (reactive)     PLANE B (scheduled)     PLANE C (nightly)        PLANE D (intelligence)
 Lifecycle Engine       Campaign Engine         Rollup + Attribution     Segments · AI · Holdout
 webhook event →        calendar/cohort tick →  RFM/CLV/churn recompute  propensity · NBO · NL-seg
 per-contact journey    resolve segment →       segment materialize →    (decisions, NOT sends)
 (EXISTS — extend)      holdout split → enqueue  tags · ROI rollup · report
                              │  (BUILD NEW)         (BUILD NEW)
        └──────────────┬──────┴───────────────┬─────────────────┘
                       ▼                       ▼
              ┌─────────────────┐    ┌──────────────────────────┐
              │   message_jobs  │◄───│   evaluateSend() GATE     │
              │   (THE QUEUE)   │    │ consent · freq · quiet ·  │
              │   + dead-letter │    │ quality breaker · free-   │
              └────────┬────────┘    │ window router · holdout · │
                       │             │ variant · offer-depth     │
              paced queue worker     └──────────────────────────┘
              (FOR UPDATE SKIP LOCKED, tier×quality pacing)
                       ▼  Meta Cloud API (reuse meta-send.ts unchanged)
```

**The one rule that keeps the WhatsApp number alive:** *every send from every plane funnels through one queue and one `evaluateSend()` gate.* No producer can bypass the guardrails. The number's quality rating is the asset whose loss zeroes all ROI — so the gate is the most important code in the system.

### What `wacrm` already gives us vs what we build

| Already exists (reuse) | Missing (build) |
|---|---|
| `account_id` single-tenancy + RLS (`is_account_member`) | F&B event/order schema + typed customer metrics |
| Per-contact reactive automation engine + wait-queue + cron | **Cohort/batch campaign trigger** + calendar scheduler (`time_based` exists in the type union but nothing fires it) |
| Stateful flow/chatbot DAG (with a reserved `http_fetch` AI hook) | **Async send queue** (today's broadcast loop is synchronous in-request) |
| Template submit/sync/validate + Meta integration | Holdout + attribution + incremental-ROI math |
| Contact dedup + phone-normalization + CSV import | Segmentation (RFM/CLV/propensity) + the `evaluateSend` gate |
| AES-256 token encryption, HMAC webhooks, realtime inbox | AI layer + deliverability/quality guardrails + ROI dashboards |

### Component reuse / extend / build map (file-level)

| `wacrm` asset | Verdict | Change |
|---|---|---|
| `src/app/api/whatsapp/webhook/route.ts` | **EXTEND** | persist raw body to DLQ; capture `messages[].referral` (CTWA) → open 72h free window; refresh `last_inbound_at` (24h window); STOP/START → consent log + suppression; fire-and-forget intent classify; emit order/cart/delivery events; mirror delivery/read into `campaign_sends` + stamp message cost |
| `src/lib/automations/engine.ts` | **EXTEND** | add triggers `fnb_event_received`, `campaign_schedule`; add `send_via_queue` step (never inline send); add `ai_generate` step; extend conditions to read `customer_metrics` |
| `automation_pending_executions` + `/api/automations/cron` | **REUSE** | keep for per-contact waits; its claim-lock pattern is the template for new crons |
| `src/app/api/whatsapp/broadcast/route.ts` (sync loop) | **REPLACE loop** | create a `campaign_run`, materialize `campaign_sends` + `message_jobs`, return immediately; the Meta send path is reused by the worker |
| `src/lib/flows/engine.ts` (`http_fetch` reserved, no impl) | **IMPLEMENT** | `http_fetch` → internal AI hook (POST `/api/ai/*`), merge JSON into `flow_runs.vars`, auto-advance — powers auto-reply, Q&A, NBO, reservation bot |
| `filter_contacts_by_tags` RPC | **EXTEND** | generalize → `resolve_segment_audience(segment_key, exclude_fatigued, exclude_holdout)` over RFM/event columns; reuse its paging past the ~1000-row cap |
| `custom_fields` / `contact_custom_values` (untyped TEXT) | **UNCHANGED** | keep for operator free-text only; all derived/transactional data goes in typed F&B tables |
| `contacts.phone_normalized` + dedupe.ts | **REUSE wholesale** | every ingestion connector calls the same helper — zero new dedup code |
| template quality webhook handler | **EXTEND** | on RED → local PAUSE + abort experiment arms + circuit-breaker |
| `src/lib/dashboard/queries.ts` | **EXTEND** | `loadMetrics` → `loadRoiMetrics` (reads materialized views); add funnel/RFM/cohort/leaderboard/deliverability loaders |
| migration-005 ±1 incremental-counter trigger pattern | **REUSE** | for campaign stats + quality snapshots (never `COUNT(*)` on hot paths) |

### Consolidated migration sequence (after existing `026`)

`027` outlet_profile · `028` fnb_events (`fnb_orders`,`fnb_order_items`,`fnb_visits` + idempotency keys) · `029` consent (append-only log + suppression) · `030` customer_metrics (typed RFM rollup + holdout_bucket) · `031` segments · `032` message_cost_reference (per-market/category Meta seed) · `033` rollup_fn (`recompute_customer_metrics()` + segment materializer) · `034` message_jobs (queue + `claim_message_jobs()` + dead-letter + cron_locks + webhook DLQ) · `035` campaigns + campaign_runs (RRULE/holdout/approval) · `036` campaign_sends (attribution/holdout/cost ledger) · `037` attribution (coupons, link_clicks, ctwa_entries, `resolve_order_attribution()`) · `038` experiments · `039` analytics_mviews · `040` ai_quality (ai_config, propensity, menu/faq, quality_snapshot, guardrails).

**The F&B event spine** (every subsystem reads these): `fnb_orders` (transaction grain; `(account_id,source,external_id) UNIQUE` = replay safety; splits gross/discount/net + est-margin so ROI nets discount separately; `contact_id` nullable for anonymous aggregator orders) · `fnb_order_items` (→ favorite items, affinity) · `fnb_visits` (footfall without a bill: qr_scan, reservation, ctwa_lead, review) · `customer_metrics` (one typed row/contact, recomputed nightly: RFM scores+segment, lifecycle stage, churn risk, LTV, favorite items, preferred daypart, **`is_messageable`** boolean the gate reads, `next_occasion_at`, stable `holdout_bucket`).

---

## 4. The pre-built campaign playbook (the expert library)

Two engines: an **always-on Lifecycle Engine** (event-triggered per-contact journeys) and a **scheduled Campaign Engine** (calendar + cohort batch). Every journey declares an **offer intent** (never a hardcoded discount — resolved at runtime, margin-aware) and a **channel intent** that obeys the cost ladder: *free 24h service window → free 72h CTWA window → UTILITY template (~7.5× cheaper in IN, ~5× in GCC) → MARKETING template (gated on opt-in + propensity + non-fatigue + non-holdout + quality).*

| # | Campaign / Journey | Engine | Trigger | Segment | Channel (cost) | Offer (margin-aware) | Holdout | Metric (anchored) |
|---|---|---|---|---|---|---|---|---|
| 1 | **Welcome / First-Order** | Lifecycle | first inbound / CTWA new contact | not-yet-repeat, opted-in | free CTWA → free session → UTILITY | free delivery / add-on (not %) | 10% | 1st-order conv vs holdout |
| 2 | **Abandoned-Cart Recovery** | Lifecycle | `cart_abandoned` (POS/Shopify only) | cart>0, no order | UTILITY/free (25m) → MARKETING (4h, 20h) | reminder first; escalate only if propensity<0.6 | 10% | **15–30% recovery**; incremental rev |
| 3 | **Order + COD Confirmation** | Lifecycle | `order_placed` (COD branch IN) | payment=cod | UTILITY → flow buttons | none (prepaid-switch = free delivery) | n/a | COD-confirm rate; **RTO 35%→~20%** |
| 4 | **Order Lifecycle Updates** | Lifecycle | preparing / out-for-delivery / delivered | active order | UTILITY/free | none | n/a | keeps 24h window free; CSAT |
| 5 | **Feedback → Google-Review** | Lifecycle (Flow) | `delivered` + 90m | completed, no review | UTILITY → flow | loyalty point only | n/a | **review post 5–10%**; detractor catch |
| 6 | **Win-Back Ladder (30/60/90)** | Lifecycle | `lapsed:30/60/90` (nightly sweep) | lapsed by cadence | MARKETING | none → free-delivery → deepest (capped) | 10%/stage | reactivation vs holdout; net incremental > 0 or auto-throttle |
| 7 | **Reorder / Replenishment** | Lifecycle | `reorder:due` (~median inter-purchase) | cadence-due | UTILITY/free | **none** (timing beats discount) | 10% | reorder uplift; margin-per-message |
| 8 | **Birthday / Occasion** | Lifecycle | `occasion:*` date | has DOB, opted-in | MARKETING (1, on day) | free dessert/add-on (low COGS) | small | redemption; birthday AOV |
| 9 | **Loyalty / Milestone** | Lifecycle | `points_milestone` | enrolled | UTILITY + MARKETING on unlock | pre-funded reward | n/a | points → claim; frequency lift |
| 10 | **VIP Nurture** | Lifecycle | `segment:vip` | top RFM | low-freq, often human | access/exclusivity > discount | n/a | VIP retention |
| 11 | **New-Menu / Offer Broadcast** | Campaign | schedule | active, opted-in, non-fatigued | MARKETING (+holdout) | light launch, capped | 10% | **3–8% conv**; incremental vs holdout; **approval required** |
| 12 | **Festival / Cultural** | Campaign | seeded per market | active | MARKETING | occasion bundle (high AOV) | 10% | rev vs baseline; Ramadan dayparting (GCC) |
| 13 | **Off-Peak / Slow-Hour Fill** | Campaign | weekday 2:45pm / weather / POS | nearby, off-peak history, high-propensity | MARKETING, 2h time-boxed | deepest flash (idle-capacity math, capped) | 10% | orders in dead window; no peak cannibalization |
| 14 | **Referral Push** | Campaign (Flow) | schedule | promoters/repeat | MARKETING → flow (unique code) | two-sided, funded | — | codes redeemed; CAC vs paid |
| 15 | **Reservation / Table-Booking** | Campaign (Flow) | keyword BOOK / CTWA / weekend | dine-in | Flow + UTILITY reminder T-2h | none | — | booking completion; no-show |
| 16 | **List Re-Permission** | Campaign (Flow) | one low-risk UTILITY / inbound-first | no valid opt-in | single UTILITY ask (never blast) | none | — | opt-in conv; **quality stability** |

**Example copy (the expertise is in the offer logic + channel, not just words):**
- **COD-confirm (#3, UTILITY, free):** *"Hi {name}! 🍔 Your {outlet} order #{id} for {items} ({amount}) is confirmed for COD. Tap ✅ Confirm or 🔄 Switch to UPI (free delivery on prepaid!). Reply CANCEL within 10 min."* — buttons via flow; prepaid-switch is the RTO killer and costs the outlet nothing.
- **Win-back At-Risk (#6, MARKETING, holdout-measured):** *"We miss you, {name} 🧡 It's been a while since your last {favorite_item}. Here's {offer} on your next order — just for you: {coupon}. Valid 72h."* — coupon is unique per (campaign, contact) for hard attribution; offer depth capped by margin floor; high-propensity recent buyers are *suppressed* from the discount.
- **Review (#5, UTILITY flow, free):** *"Thanks for dining with us, {name}! How was it? ⭐⭐⭐⭐⭐"* → 4–5★ routes to Google review link (+loyalty point); ≤3★ routes to a private apology + manager alert (detractor catch, protects rating).

The library ships as **data** (`src/lib/fnb/playbook/index.ts`, keyed by slug, mirroring the existing automation/flow template seeds), EN + hi/ar variants pre-drafted. An installer `POST /api/fnb/install` reads the Outlet Profile, filters the playbook by profile, clones the automations/flows/schedules, and submits the per-language templates to Meta. Operator approves copy once; thereafter it runs unattended behind the gate.

---

## 5. The intelligence layer — how decisions get made automatically

### 5.1 Segmentation (materialized as `wacrm` tags)
Every segment becomes a **tag**, so broadcasts target it with zero new audience code and journeys fire on the existing `tag_added` trigger. Nightly, `recompute_customer_metrics()` computes RFM (quintiles via `ntile(5)` within the account; absolute-threshold fallback below 50 ordering customers), assigns one `rfm_segment` by priority (Champions > Big Spenders > Loyal > At-Risk > Hibernating > Lost…), then a materializer diffs membership and writes/removes tags. Dynamic overlays add tags: `lapsed_30/60/90`, `weekend_bruncher`, `lunch_regular`, `high_aov`, `birthday_this_month`, `first_order_no_repeat`, `dormant_but_was_loyal`, `cart_abandoner`, `review_giver`, `near_churn`. **At-Risk is the highest-ROI target** (mid-relationship, proven spend, slipping) — win-back of Lost/Hibernating is explicitly weaker and gets deeper-but-throttled offers. Mass tag-adds enqueue with staggered `run_at` (no thundering herd).

### 5.2 AI layer (`src/lib/ai/`) — Claude confined to 4 jobs; statistics stay in code
Model routing: **Opus 4.8** (`claude-opus-4-8`) for copy + ROI narratives + A/B rationale; **Sonnet 4.6** (`claude-sonnet-4-6`) for NL→segment, auto-reply drafts, menu Q&A; **Haiku 4.5** (`claude-haiku-4-5`) for inbound intent/sentiment. Two runtime hooks only: the flow `http_fetch` node (in-conversation) and the automation `ai_generate` step (batch). Eight capabilities, each with its automation/human-approval boundary: (1) campaign copy + variants → template *drafts*, never free-text marketing; (2) smart send-time (**heuristic-primary**); (3) churn/NBO propensity (**heuristic now, model later — no LLM in the per-contact loop**); (4) NL→segment compiled to *parameterized* SQL over whitelisted fields (never raw SQL); (5) inbound classify + auto-reply (auto-send only if grounded + high-confidence + no-offer + in the free window, else draft→human); (6) ROI narratives (explains pre-computed numbers, forbidden from quoting opens); (7) A/B winner (significance computed **in code**, Claude writes only the rationale); (8) menu/FAQ Q&A (RAG, hard grounding). **Cost discipline: no per-contact LLM in the hot loop** — a 5,000-contact campaign's AI cost is ~6 cached Opus copy calls (~$0.10) + 1 Haiku send-time call. A feedback loop turns winning variants into few-shot exemplars per outlet_type+occasion (in-context learning, no fine-tuning).

### 5.3 The decision gate `evaluateSend()` — the single chokepoint (8 steps, cheapest-disqualifier-first)
**1** suppression + opt-in (`is_messageable`) → **2** quality circuit-breaker (RED → marketing paused, utility only) → **3** frequency / fatigue / quiet-hours (DB-backed ledger, *not* the in-memory limiter; profile-tuned caps; mute after 4 unengaged promos) → **4** channel/cost router (downgrade marketing → free/utility whenever a 24h or 72h window is open) → **5** holdout (control → don't send, but log) → **6** variant (sticky deterministic hash / bandit) → **7** offer-depth (`max_depth = margin_bps − min_retained_margin_bps`; suppress discount for would-buy-anyway high-propensity; unique per-(campaign,contact) coupon) → **8** send-time (intent window → learned best hour → quiet-hours clamp). Two-phase (evaluate→commit) so caps are race-safe.

### 5.4 Holdout + attribution (incrementality, not vanity)
Two layers: **per-campaign 10%** (segment-matched, deterministic via `hash(contact‖campaign)%100`, control gets nothing but is measured) and **global 1%** (frozen `holdout_bucket`, zero marketing — the un-gameable program number; add only at ~5–10k contacts). Each `fnb_orders` row resolves to one campaign via a **priority cascade**: coupon redemption (deterministic) → deep-link/CTWA click within window → time-window last-touch → organic, stamping `attribution_method` for transparency. The incrementality formula nets discount **only on incremental conversions** and gates any iROAS claim behind a two-proportion significance test (`p<0.10`, holdout n≥100) — below that it shows "directional." Any single campaign reporting >5× net iROAS triggers a leakage audit flag.

---

## 6. Analytics + the automated ROI report

Heavy attribution joins live in **materialized views** refreshed by `/api/analytics/cron` (`REFRESH … CONCURRENTLY`): `mv_campaign_performance` (funnel + treatment/control + cost), `v_campaign_roi` (iROAS/net-profit applying `margin_bps`, scaling holdout by `treatment_n/holdout_n`), `mv_cohort_retention`, `mv_rfm_snapshot`, `mv_deliverability_daily`. Real-time counters use the migration-005 ±1 trigger pattern.

**Dashboards** (reuse the existing `MetricCard`/chart shells): real-time campaign monitor (live funnel sent→delivered→read→click→order, running iROAS, treatment-vs-holdout, opt-out ticker) · lifecycle/RFM board · cohort retention triangle · ROI leaderboard (rank by iROAS + net profit with significance badges) · deliverability health (quality gauge, tier headroom, opt-out trend). Home metrics become **Attributed Revenue · Incremental Revenue · Net ROI (hidden if not significant) · Spend · Repeat Rate** + a deliverability pill. *(MVP = one ROI screen + the pill; the rest defer.)*

**Automated monthly CFO report** (PDF + in-app + WhatsApp summary): headline incremental-revenue + net-ROI with confidence level; revenue by attribution method (deterministic share called out); incrementality proof ("we held back N customers; treatment beat control by X"); **F&B operational savings** (aggregator commission saved, RTO reduction, reviews added, repeat-rate lift vs holdout); top/bottom-3 campaigns by net profit with an AI "why"; deliverability scorecard; next-month plan ranked by expected incremental profit. **Hard rule: never show open/read rates or a bare "X× ROI" without the holdout caveat.**

**Alerting** (`/api/analytics/alerts/cron`, fires via the automation engine): campaign iROAS<1.0 after 30% delivered → pause offer; quality→YELLOW or delivery<90% → throttle, **RED → auto-halt marketing (the one auto-action needing no human — protecting the number is always safe)**; opt-out>1% → auto-pause; churn spike → suggest win-back; attribution drought <50%/7d → flag broken ingestion (loud + early).

---

## 7. The fully-automated runtime — what runs when

- **On webhook (reactive, sub-second, never blocks Meta's 200-ack):** raw body → DLQ; inbound → dedupe/resolve contact, refresh `last_inbound_at` (24h free window) + CTWA referral (72h free window) → STOP/START consent → Haiku intent classify (fire-and-forget) → lifecycle journeys (cart, order/delivery, review, keyword) → flow `http_fetch` AI replies inside the free window. Delivery/read status → mirror into `campaign_sends`, stamp cost, advance attribution.
- **1-min cron:** drain per-contact waits; **paced queue worker** claims `MESSAGES_PER_TICK` (derived from tier × quality; RED = 0), jitters, retries with backoff, dead-letters terminal failures.
- **5-min cron:** stale flow-run sweep; **the cohort/batch trigger** — due campaigns → approval gate → resolve segment → `evaluateSend` filter → holdout split → materialize `campaign_sends` + `message_jobs` (stamped to the send-window start in outlet tz).
- **15/30-min cron:** refresh MVs; evaluate guardrail rules (auto-pause/throttle/halt).
- **Nightly 02:00 outlet-tz (idempotent, lock-guarded):** `recompute_customer_metrics()` (RFM/CLV/churn/favorite-items/`is_messageable`/cadence) → segment materializer → assign holdout buckets → reorder/lapse/occasion sweeps → propensity + send-time re-score → attribution finalization + campaign ROI rollup → exemplar rebuild. Monthly: CFO report snapshot.
- **Human-in-the-loop — exactly 3 gates** (everything else autonomous): new template copy (must be Meta-approved before it can send/win), large broadcasts (>2,000 recipients or over budget), deep offers (coupon breaching the margin floor). **Quality-protective auto-pause is NOT gated** — protecting the number is always safe.

---

## 8. ROI optimization principles (the levers that actually matter)

**The 5 highest-leverage moves:**
1. **Exploit the free windows ruthlessly.** Route every order/delivery/reservation/reply through the 24h CS window and 72h CTWA window; reserve paid MARKETING only for genuine promos to high-propensity At-Risk segments. This single lever separates 3–5× ROI from negative. Make the free-window router work *first*.
2. **Holdout-measured incrementality on every paid play**, with the discount netted only on *incremental* conversions. The difference between "200 ordered!" (vanity, maybe value-destroying) and "₹X net of cost and discount vs control."
3. **Never discount the would-buy-anyway.** The margin-floor guard + "suppress discount for high-propensity / recent buyers" is among the highest-leverage rules — one over-discounted promo to loyal regulars can erase a thin-margin month.
4. **COD-confirm / RTO reduction (IN)** — the most defensible hard-money play, nearly free to run. Arguably automation #1.
5. **Deliverability as a survival metric**, with auto-halt the only un-gated automation, frequency caps DB-backed and conservative (2/wk). At one outlet, over-messaging to chase short-term orders is the #1 way owners self-immolate their channel.

**Vanity to resist at one low-volume outlet:** AI copy-gen, NL→segment, bandits, cohort triangles, the 1% global holdout, smart-send-time ML. None move the needle yet; all burn build weeks.

---

## 9. Data reality — the Day-1 truth and the bootstrap loop

**Realistic Day-1 state:** zero clean opt-in list, no event stream, a POS the owner may not easily export, and possibly an aggregator (Zomato/Swiggy/Talabat) that **masks customer phones entirely.** The engine is downstream of the list — so list-building *is* the foundation, ahead of any campaign engine:

- **QR opt-in everywhere** (table tents, bills, packaging, counter): *"Scan for your bill / loyalty / free dessert"* → CTWA → inbound opens the 72h free window → confirm opt-in in-session. Cheapest, fastest, free-window-native list builder.
- **CTWA ads** as the paid acquisition entry — every click opens the 72h all-categories-free window; capture `referral`, attribute, opt-in.
- **POS backfill** (pos/shopify): import historical orders → seed RFM/recency — **but mark backfilled contacts NOT opted-in until they re-permission.** Treat them as utility-only / a single re-permission ask (#16). *Conflating "I have their number from POS" with "I have marketing consent" is the fastest route to a ban.*
- **Aggregator-only:** accept partial blindness. Anonymous orders still count in ROI denominators; lifecycle/cart/COD are dark. The reachable program = QR-opt-in-at-delivery (card in the bag) + review + win-back of opt-ins. The list grows slowly from near-zero no matter how good the engine is — set that expectation.

**Bootstrap timeline:** Week 1 turn on order-confirm + QR/CTWA capture → consented contacts tied to real orders start accumulating. Weeks 2–4 the win-back/promo engine has enough opted-in names for its first holdout-measured paid send. You cannot shortcut this.

---

## 10. Risks & guardrails (one outlet)

| Risk | Severity | Built-in fix |
|---|---|---|
| **Quality ban / number death** (owner blasts the whole list) | Highest | DB-backed freq cap (2 mktg/wk), fatigue mute after 4 unengaged promos, auto-halt on RED (un-gated), **opt-in-only sending — never market POS-backfilled contacts without re-permission**, real >2k approval gate |
| **Discount cannibalization** (paying customers who'd buy anyway) | High | per-campaign holdout (the only honest profit signal) + margin-floor guard + don't-discount-recent-buyers. **Net-of-discount, holdout-measured, or it doesn't count.** |
| **Low volume → meaningless stats** | High | below ~100/arm report **directional only**, fall back to before/after with caveats, **no A/B variants** until ~1k sends; enforce p<0.10/n≥100 and show "insufficient data" honestly |
| **Silent ingestion break zeroes ROI** | Medium | attribution-drought alert (<50% attributed/7d → flag) — loud and early |
| **Owner impatience → over-messaging spiral** | Medium | the 3 approval gates + freq caps guard against the owner's own instincts; lead with free-window wins (confirm/review) so value shows before slow list-building pays off |

---

## 11. Next steps

The plan is build-ready. The fastest path to the outlet seeing money:

1. **Finish repo setup** — add Supabase + Meta creds to `.env.local` (already scaffolded with a generated `ENCRYPTION_KEY`), run the 26 existing migrations, `npm run dev`, connect the outlet's WABA.
2. **Configure the Outlet Profile** (§2) for the specific outlet — type, market, AOV, margin, languages, cuisines.
3. **Build Sprint 0** (§1): migrations `027–030` + consent + webhook extensions + QR/CTWA opt-in capture. *List + events start flowing.*
4. **Build Sprint 1** (§1): queue + worker + `evaluateSend` steps 1–4 + order/COD-confirm + review + (cart-recovery if POS/Shopify). *The free-window wedge that pays for itself.*
5. **Build Sprint 2** (§1): nightly RFM rollup → At-Risk + single-tier win-back with holdout + coupon + the one ROI screen. *Prove net-positive paid ROI, then scale into §4–§6.*

**To start building, I need from you:** (a) the outlet's **type + market + rough AOV + margin** (to set the profile and pick the right lead plays), and (b) its **data source** — own website/Shopify, a POS (which one — Petpooja/Posist/other), or aggregator-only/walk-in (this decides whether cart-recovery and deterministic attribution are even possible on Day 1).

I can begin with **Sprint 0** (the migrations + webhook extensions + consent + opt-in capture) on your word.
