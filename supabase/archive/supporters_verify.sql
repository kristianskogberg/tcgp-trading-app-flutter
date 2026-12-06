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
-- Verifies supporters (see supporters.sql, step 2).
--
-- 1. Find two user ids. Users who signed in anonymously have no email, so
--    look them up by player name:
--      SELECT user_id, player_name FROM public.profiles ORDER BY player_name;
-- 2. Replace PUT-USER-A-ID-HERE and PUT-USER-B-ID-HERE below with them.
--    Don't commit the ids.
-- 3. Run this whole file in the SQL editor. It acts as user A, as the service
--    role and as an anonymous visitor, grants and revokes Supporter for both
--    users, checks each result and ROLLS BACK at the end: nothing is changed.
--    Expect one result row reading "supporters: all checks passed". A failed
--    check shows an error starting "Check failed:" instead.

BEGIN;

SELECT set_config('verify.user_a', 'PUT-USER-A-ID-HERE', true);
SELECT set_config('verify.user_b', 'PUT-USER-B-ID-HERE', true);
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', current_setting('verify.user_a'),
                    'role', 'authenticated')::text,
  true);
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_a UUID := current_setting('verify.user_a')::uuid;
  v_b UUID := current_setting('verify.user_b')::uuid;
  v_rejected BOOLEAN;
  v_result BOOLEAN;
  v_source TEXT;
  v_count INT;
BEGIN
  IF auth.uid() IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'Check failed: not acting as %, put the user ids in', v_a;
  END IF;
  IF v_a = v_b THEN
    RAISE EXCEPTION 'Check failed: user A and user B must be different users';
  END IF;

  -- As user A ===============================================================

  -- A client can't grant or revoke Supporter ------------------------------
  v_rejected := false;
  BEGIN
    PERFORM grant_supporter(v_a, 'purchase');
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client called grant_supporter()';
  END IF;

  v_rejected := false;
  BEGIN
    PERFORM revoke_purchase_supporter(v_a);
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client called revoke_purchase_supporter()';
  END IF;

  -- A client can't write the table itself ---------------------------------
  v_rejected := false;
  BEGIN
    INSERT INTO supporters (user_id, source) VALUES (v_a, 'purchase');
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client made themselves a Supporter';
  END IF;

  -- As the service role =====================================================
  -- Start both users from no Supporter row (as the table owner), then use the
  -- grants the server-side code has.
  RESET ROLE;
  DELETE FROM supporters WHERE user_id IN (v_a, v_b);
  SET LOCAL ROLE service_role;

  -- Only the known sources are accepted -----------------------------------
  v_rejected := false;
  BEGIN
    PERFORM grant_supporter(v_a, 'gift');
  EXCEPTION WHEN check_violation THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: an unknown source was accepted';
  END IF;

  -- The first source is kept ----------------------------------------------
  v_result := grant_supporter(v_b, 'beta');
  IF v_result IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Check failed: granting B did not report a new Supporter';
  END IF;
  v_result := grant_supporter(v_b, 'purchase');
  IF v_result IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Check failed: granting B twice reported a new Supporter';
  END IF;
  SELECT source INTO v_source FROM supporters WHERE user_id = v_b;
  IF v_source IS DISTINCT FROM 'beta' THEN
    RAISE EXCEPTION 'Check failed: B''s source became %', v_source;
  END IF;

  -- A refund takes away only Supporter from a purchase --------------------
  -- Each revoke runs in its own statement: a query that called it and also
  -- read supporters would still see the row as it was before the delete.
  v_result := revoke_purchase_supporter(v_b);
  IF v_result IS DISTINCT FROM false
     OR NOT EXISTS (SELECT 1 FROM supporters WHERE user_id = v_b) THEN
    RAISE EXCEPTION 'Check failed: a refund took away B''s beta Supporter';
  END IF;

  PERFORM grant_supporter(v_a, 'purchase');
  v_result := revoke_purchase_supporter(v_a);
  IF v_result IS DISTINCT FROM true
     OR EXISTS (SELECT 1 FROM supporters WHERE user_id = v_a) THEN
    RAISE EXCEPTION 'Check failed: a refund kept A''s purchase Supporter';
  END IF;

  -- A is a Supporter again for the read checks below.
  PERFORM grant_supporter(v_a, 'launch_offer');

  -- Back as user A ==========================================================
  SET LOCAL ROLE authenticated;
  IF auth.uid() IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'Check failed: could not switch back to user A';
  END IF;

  -- A player sees their own Supporter row --------------------------------
  SELECT source INTO v_source FROM supporters WHERE user_id = v_a;
  IF v_source IS DISTINCT FROM 'launch_offer' THEN
    RAISE EXCEPTION 'Check failed: A sees their own source as %', v_source;
  END IF;

  -- ...and no one else's: paying is private --------------------------------
  SELECT count(*) INTO v_count FROM supporters WHERE user_id <> v_a;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Check failed: A can see % other Supporters', v_count;
  END IF;

  -- A client can't change or remove even their own row --------------------
  v_rejected := false;
  BEGIN
    UPDATE supporters SET source = 'purchase' WHERE user_id = v_a;
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client changed a Supporter row';
  END IF;

  v_rejected := false;
  BEGIN
    DELETE FROM supporters WHERE user_id = v_a;
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client removed a Supporter row';
  END IF;

  -- As an anonymous visitor =================================================
  SET LOCAL ROLE anon;
  v_rejected := false;
  BEGIN
    SELECT count(*) INTO v_count FROM supporters;
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: an anonymous visitor read supporters';
  END IF;
END;
$$;

-- Only reached when every check above passed. The SQL editor shows this row
-- as the result; it does not show notices.
SELECT 'supporters: all checks passed' AS result;

ROLLBACK;
