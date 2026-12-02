-- ============================================================
-- 027_outlet_profile.sql — F&B Marketing Expert: the Outlet Profile
--
-- One row per account = one F&B outlet. This is the single config
-- that specializes the whole marketing system (which segments,
-- campaigns, cadences, offers, quiet-hours, cost-model and discount
-- depth are active) by outlet_type × market × data_source × margin.
--
-- wacrm is already single-tenant: account_id (migration 017) is the
-- tenancy key, and whatsapp_config UNIQUE(account_id) means one
-- WhatsApp number per account. We add NO client_id layer — every new
-- table in 027-040 carries account_id and reuses is_account_member().
--
-- Money is stored in MINOR UNITS (paise/fils) as BIGINT everywhere in
-- 027-040: integer math is exact for ROI sums and there is one
-- currency per account (accounts.default_currency, migration 021).
--
-- Idempotent — safe to run multiple times.
-- ============================================================

-- ============================================================
-- TYPES
-- ============================================================
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'outlet_type_enum') THEN
    CREATE TYPE outlet_type_enum AS ENUM
      ('dine_in', 'cloud_kitchen', 'cafe', 'qsr', 'd2c_food', 'bakery_dessert');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'outlet_market_enum') THEN
    CREATE TYPE outlet_market_enum AS ENUM ('IN', 'AE', 'SA');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'data_source_enum') THEN
    CREATE TYPE data_source_enum AS ENUM
      ('pos', 'shopify', 'aggregator_only', 'manual_csv', 'walk_in', 'ctwa');
  END IF;
END $$;

-- ============================================================
-- OUTLET_PROFILE
--
-- account_id is the PK (one profile per outlet/account). Settings-
-- class: any member may read; admins+ may change (mirrors the
-- whatsapp_config / tags policy tier in 017).
-- ============================================================
CREATE TABLE IF NOT EXISTS outlet_profile (
  account_id        UUID PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  outlet_name       TEXT NOT NULL,
  outlet_type       outlet_type_enum   NOT NULL DEFAULT 'dine_in',
  market            outlet_market_enum NOT NULL DEFAULT 'IN',
  -- A SET, not a single value: most outlets have several at once
  -- (a buffet on Petpooja = {pos, walk_in, ctwa}; the POS feed is a
  -- scheduled CSV export, not a live webhook — see ingestion notes).
  data_sources      data_source_enum[] NOT NULL DEFAULT '{pos,walk_in,ctwa}',
  -- Mirrors accounts.default_currency; copied here so the send-gate
  -- and cost-model read one row. ISO-4217-shaped, no FX.
  currency          TEXT NOT NULL DEFAULT 'INR' CHECK (currency ~ '^[A-Z]{3}$'),
  timezone          TEXT NOT NULL DEFAULT 'Asia/Kolkata',

  -- Average value of one BILL/visit in minor units (e.g. 35000 = ₹350).
  -- For a buffet this is the per-cover price; group bills aggregate covers.
  avg_order_value_minor   BIGINT NOT NULL DEFAULT 35000,
  -- Gross contribution margin in basis points (2000 = 20%). Buffets run
  -- thin: discount depth is capped at (margin_bps - min_retained_margin_bps),
  -- which for a buffet is intentionally near-zero — offers must be free
  -- high-margin add-ons (mocktail/dessert) or daypart price tiers, never
  -- a % off the buffet plate.
  margin_bps              INT NOT NULL DEFAULT 2000 CHECK (margin_bps BETWEEN 0 AND 10000),
  min_retained_margin_bps INT NOT NULL DEFAULT 1500,

  cuisines          TEXT[] NOT NULL DEFAULT '{}',
  -- BCP-47 tags; first = primary template language.
  languages         TEXT[] NOT NULL DEFAULT '{en}',

  -- Dayparts in outlet-local time; powers dead-hour fill + send-time gating.
  -- e.g. {"weekday_lunch":["12:00","15:30"],"dinner":["19:00","23:00"]}
  service_windows   JSONB NOT NULL DEFAULT '{}',
  quiet_hours       JSONB NOT NULL DEFAULT '{"start":"21:30","end":"10:00"}',

  -- Deliverability guardrails the send-gate reads (mirrored here so the
  -- gate needs one row). A destination buffet is visited rarely, so the
  -- default marketing cap is conservative.
  max_marketing_msgs_per_contact_per_week INT NOT NULL DEFAULT 1,
  global_holdout_pct      NUMERIC NOT NULL DEFAULT 0.10
    CHECK (global_holdout_pct >= 0 AND global_holdout_pct < 1),

  -- RFM / lapse / attribution tuning as JSONB so re-tuning needs no
  -- migration. Lapse windows below are BUFFET-calibrated (a destination
  -- visit recurs every ~4-10 weeks, far slower than a cafe).
  rfm_thresholds      JSONB NOT NULL DEFAULT '{"mode":"quintile","min_n_for_quintile":50}',
  lapse_days          JSONB NOT NULL DEFAULT '{"warn":56,"lapsed":112,"churn":168,"lost":240}',
  attribution_windows JSONB NOT NULL DEFAULT '{"coupon_d":14,"click_window_h":72,"time_window_h":48}',

  config            JSONB NOT NULL DEFAULT '{}',
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE outlet_profile ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS outlet_profile_select ON outlet_profile;
DROP POLICY IF EXISTS outlet_profile_modify ON outlet_profile;
CREATE POLICY outlet_profile_select ON outlet_profile FOR SELECT
  USING (is_account_member(account_id));
CREATE POLICY outlet_profile_modify ON outlet_profile FOR ALL
  USING (is_account_member(account_id, 'admin'))
  WITH CHECK (is_account_member(account_id, 'admin'));

DROP TRIGGER IF EXISTS set_updated_at ON outlet_profile;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON outlet_profile
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
