# Donatello's Pizza — Outlet Runbook (buffet · Petpooja · India)

First live outlet for the Biteaze F&B Marketing Expert system. This is the outlet-specific tailoring of the platform defined in [MASTER-BUILD-PLAN.md](./MASTER-BUILD-PLAN.md).

**Profile:** Donatello's Pizza · unlimited pizza **buffet** (dine-in) · AOV ₹300–400/cover · **thin margins** · POS = **Petpooja** · market India.

---

## 1. Two findings that shape this build

### Petpooja gives you NO real-time dine-in feed
Petpooja's only public API (Online Ordering API v2.1.0) is for aggregators to push orders *into* the POS. Dine-in bills are rung on the restaurant's own POS and **never pushed outbound**; the one callback Petpooja sends carries **status only, no customer PII**. API access is gated/relationship-based. Petpooja also already ships its own CRM + SMS + feedback + loyalty, and WhatsApp comes via marketplace partners (chiefly **Reelo**, 22k+ restaurants).

**→ Ingestion path for Donatello's:** **scheduled CSV export from the Petpooja CRM dashboard** → `wacrm`'s existing CSV importer + dedup → `fnb_orders`. Idempotent re-import via `UNIQUE(account_id, source, external_id)`. The real bottleneck is upstream — **dine-in phone capture is optional** — so **QR opt-in at the table/bill is the primary list-builder, not the POS.**

> **Strategic fork to decide:** (A) *own engine* — Biteaze ingests Petpooja CSV + runs the wacrm fork (full control; the path these docs build). (B) *ride Reelo* — white-label a certified Petpooja+WhatsApp partner and sell the done-for-you strategy/creative layer on top (faster, less control, pay a partner). Default = **A**, consistent with owning the fork; B is a fallback if Petpooja data proves too hard to extract.

### For a thin-margin buffet, never discount the plate
Marginal cost of one extra all-you-can-eat cover is high (they eat to the price), so **20% off the buffet ≈ a 40–50% margin cut; ~30% can go net-negative.** The category leader **Barbeque Nation** proves the right model: **daypart-priced** (₹399–599 weekday lunch → ₹1,100+ weekend dinner) + **points loyalty, never blanket % off.** Real margin lives in **beverages/mocktails/desserts (70–85%)** and in **filling sunk capacity in dead hours.**

**→ The schema enforces this:** `outlet_profile.margin_bps = 2000`, `min_retained_margin_bps = 1500` ⇒ max discount depth ~5%, which structurally blocks plate discounting and forces offers to be **free high-margin add-ons** or **daypart price tiers.**

---

## 2. Outlet Profile preset (run after the account + Supabase exist)

```sql
-- Replace :account_id with Donatello's real accounts.id
INSERT INTO outlet_profile (
  account_id, outlet_name, outlet_type, market, data_sources, currency, timezone,
  avg_order_value_minor, margin_bps, min_retained_margin_bps,
  cuisines, languages, service_windows, quiet_hours,
  max_marketing_msgs_per_contact_per_week, global_holdout_pct,
  lapse_days, attribution_windows
) VALUES (
  :account_id, 'Donatello''s Pizza', 'dine_in', 'IN', '{pos,walk_in,ctwa}', 'INR', 'Asia/Kolkata',
  35000,        -- ₹350 per cover (group bills aggregate covers)
  2000, 1500,   -- thin buffet margin → ~5% max discount depth → no plate discounting
  '{pizza,italian,buffet}', '{en,hi}',
  '{"weekday_lunch":["12:00","15:30"],"dinner":["19:00","23:00"]}',  -- CONFIRM real hours
  '{"start":"21:30","end":"10:00"}',
  1,            -- destination buffet → 1 marketing msg/contact/week max
  0.10,
  '{"warn":56,"lapsed":112,"churn":168,"lost":240}',  -- buffet lapse: 8/16/24/~34 weeks
  '{"coupon_d":14,"click_window_h":72,"time_window_h":48}'
)
ON CONFLICT (account_id) DO UPDATE SET updated_at = NOW();
```

