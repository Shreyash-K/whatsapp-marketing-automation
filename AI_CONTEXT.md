# AI_CONTEXT — Biteaze F&B Growth Platform (wacrm fork)

Master context for agents and engineers. Read this first; drill into the linked docs.

## What this repo is

A fork of **wacrm** (Next.js 16.2.6 + React 19.2.4 WhatsApp Business CRM — shared inbox, contacts, broadcasts, automations, visual flows, public API) being repurposed into the **Biteaze F&B Growth Platform**: a WhatsApp-first marketing-automation product for food brands (Reelo-class: CDP, segmentation, campaigns, auto-journeys, loyalty, feedback→reviews, QR capture, referrals) operated **done-for-you** by the Biteaze agency, plus a unique **cross-brand partnership marketing** module. First live client: Donatello's Pizza (buffet, Petpooja POS, India).

**Heed [AGENTS.md](./AGENTS.md):** this Next.js version differs from training data — read `node_modules/next/dist/docs/` before writing framework code.

## The document map (authority order)

1. **[docs/MASTER-BUILD-PLAN.md](./docs/MASTER-BUILD-PLAN.md)** — THE plan. Product definition, locked architecture decisions, complete Firestore domain model, subsystem specs (send engine, send gate, intelligence, loyalty, cross-brand), compliance, UI, Meta ops runbook, phased build sequence with exit gates, owner decisions, named investigations. Implementing agents start at its §11.
2. **[docs/SUPABASE-TO-FIREBASE-REPLATFORM.md](./docs/SUPABASE-TO-FIREBASE-REPLATFORM.md)** — substrate mechanics (Supabase → Firebase swap steps). Its §3 tenancy shape (account=outlet) is **superseded** by the master plan §2.2 (org = brand tenant; outlet/channel sub-entities).
3. **[docs/DONATELLOS-OUTLET-PLAN.md](./docs/DONATELLOS-OUTLET-PLAN.md)** — outlet-1 runbook (buffet economics, Petpooja constraints, campaign playbook).
4. **[docs/public-api.md](./docs/public-api.md)** — public API contract (`/api/v1`, scoped keys).

## Non-negotiable guardrails

- **Firestore:** this app uses the **named database `whatsapp`** on shared project `androidbilling-f801b` (asia-south1). The `(default)` DB is EazePOS **production**. `firebase.json` pins `"database": "whatsapp"` — never remove the pin, never deploy rules/indexes to `(default)`, never omit the databaseId in SDK calls (`src/lib/firebase/{client,admin}.ts` bind it).
- **Money:** integer minor units (paise), `*_minor` fields.
- **Consent:** a phone number on a POS bill is **not** consent. Marketing requires an opt-in event in `consentLog` and no `suppression` row. Every business-initiated send passes `evaluateSend()` (master plan §2.6) — no bypass paths.
- **Margin guardrails:** offers are typed objects; plate discounts beyond `marginBps − minRetainedMarginBps` are structurally blocked (thin-margin buffet doctrine: discount *time* and give *high-margin add-ons*, never % off the plate).
- **Numbers in client decks:** conservative 3–5× ROI band, incremental-vs-holdout framing. Never "98% open rates" / "204× ROI".

## Current status (update this block as phases complete)

- ✅ Firebase foundation scaffolded (config, adapters, SDKs; nothing deployed; Supabase still functional).
- ✅ Research + master plan complete and adversarially reviewed (v1.1, July 2026 — 8-critic review, 83 findings applied).
- ⏳ Phase 0 in progress: `whatsapp` DB provisioning + auth swap + schema freeze (master plan §11).
- ⏳ Meta ops: Business Verification + Tech Provider track not started — **calendar-gated, start immediately** (master plan §10).
- Postgres migrations `001–030` in `supabase/migrations/` remain the schema reference until Phase-1 cleanup deletes them.

## Key architecture facts (for orientation; details in the master plan)

- **Tenancy:** every Firestore doc carries `orgId` (brand = tenant = DPDP fiduciary); `outletId` and `channelId` where applicable; memberships in a top-level `memberships/{uid}_{orgId}` collection; Biteaze staff use an `agencyRole` custom claim. **Contact IDs are peppered HMACs of the phone** (erasure-proof; pepper in Secret Manager) — never embed a raw phone in a doc ID.
- **Send path:** per-channel Cloud Tasks queues (created via Admin API) → HTTP send-worker (OIDC) → Meta Cloud API; marketing frequency is enforced by **slot reservation** (`frequencySlots`), not counters; webhooks land in a dedicated Cloud Run service writing deterministic-ID `webhookEvents` docs processed by 2nd-gen Firestore triggers; statuses merge rank-guarded.
- **Functions deploys:** the Functions workspace uses **codebase id `whatsapp`** (`--only functions:whatsapp`, `wa-*` name prefix) — never a bare `--only functions` on this shared project (EazePOS production functions live on `(default)`).
- **Analytics:** nightly Cloud Functions rollups (`customerMetrics`, `campaignRoi`) — never ad-hoc queries; lifecycle stage *transitions* fire journeys; 10% frozen holdout buckets make ROI honest.
- **WhatsApp economics (India, Jan 2026 ⚠):** marketing ₹0.8631/msg, utility ₹0.115 (free in open 24h window), service free, +18% GST; per-user marketing cap ≈ 2/day ecosystem-wide (error 131049); tiers are portfolio-scoped. Engineer journeys to ride free windows.
