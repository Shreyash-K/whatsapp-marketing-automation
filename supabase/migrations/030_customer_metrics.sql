-- ============================================================
-- 030_customer_metrics.sql — F&B Marketing Expert: the per-contact rollup
--
-- One typed row per contact, recomputed nightly (the rollup function +
-- segment materializer land in migration 033). This is the table the
-- send-gate, segmentation, and targeting read — kept separate from the
-- untyped custom_fields EAV store (001) so RFM math is real numeric
-- comparison, not lexical TEXT compare.
--
-- BUFFET-tuned: a buffet is a destination visit (every ~4-10 weeks),
-- so recency/lifecycle thresholds come from outlet_profile.lapse_days,
-- and we track group size (avg_covers) and beverage_attach_rate because
-- the buffet's profit lever is group footfall + high-margin attach, not
-- per-plate spend.
--
-- Idempotent — safe to run multiple times.
-- ============================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'lifecycle_stage_enum') THEN
    CREATE TYPE lifecycle_stage_enum AS ENUM
      ('lead', 'new', 'active', 'at_risk', 'lapsed', 'dormant', 'lost');
  END IF;
END $$;

-- ============================================================
-- CUSTOMER_METRICS — keyed on contact_id (1:1 with contacts)
-- ============================================================
CREATE TABLE IF NOT EXISTS customer_metrics (
  contact_id        UUID PRIMARY KEY REFERENCES contacts(id) ON DELETE CASCADE,
  account_id        UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,

  -- Recency / Frequency / Monetary base facts.
  first_order_at    TIMESTAMPTZ,
  last_order_at     TIMESTAMPTZ,
  last_engaged_at   TIMESTAMPTZ,            -- max(last_order_at, latest fnb_visits)
  order_count       INT NOT NULL DEFAULT 0,
  total_spend_minor BIGINT NOT NULL DEFAULT 0,
  aov_minor         BIGINT NOT NULL DEFAULT 0,
  recency_days      INT,                    -- days since last_engaged_at

  -- Buffet-specific signal.
  avg_covers           NUMERIC(6,2) NOT NULL DEFAULT 0,   -- group size → group-offer targeting
  beverage_attach_rate NUMERIC(5,4) NOT NULL DEFAULT 0,   -- bev spend / total → upsell propensity
  favorite_daypart     TEXT,                              -- push fill-offers to the OPPOSITE daypart

  -- RFM scores 1-5 (quintile within account, abs-threshold fallback
  -- below outlet_profile.rfm_thresholds.min_n_for_quintile).
  r_score           SMALLINT,
  f_score           SMALLINT,
  m_score           SMALLINT,
  -- Named segment (Champions / Loyal / At-Risk / Hibernating / Lost /
  -- Big Spenders / One-and-Done …). TEXT, not an enum, so segments can
  -- be re-tuned without a migration.
  rfm_segment       TEXT,
  lifecycle_stage   lifecycle_stage_enum NOT NULL DEFAULT 'lead',

  -- 0..1 heuristic now (recency vs typical inter-visit gap); model later.
  churn_risk        NUMERIC(5,4),
  churn_risk_source TEXT NOT NULL DEFAULT 'heuristic',
  -- Margin-based lifetime value in minor units.
  ltv_minor         BIGINT NOT NULL DEFAULT 0,

  favorite_items    JSONB NOT NULL DEFAULT '[]',
  -- Birthday / anniversary for the highest-ROI buffet play (groups).
  next_occasion_at  DATE,

  -- The single boolean the send-gate reads: latest consent = opt_in AND
  -- not in suppression. Denormalized cache of the 029 tables.
  is_messageable    BOOLEAN NOT NULL DEFAULT FALSE,

  -- Stable 0-99 hash bucket for the program-level (global) holdout.
  -- Set once, frozen; buckets < global_holdout_pct*100 never get marketing.
  holdout_bucket    SMALLINT,

  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customer_metrics_account
  ON customer_metrics(account_id);
-- Hot path for segment resolution + the send-gate audience build.
CREATE INDEX IF NOT EXISTS idx_customer_metrics_account_stage
  ON customer_metrics(account_id, lifecycle_stage) WHERE is_messageable = TRUE;
CREATE INDEX IF NOT EXISTS idx_customer_metrics_account_segment
  ON customer_metrics(account_id, rfm_segment);

ALTER TABLE customer_metrics ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS customer_metrics_select ON customer_metrics;
DROP POLICY IF EXISTS customer_metrics_modify ON customer_metrics;
CREATE POLICY customer_metrics_select ON customer_metrics FOR SELECT
  USING (is_account_member(account_id));
-- Written only by the nightly rollup (service role). Agents may correct.
CREATE POLICY customer_metrics_modify ON customer_metrics FOR ALL
  USING (is_account_member(account_id, 'agent'))
  WITH CHECK (is_account_member(account_id, 'agent'));

DROP TRIGGER IF EXISTS set_updated_at ON customer_metrics;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON customer_metrics
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
