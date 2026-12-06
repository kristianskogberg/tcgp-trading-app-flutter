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
-- supporters: one place that says whether a player is a Supporter and where
-- it came from (issue #14, see CONTEXT.md).
--
-- Adds:
--   supporters                  one row per Supporter: the source and when it
--                               was granted. Private: a player reads only
--                               their own row, so other players can't tell
--                               who paid. Clients can never write it.
--   grant_supporter()           makes a player a Supporter. Keeps the first
--                               source: a player who already is one keeps
--                               theirs.
--   revoke_purchase_supporter() takes Supporter away after a refund, only
--                               when it came from a purchase.
-- The two functions run only server-side: the RevenueCat webhook (#16), the
-- beta reward and the launch offer grants (#20), or admin SQL. Supporter
-- perks check this table only.
--
-- Hand-run in the Supabase SQL editor.
--
-- Run guide
-- 1. Paste this whole file into the SQL editor and run it. It runs in one
--    transaction, so if anything fails nothing is changed. Running it again
--    is safe.
-- 2. Open supabase/archive/supporters_verify.sql, put two user ids in it as the file
--    says, and run it. It checks every rule as both users and rolls
--    everything back. Expect one result row reading
--    "supporters: all checks passed".

BEGIN;

-- 1. Supporters --------------------------------------------------------------
-- A player's Supporter row goes when they delete their account.
CREATE TABLE IF NOT EXISTS public.supporters (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  source TEXT NOT NULL
    CHECK (source IN ('purchase', 'beta', 'launch_offer')),
  granted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- A player reads only their own row. No client insert, update or delete:
-- only the SECURITY DEFINER functions below, edge functions using the
-- service role, and admin SQL write it.
ALTER TABLE public.supporters ENABLE ROW LEVEL SECURITY;
-- An earlier draft let every signed-in player read every row.
DROP POLICY IF EXISTS "Signed-in players see supporters" ON public.supporters;
DROP POLICY IF EXISTS "Users see own supporter status" ON public.supporters;
CREATE POLICY "Users see own supporter status" ON public.supporters
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());
REVOKE ALL ON public.supporters FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.supporters TO authenticated;

-- 2. Granting ---------------------------------------------------------------
-- Makes p_user_id a Supporter from p_source. A player who already is one
-- keeps their first source and granted_at (buying anyway is a tip).
-- Returns true when this call made them a Supporter.
CREATE OR REPLACE FUNCTION public.grant_supporter(
  p_user_id UUID,
  p_source TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO supporters (user_id, source)
  VALUES (p_user_id, p_source)
  ON CONFLICT (user_id) DO NOTHING;
  RETURN FOUND;
END;
$$;

-- 3. Revoking ---------------------------------------------------------------
-- After a refund of a purchase. Supporter from the beta reward or the launch
-- offer is never lost. Returns true when this call took it away.
CREATE OR REPLACE FUNCTION public.revoke_purchase_supporter(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  DELETE FROM supporters
  WHERE user_id = p_user_id AND source = 'purchase';
  RETURN FOUND;
END;
$$;

-- Server-side only: never callable by a client.
REVOKE EXECUTE ON FUNCTION public.grant_supporter(UUID, TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.revoke_purchase_supporter(UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.grant_supporter(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.revoke_purchase_supporter(UUID)
  TO service_role;

COMMIT;
