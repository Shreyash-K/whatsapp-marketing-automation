# wacrm: Supabase → Firebase Re-Platform Plan

**Decision (locked):** keep the `wacrm` Next.js app + its WhatsApp engine; replace **Supabase (Postgres + Auth + Storage + RLS + Realtime)** with **Firebase**, on Biteaze's existing **`androidbilling-f801b`** project ("Biteaze", the EazePOS backend). Standalone for now; integrate with EazePOS data later.

The marketing **design** built earlier (Outlet Profile, F&B segments, campaign playbook, holdout/attribution, buffet economics — now consolidated in [MASTER-BUILD-PLAN.md](./MASTER-BUILD-PLAN.md) / [DONATELLOS-OUTLET-PLAN.md](./DONATELLOS-OUTLET-PLAN.md)) is **storage-agnostic and fully survives**. Only the substrate changes; the 4 Postgres migrations (`027`–`030`) become Firestore collections (below).

> **Tenancy supersession (July 2026):** §3's account=outlet collection shape is superseded by [MASTER-BUILD-PLAN.md §2.2/§3](./MASTER-BUILD-PLAN.md): the tenant key is `orgId` (brand), with `outletId`/`channelId` sub-entities and a top-level `memberships` collection. The substrate mechanics in this doc (isolation, auth swap, execution sequence) remain authoritative.

---

## 1. Isolation & safety (the non-negotiable part)

`androidbilling-f801b` is **live** (EazePOS merchants, subscriptions, payroll). Firestore **rules and indexes deploy per-database and replace the whole ruleset**, so wacrm must never share the EazePOS database.

**→ wacrm gets its own named Firestore database: `whatsapp` (Standard edition, `asia-south1`, colocated with EazePOS).**

Guardrails already in the repo:
- [`firebase.json`](../firebase.json) pins `"database": "whatsapp"` — every `firebase deploy --only firestore` targets that DB **only**; it can never touch EazePOS's `(default)` DB, rules, or indexes.
- [`.firebaserc`](../.firebaserc) → project `androidbilling-f801b`.
- No `hosting`/`functions` block in `firebase.json` (nothing else deploys to the shared project from here).
- EazePOS data stays reachable later via the **Admin SDK** (cross-database reads, server-side) for the "integrate later" step.

---

## 2. Substrate mapping

| Supabase (today) | Firebase (target) | Notes |
|---|---|---|
| Postgres tables + SQL | **Firestore** collections (`whatsapp` DB) | No joins → denormalize; foreign keys → stored ids |
| Row-Level Security (RLS) | **Admin SDK server-side** (bypasses rules) + minimal client rules | wacrm is ~all server-side; rules only gate the realtime inbox |
| `service_role` key | **Admin SDK** ([`src/lib/firebase/admin.ts`](../src/lib/firebase/admin.ts)) | The workhorse — all route handlers/actions use it |
| Supabase Auth | **Firebase Auth** + session cookie (the EazePOS pattern) | `signInWithEmailAndPassword` → ID token → server session cookie → `adminAuth.verifySessionCookie` |
| Realtime (`postgres_changes`) | Firestore `onSnapshot` ([`client.ts`](../src/lib/firebase/client.ts)) | Only 4 files: inbox thread, unread, presence, use-realtime |
| Supabase Storage | **Firebase Storage** (or keep media as Meta URLs) | avatars + chat media |
| SQL analytics (RFM, holdout, attribution, MVs) | **Cloud Functions** scheduled rollups → precomputed docs | Firestore can't do `ntile`/joins/window fns — mirror EazePOS's `dailyAnalyticsRollup` |
| Postgres `numeric` money | integer **paise** (`*_minor`) | Already the design; matches EazePOS's `Money` convention |

**Coupling scope (measured):** 23 files import `@supabase`; the seam is 2 files (`src/lib/supabase/{client,server}.ts`); ~20 API routes use the auth gate; **only 4 files use Realtime**. Bounded and incremental.

---

## 3. Firestore data model (`whatsapp` DB)

Top-level collections, each doc carrying `accountId` (the tenant key, = one outlet). Server (Admin SDK) enforces scoping; client rules gate reads by membership. IDs are the old UUIDs where useful.

| wacrm/Postgres | Firestore collection | Scoping / shape |
|---|---|---|
| profiles | `profiles/{uid}` | `{ uid, accountId, role, name, email }` — also the rules membership doc |
| accounts | `accounts/{accountId}` | `{ name, ownerUid, defaultCurrency, … }` |
| contacts | `contacts/{id}` | `accountId`; `phoneNormalized` for dedup (was a Postgres generated col) |
| tags, contact_tags | `tags/{id}` + `tagIds[]` array on contact | denormalize the M:N into an array |
| custom_fields / values | `customFields/{id}` + `customValues` map on contact | embed the map on the contact doc |
| conversations | `conversations/{id}` | `accountId`, `contactId`, denormalized `lastMessage*` |
| messages | `conversations/{cid}/messages/{id}` | **subcollection** under conversation (the natural inbox read) |
| whatsapp_config | `whatsappConfig/{accountId}` | one doc per account; **token encrypted** (reuse AES-256-GCM) |
| message_templates | `templates/{id}` | `accountId` |
| broadcasts / recipients | `broadcasts/{id}` + `broadcasts/{id}/recipients/{cid}` | recipients as subcollection |
| automations / steps / logs / pending | `automations/{id}` (+ `steps[]` embedded), `automationLogs/{id}`, `automationPending/{id}` | steps embedded; pending queue is a query by `runAt` |
| flows / nodes / runs / events | `flows/{id}` (+ `nodes[]` embedded), `flowRuns/{id}` (+ `events[]`) | edges already live in node config |
| pipelines / stages / deals | `pipelines/{id}`, `deals/{id}` | |
| api_keys | `apiKeys/{id}` | hashed key, `accountId`, scopes |

