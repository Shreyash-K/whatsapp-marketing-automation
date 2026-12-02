-- ============================================================
-- 028_fnb_events.sql — F&B Marketing Expert: the order/visit spine
--
-- The transactional grain every other subsystem (RFM, segments,
-- holdout/attribution, ROI) reads from. For a dine-in BUFFET an
-- "order" is a BILL / VISIT: covers (no_of_persons), daypart, and a
-- beverage/dessert attach split — because for a thin-margin buffet
-- the margin lives in attach + dead-hour capacity fill, not the plate.
--
-- Ingestion (Petpooja reality): Petpooja's public API does not push
-- dine-in bills with customer PII outbound. The practical feed is a
-- SCHEDULED CSV EXPORT from the Petpooja CRM dashboard, ingested via
-- wacrm's existing CSV import + dedupe (src/lib/contacts/dedupe.ts)
-- into contacts, and bills mapped into fnb_orders. (account_id, source,
-- external_id) UNIQUE makes re-importing the same export idempotent.
--
-- Money in MINOR UNITS (BIGINT). contact_id is NULLABLE so anonymous
-- walk-in bills (no phone captured) still count in ROI denominators
-- even though they are unreachable.
--
-- Idempotent — safe to run multiple times.
-- ============================================================

-- ============================================================
-- TYPES
-- ============================================================
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'fnb_order_type_enum') THEN
    CREATE TYPE fnb_order_type_enum AS ENUM ('dine_in', 'delivery', 'takeaway');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'fnb_item_category_enum') THEN
    -- beverage/dessert/addon are broken out from food so attach-rate and
    -- attach-margin (the buffet's real profit lever) are queryable.
    CREATE TYPE fnb_item_category_enum AS ENUM
      ('buffet', 'food', 'beverage', 'dessert', 'addon', 'other');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'fnb_visit_type_enum') THEN
    CREATE TYPE fnb_visit_type_enum AS ENUM
      ('qr_scan', 'reservation', 'review_left', 'birthday_signup', 'ctwa_lead', 'walk_in');
  END IF;
END $$;