---

## 3. The buffet campaign playbook (what actually runs for Donatello's)

**Lapse windows (buffet = destination visit):** Active ≤ 8 wk · At-risk 8–16 wk · Lapsed 16–24 wk · Dormant 24 wk+.
**Cadence:** ≤ 1 marketing broadcast/contact/week; triggered 1:1 (review, birthday, win-back, confirmations) are free-window/utility → send liberally.
**Golden rule:** discount *time* (dead dayparts) and give away *high-margin attach* — **never** % off the buffet plate.

| Play | Sprint | Channel (cost) | Offer (margin-safe) | Why it wins for a buffet |
|---|---|---|---|---|
| **QR opt-in capture** (table tents, bill, counter) | 0 | free (CTWA/inbound) | "Scan → join VIP club, free dessert on next visit" | The list-builder. POS phone capture is optional; this is how you get *consented* contacts |
| **Post-visit feedback → Google review** | 1 | UTILITY/free | none (or next-visit dessert) | Reviews drive discovery → footfall; ≤3★ routes to private apology + manager alert |
| **Thank-you + visit-loyalty stamp** | 1 | UTILITY/free | stamp toward 5th-visit free **dessert/mocktail** | Builds frequency; reward is high-margin attach, never the plate |
| **Reservation confirm + T-2h reminder** (groups/weekends) | 1 | Flow + UTILITY | none (pre-order beverages) | Manages peak turns at full price; upsell not discount |
| **Dead-hour weekday-lunch fill** ⭐ | 2 | MARKETING (holdout) | a *separate* weekday-lunch buffet **price tier** (a product, not a discount) | #1 ROI: monetizes sunk capacity; can't cannibalize peak |
| **Win-back lapsed (16–24 wk)** | 2 | MARKETING (holdout + coupon) | **free mocktail/dessert** on next *weekday-lunch* visit | Recovers a diner for the cost of one cheap add-on, into a dead daypart |
| **Birthday-group** ⭐ | 2 | MARKETING | "birthday guest eats free with 4+" / free dessert platter | One cheap cover pulls 3–7 full-price covers + their beverages |
| **Beverage/dessert attach nudge** | V1 | UTILITY/free-window | "free mocktail with buffet today" (cost ₹20–30, perceived ₹120) | Highest margin-per-message; fizzy drinks also cut food cost |
| **Festival/occasion group** | V1 | MARKETING (holdout) | occasion bundle (high AOV) | Diwali/weekend group demand at full price |

⭐ = the two flagship plays. Everything is **holdout-measured** (incremental revenue − message cost − discount cost), and the win-back / dead-hour plays carry the per-campaign 10% control.

---

## 4. Build status & next steps

**Done (Sprint 0 schema):** migrations `027` outlet_profile · `028` fnb_events (orders/items/visits, buffet-shaped) · `029` consent + suppression · `030` customer_metrics (buffet RFM). Committed to the working tree, not yet run.

**Next, in order:**
1. **Connect Supabase + Meta creds** in `.env.local`; run migrations `001–030`; `npm run dev`; connect Donatello's WABA.
2. **Petpooja CSV importer** — finalize the column mapping (needs *a sample export*) → ingest into `fnb_orders` + dedup contacts, marking POS-backfilled contacts **not opted-in** until re-permissioned.
3. **QR opt-in flow** — the list-builder (table/bill QR → CTWA → in-session opt-in → `consent_log`).
4. **Sprint 1** — queue + send-gate steps 1–4 + review funnel + visit-loyalty + reservation confirm (free-window wedge).
5. **Sprint 2** — nightly RFM rollup → At-Risk; the two flagship paid plays (dead-hour lunch fill + win-back) with holdout + coupon + one ROI screen. **Gate: incremental − cost − discount > 0 at Green quality.**

**Open inputs needed from the outlet:** real service hours; whether Donatello's also does delivery/takeaway via Petpooja (would re-enable order-confirm plays); a sample Petpooja CSV export; and the strategic A-vs-B fork in §1.