**The F&B layer (migrations 027–030 → Firestore):**
| Postgres | Firestore |
|---|---|
| `outlet_profile` | `outletProfile/{accountId}` — single doc (the config that specializes everything) |
| `fnb_orders` (+ items) | `fnbOrders/{id}` with `items[]` **embedded** (few lines per buffet bill); `accountId`, `contactId?`, `covers`, `daypart`, `*_minor`, `attributed*` |
| `fnb_visits` | `fnbVisits/{id}` |
| `consent_log` | `consentLog/{id}` (append-only) |
| `suppression` | `suppression/{accountId}_{contactId}` (deterministic id = O(1) check) |
| `customer_metrics` | `customerMetrics/{contactId}` — nightly Cloud Function rollup writes this |

Idempotent Petpooja CSV re-import: dedup on `fnbOrders` where `source + externalId` already exists (was the Postgres `UNIQUE` constraint).

---

## 4. Analytics = Cloud Functions, not queries

The whole ROI engine (RFM scoring, holdout incrementality, attribution, cohort retention) was SQL. Firestore can't express it. **Re-home it as scheduled Cloud Functions** (Node, Admin SDK) that read raw docs and write **precomputed** result docs — exactly EazePOS's `dailyAnalyticsRollup` → `analytics_daily` pattern:
- nightly `recomputeCustomerMetrics` → `customerMetrics/*` (RFM, lifecycle, `isMessageable`, holdout bucket)
- `rollupCampaignRoi` → `campaignRoi/{id}` (incremental rev vs holdout, net of cost/discount)
- the send-gate, segment resolution, and dashboards then read precomputed docs (cheap).

These Functions can live in this repo's own `functions/` dir deployed to the project, **or** (cleaner) be added under the EazePOS `eazepos-admin/functions` since that's already wired — a deploy-ownership decision to make when we get there.

---

## 5. Auth (mirror EazePOS)

Firebase Auth (email/password to start; the project already supports phone). Pattern, matching `eazepos-admin`:
1. Browser `signInWithEmailAndPassword` → Firebase ID token.
2. POST token to a Next route → `adminAuth.createSessionCookie` → httpOnly cookie.
3. `middleware.ts` + route handlers → `adminAuth.verifySessionCookie` → resolve `uid` → `profiles/{uid}.accountId`.
4. `accountId` replaces every `auth.uid()`-derived RLS scope.

---

## 6. Incremental execution sequence (non-breaking)

Supabase stays working until each slice is swapped; do not big-bang.
1. **Foundation** ✅ — `firebase.json`/`.firebaserc`/`firestore.rules`/`indexes`, `src/lib/firebase/{client,admin}.ts`, env, SDKs. *(done this turn)*
2. **Provision** — create the `whatsapp` DB; add web config + service account to `.env.local`.
3. **Auth swap** — Firebase Auth + session cookie + `middleware.ts` + the ~20 route guards; a `getAccountContext()` helper replacing the Supabase user/session reads.
4. **Data access, module by module** — a thin `repo` layer over Admin SDK; port contacts → conversations/messages → templates → broadcasts → automations → flows. One module per PR, each verified.
5. **Realtime** — swap the 4 inbox files to `onSnapshot` on `conversations/{id}/messages`.
6. **F&B layer** — create the Firestore collections (§3) + the Petpooja CSV importer + QR opt-in + the nightly metrics Function.
7. **Decommission Supabase** — delete `src/lib/supabase/*`, `supabase/migrations/*`, `@supabase/*` deps, Supabase env.

---

## 7. What I need to proceed (Step 2)

1. **Confirm I can create the `whatsapp` named database** (additive, non-destructive — does not touch `(default)`):
   `npx firebase-tools firestore:databases:create whatsapp --project androidbilling-f801b --location asia-south1 --edition standard`
2. **A Web app registered** on the project (or I register one) → its SDK config for the `NEXT_PUBLIC_FIREBASE_*` vars:
   `npx firebase-tools apps:sdkconfig web --project androidbilling-f801b`
3. **An Admin service-account key** (Project Settings → Service accounts → Generate new private key) → paste into `FIREBASE_SERVICE_ACCOUNT` in `.env.local`. *(Keep it out of git — `.env.local` is already gitignored.)*

Give me the go-ahead on #1 and the creds for #2/#3 and I'll provision the DB and start the **Auth swap** (Step 3).

---

## Status
- ✅ Foundation scaffolded (config, adapters, env, SDKs) — additive, nothing deployed, Supabase untouched and still functional.
- ⏳ `whatsapp` DB not yet created (awaiting go-ahead).
- ⏳ The Postgres F&B migrations `027`–`030` remain as the schema reference; they'll be superseded by the Firestore collections in §3 (removed in Step 7).
