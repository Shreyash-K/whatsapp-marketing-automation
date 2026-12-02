-- ============================================================
-- 029_consent.sql — F&B Marketing Expert: opt-in consent + suppression
--
-- The legal + deliverability gate. A phone number captured at the
-- Petpooja bill is NOT WhatsApp marketing consent — sending marketing
-- to a non-opted-in "owned" list is the fastest route to blocks ->
-- quality-rating collapse -> a dead number. So qualification is gated
-- on VALID OPT-IN, not contact count.
--
--   consent_log  — append-only audit (every opt_in / opt_out with its
--                  source + the exact text shown). Legally load-bearing;
--                  never updated, only inserted.
--   suppression  — fast O(1) do-not-contact set the send-gate reads.
--
-- The derived "is this contact messageable right now" boolean lives on
-- customer_metrics (migration 030), recomputed from the latest log
-- event minus any suppression row.
--
-- Idempotent — safe to run multiple times.
-- ============================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'consent_event_enum') THEN
    CREATE TYPE consent_event_enum AS ENUM ('opt_in', 'opt_out');
  END IF;
END $$;

-- ============================================================
-- CONSENT_LOG — append-only
--
-- source e.g. 'qr_table' | 'qr_bill' | 'ctwa' | 'inbound_keyword' |
-- 'csv_import_repermission' | 'whatsapp_stop'. consent_text records
-- exactly what the customer agreed to (PDPL/DPDP evidence).
-- ============================================================
CREATE TABLE IF NOT EXISTS consent_log (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  -- SET NULL on contact delete so the audit trail survives.
  contact_id    UUID REFERENCES contacts(id) ON DELETE SET NULL,
  event         consent_event_enum NOT NULL,
  source        TEXT NOT NULL,
  consent_text  TEXT,
  captured_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_consent_log_contact
  ON consent_log(contact_id, captured_at DESC) WHERE contact_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_consent_log_account
  ON consent_log(account_id, captured_at DESC);

ALTER TABLE consent_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS consent_log_select ON consent_log;
DROP POLICY IF EXISTS consent_log_insert ON consent_log;
CREATE POLICY consent_log_select ON consent_log FOR SELECT
  USING (is_account_member(account_id));
-- Append-only for clients: insert allowed (agent+), no update/delete
-- policy so the audit trail is immutable from the UI. Server paths use
-- the service role.
CREATE POLICY consent_log_insert ON consent_log FOR INSERT
  WITH CHECK (is_account_member(account_id, 'agent'));

-- ============================================================
-- SUPPRESSION — fast do-not-contact set
--
-- One row per suppressed contact. reason e.g. 'opt_out' | 'hard_bounce'
-- | 'complaint' | 'manual'. UNIQUE(account_id, contact_id) so an
-- upsert flips a contact to suppressed in one statement.
-- ============================================================
CREATE TABLE IF NOT EXISTS suppression (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  contact_id    UUID NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
  reason        TEXT NOT NULL DEFAULT 'opt_out',
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (account_id, contact_id)
);

CREATE INDEX IF NOT EXISTS idx_suppression_account ON suppression(account_id);

ALTER TABLE suppression ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS suppression_select ON suppression;
DROP POLICY IF EXISTS suppression_modify ON suppression;
CREATE POLICY suppression_select ON suppression FOR SELECT
  USING (is_account_member(account_id));
CREATE POLICY suppression_modify ON suppression FOR ALL
  USING (is_account_member(account_id, 'agent'))
  WITH CHECK (is_account_member(account_id, 'agent'));
