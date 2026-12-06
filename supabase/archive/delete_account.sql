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
-- Atomic account deletion.
--
-- Previously the client issued 4 separate deletes + a delete_user RPC
-- sequentially. A failure mid-way could leave a zombie partial account
-- (auth user gone, cards still around, or vice versa).
--
-- This RPC wraps everything in a single plpgsql block (implicit transaction).
-- If anything throws, Postgres rolls the whole thing back. The client is
-- responsible for calling `await auth.signOut()` AFTER this returns, to
-- clear the local session.
--
-- SECURITY DEFINER so it can delete from auth.users (the caller normally
-- cannot). We verify the caller is only ever deleting themselves.
CREATE OR REPLACE FUNCTION delete_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id UUID := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- App data. ON DELETE CASCADE on auth.users would handle most of this,
  -- but being explicit keeps the intent clear and avoids relying on
  -- cascade semantics if FKs ever change.
  DELETE FROM device_tokens    WHERE user_id = v_user_id;
  DELETE FROM trade_conditions WHERE user_id = v_user_id;
  DELETE FROM user_cards       WHERE user_id = v_user_id;
  -- messages cascade via conversations.ON DELETE CASCADE
  DELETE FROM conversations
    WHERE user_a = v_user_id OR user_b = v_user_id;
  DELETE FROM profiles         WHERE user_id = v_user_id;

  -- Finally remove the auth user. This also cascades to any remaining
  -- rows with ON DELETE CASCADE FKs to auth.users.
  DELETE FROM auth.users WHERE id = v_user_id;
END;
$$;

-- Old RPC kept from an earlier version. The app now calls delete_account().
DROP FUNCTION IF EXISTS delete_user();

REVOKE EXECUTE ON FUNCTION delete_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION delete_account() TO authenticated;
