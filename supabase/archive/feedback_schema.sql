-- ARCHIVED (issue #26). This file was hand-run on production and is now
-- part of supabase/migrations/20261206000000_remote_schema.sql: never run
-- it again. Schema changes are migration files now (see "Database" in the
-- README). The run guide below is history. To check a rule today, run a
-- *_verify.sql script against the local stack after `supabase db reset`,
-- never production, with the seeded users as its user ids:
--   userA 00000000-0000-0000-0000-00000000000a
--   userB 00000000-0000-0000-0000-00000000000b
-- supporters is covered by supabase/tests/supporters_test.sql
-- (`supabase test db`).
--
CREATE TABLE feedback (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  type        TEXT NOT NULL CHECK (type IN ('bug_report', 'feature_request', 'general', 'card_report')),
  description TEXT CHECK (char_length(description) <= 1000),
  card_id     TEXT,
  app_version TEXT,
  platform    TEXT,
  status      TEXT NOT NULL DEFAULT 'new'
              CHECK (status IN ('new', 'reviewed', 'in_progress', 'resolved', 'closed')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- If you've already deployed the earlier schema, run these migrations instead:
-- ALTER TABLE feedback DROP CONSTRAINT feedback_type_check;
-- ALTER TABLE feedback ADD  CONSTRAINT feedback_type_check
--   CHECK (type IN ('bug_report', 'feature_request', 'general', 'card_report'));
-- ALTER TABLE feedback ADD COLUMN IF NOT EXISTS card_id TEXT;

CREATE INDEX idx_feedback_user   ON feedback(user_id);
CREATE INDEX idx_feedback_status ON feedback(status, created_at DESC);

ALTER TABLE feedback ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can insert own feedback"
  ON feedback FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can read own feedback"
  ON feedback FOR SELECT TO authenticated
  USING (auth.uid() = user_id);