-- ============================================================
-- FNB_ORDERS — one row per bill/visit
-- ============================================================
CREATE TABLE IF NOT EXISTS fnb_orders (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id        UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  -- SET NULL (not CASCADE) so deleting a contact never erases the bill
  -- history that ROI is computed from (mirrors migration 004's pattern).
  contact_id        UUID REFERENCES contacts(id) ON DELETE SET NULL,

  -- Provenance + idempotency. source e.g. 'petpooja_csv' | 'manual' |
  -- 'shopify'; external_id = the POS bill/invoice number.
  source            TEXT NOT NULL DEFAULT 'manual',
  external_id       TEXT,

  order_type        fnb_order_type_enum NOT NULL DEFAULT 'dine_in',
  -- Number of covers on the bill (Petpooja no_of_persons). Drives
  -- group-size segmentation and per-cover economics.
  covers            INT NOT NULL DEFAULT 1 CHECK (covers >= 0),
  -- Derived at ingest from placed_at + outlet_profile.service_windows,
  -- e.g. 'weekday_lunch' | 'weekend_dinner'. The daypart-fill plays
  -- target the opposite of a contact's usual daypart.
  daypart           TEXT,

  -- Money split so ROI can net discount cost separately and prove the
  -- bill cleared the margin floor. beverage_amount_minor isolates the
  -- high-margin attach.
  gross_amount_minor    BIGINT NOT NULL DEFAULT 0,
  discount_amount_minor BIGINT NOT NULL DEFAULT 0,
  net_amount_minor      BIGINT NOT NULL DEFAULT 0,
  beverage_amount_minor BIGINT NOT NULL DEFAULT 0,
  -- Optional estimated contribution (net - food cost) when known.
  est_margin_minor      BIGINT,
  currency          TEXT NOT NULL DEFAULT 'INR' CHECK (currency ~ '^[A-Z]{3}$'),

  placed_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- Filled by the attribution resolver (migration 037). Kept here so a
  -- bill carries its own attribution without a join.
  attributed_campaign_id UUID,
  attributed_send_id     UUID,
  attribution_method     TEXT,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Re-importing the same Petpooja export must not duplicate bills.
CREATE UNIQUE INDEX IF NOT EXISTS idx_fnb_orders_idempotent
  ON fnb_orders(account_id, source, external_id)
  WHERE external_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_fnb_orders_account_placed
  ON fnb_orders(account_id, placed_at DESC);
CREATE INDEX IF NOT EXISTS idx_fnb_orders_contact
  ON fnb_orders(contact_id) WHERE contact_id IS NOT NULL;

ALTER TABLE fnb_orders ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fnb_orders_select ON fnb_orders;
DROP POLICY IF EXISTS fnb_orders_modify ON fnb_orders;
CREATE POLICY fnb_orders_select ON fnb_orders FOR SELECT
  USING (is_account_member(account_id));
-- Ingestion runs server-side via the service role (bypasses RLS).
-- Operators (agent+) may correct rows from the UI.
CREATE POLICY fnb_orders_modify ON fnb_orders FOR ALL
  USING (is_account_member(account_id, 'agent'))
  WITH CHECK (is_account_member(account_id, 'agent'));

-- ============================================================
-- FNB_ORDER_ITEMS — line grain (powers favorite_items + attach split)
-- ============================================================
CREATE TABLE IF NOT EXISTS fnb_order_items (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id      UUID NOT NULL REFERENCES fnb_orders(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  category      fnb_item_category_enum NOT NULL DEFAULT 'food',
  quantity      NUMERIC(10,2) NOT NULL DEFAULT 1,
  unit_price_minor BIGINT NOT NULL DEFAULT 0,
  line_total_minor BIGINT NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_fnb_order_items_order ON fnb_order_items(order_id);

ALTER TABLE fnb_order_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fnb_order_items_select ON fnb_order_items;
DROP POLICY IF EXISTS fnb_order_items_modify ON fnb_order_items;
CREATE POLICY fnb_order_items_select ON fnb_order_items FOR SELECT USING (
  EXISTS (SELECT 1 FROM fnb_orders o WHERE o.id = fnb_order_items.order_id AND is_account_member(o.account_id))
);
CREATE POLICY fnb_order_items_modify ON fnb_order_items FOR ALL USING (
  EXISTS (SELECT 1 FROM fnb_orders o WHERE o.id = fnb_order_items.order_id AND is_account_member(o.account_id, 'agent'))
) WITH CHECK (
  EXISTS (SELECT 1 FROM fnb_orders o WHERE o.id = fnb_order_items.order_id AND is_account_member(o.account_id, 'agent'))
);

-- ============================================================
-- FNB_VISITS — engagement footfall WITHOUT a bill
--
-- A buffet diner who scans the table QR, books a table, leaves a
-- review or signs up on their birthday is "recent" even with no bill
-- yet. Keeps recency/lifecycle from going blind to engagement.
-- ============================================================
CREATE TABLE IF NOT EXISTS fnb_visits (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  contact_id    UUID REFERENCES contacts(id) ON DELETE SET NULL,
  visit_type    fnb_visit_type_enum NOT NULL,
  occurred_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  metadata      JSONB NOT NULL DEFAULT '{}',
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_fnb_visits_account_occurred
  ON fnb_visits(account_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_fnb_visits_contact
  ON fnb_visits(contact_id) WHERE contact_id IS NOT NULL;

ALTER TABLE fnb_visits ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fnb_visits_select ON fnb_visits;
DROP POLICY IF EXISTS fnb_visits_modify ON fnb_visits;
CREATE POLICY fnb_visits_select ON fnb_visits FOR SELECT
  USING (is_account_member(account_id));
CREATE POLICY fnb_visits_modify ON fnb_visits FOR ALL
  USING (is_account_member(account_id, 'agent'))
  WITH CHECK (is_account_member(account_id, 'agent'));
