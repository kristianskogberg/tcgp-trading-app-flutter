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
-- trade_completions: let each player mark their own side of an accepted
-- trade proposal as a Completed trade (issue #15, see CONTEXT.md).
--
-- Adds:
--   trade_completions   one row per player who marked a proposal completed.
--                       The beta reward, the launch offer and the launch
--                       metrics count from it.
--   trade_completed     a chat message kind, payload {proposal_message_id},
--                       posted by the player who marked it. Only
--                       complete_trade() posts one.
--   complete_trade()    records the completion, tidies the player's
--                       collection and posts the message in one transaction.
-- It redefines chat_message_is_well_formed() and chat_message_summary() from
-- chat_message_kinds.sql with the new kind; keep the two files in step.
-- lib/chat/chat_message_content.dart reads the new kind.
--
-- Hand-run in the Supabase SQL editor, after chat_message_kinds.sql and
-- save_collection_changes.sql.
--
-- Run guide
-- 1. Paste this whole file into the SQL editor and run it. It runs in one
--    transaction, so if anything fails nothing is changed. Running it again
--    is safe.
-- 2. Open supabase/archive/trade_completions_verify.sql, put two user ids in it as
--    the file says, and run it. It proposes, accepts and completes trades as
--    both users, checks every result and rolls everything back. Expect one
--    result row reading "trade_completions: all checks passed".
-- 3. Redeploy the push function, which now words trade completions:
--      supabase functions deploy push-notification
-- 4. Ship the app build with the Complete trade button. Older builds show a
--    trade completion as an unsupported message.

BEGIN;

-- 1. Completions --------------------------------------------------------------
-- No foreign key to messages: a completion still counts for the player after
-- the other player deletes their account and the conversation with it. A
-- player's own completions go when they delete their account.
CREATE TABLE IF NOT EXISTS public.trade_completions (
  proposal_message_id UUID NOT NULL,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  completed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (proposal_message_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_trade_completions_user
  ON public.trade_completions(user_id);
CREATE INDEX IF NOT EXISTS idx_trade_completions_completed_at
  ON public.trade_completions(completed_at);

-- Players read their own completions. Only complete_trade() writes them.
ALTER TABLE public.trade_completions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users see own trade completions"
  ON public.trade_completions;
CREATE POLICY "Users see own trade completions" ON public.trade_completions
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());
REVOKE ALL ON public.trade_completions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.trade_completions TO authenticated;

-- 2. The trade_completed message kind ----------------------------------------
-- Same as chat_message_kinds.sql, plus trade_completed.
CREATE OR REPLACE FUNCTION public.chat_message_is_well_formed(
  p_kind TEXT,
  p_content TEXT,
  p_payload JSONB
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  -- COALESCE: a CHECK passes on NULL, so never return NULL.
  SELECT COALESCE(CASE p_kind
    WHEN 'text' THEN
      p_payload IS NULL
      AND char_length(p_content) BETWEEN 1 AND 100
    WHEN 'trade_proposal' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY[
        'offer_card_id', 'offer_language', 'receive_card_id',
        'receive_language', 'status'])
      AND p_payload ->> 'status' IN ('pending', 'accepted', 'denied')
    WHEN 'trade_result' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY[
        'proposal_message_id', 'outcome', 'offer_card_id', 'receive_card_id'])
      AND p_payload ->> 'outcome' IN ('accepted', 'denied')
    WHEN 'trade_completed' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY['proposal_message_id'])
    WHEN 'friend_id' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY['friend_id'])
      AND p_payload ->> 'friend_id' ~ '^[0-9]{1,16}$'
    ELSE false
  END, false);
$$;

-- Re-add the check so it is validated against the new definition.
ALTER TABLE public.messages DROP CONSTRAINT IF EXISTS messages_well_formed;
ALTER TABLE public.messages
  ADD CONSTRAINT messages_well_formed
  CHECK (public.chat_message_is_well_formed(kind, content, payload));

-- Clients still can't insert it: the insert policy in chat_message_kinds.sql
-- only lets them send text, Friend ID shares and pending trade proposals.

-- Same as chat_message_kinds.sql, plus trade_completed.
CREATE OR REPLACE FUNCTION public.chat_message_summary(
  p_kind TEXT,
  p_content TEXT,
  p_payload JSONB
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE p_kind
    WHEN 'text' THEN p_content
    WHEN 'trade_proposal' THEN 'Trade proposal'
    WHEN 'trade_result' THEN
      CASE p_payload ->> 'outcome'
        WHEN 'accepted' THEN 'Trade accepted'
        ELSE 'Trade denied'
      END
    WHEN 'trade_completed' THEN 'Trade completed'
    WHEN 'friend_id' THEN 'Shared Friend ID'
  END;
$$;

-- 3. Completing a trade ------------------------------------------------------
-- A participant of an accepted trade proposal marks their own side as
-- completed, once. Who sent what: the proposer sends offer_card_id in
-- offer_language and receives receive_card_id; the responder sends
-- receive_card_id in receive_language (possibly "any language") and receives
-- offer_card_id.
--
-- p_remove_listing removes the caller's listing of the card they sent, with
-- its trade conditions, if they still list it in the language they sent it
-- (in any language when they sent it in "any language").
-- p_remove_wishlist removes the caller's whole wishlist entry of the card they
-- received, whatever its languages, if they still wishlist it.
-- A removal with nothing to remove is skipped. Removals go through
-- save_collection_changes() (docs/adr/0001-collection-writes-via-atomic-rpc.md).
--
-- Returns the trade_completed message row.
CREATE OR REPLACE FUNCTION public.complete_trade(
  p_message_id UUID,
  p_remove_listing BOOLEAN,
  p_remove_wishlist BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_proposal messages;
  v_user_a UUID;
  v_user_b UUID;
  v_is_proposer BOOLEAN;
  v_sent_card_id TEXT;
  v_sent_language TEXT;
  v_received_card_id TEXT;
  v_changes JSONB := '[]'::jsonb;
  v_completed messages;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- Locked so two completions by the same player can't race.
  SELECT * INTO v_proposal FROM messages WHERE id = p_message_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Message not found';
  END IF;

  SELECT user_a, user_b INTO v_user_a, v_user_b
  FROM conversations WHERE id = v_proposal.conversation_id;

  IF v_user_id IS DISTINCT FROM v_user_a
     AND v_user_id IS DISTINCT FROM v_user_b THEN
    RAISE EXCEPTION 'Not authorized to complete this trade';
  END IF;

  IF v_proposal.kind <> 'trade_proposal' THEN
    RAISE EXCEPTION 'Message is not a trade proposal';
  END IF;

  IF v_proposal.payload ->> 'status' <> 'accepted' THEN
    RAISE EXCEPTION 'Trade proposal is not accepted';
  END IF;

  IF EXISTS (SELECT 1 FROM trade_completions
             WHERE proposal_message_id = p_message_id
               AND user_id = v_user_id) THEN
    RAISE EXCEPTION 'Trade already completed';
  END IF;

  v_is_proposer := v_proposal.sender_id = v_user_id;
  IF v_is_proposer THEN
    v_sent_card_id := v_proposal.payload ->> 'offer_card_id';
    v_sent_language := v_proposal.payload ->> 'offer_language';
    v_received_card_id := v_proposal.payload ->> 'receive_card_id';
  ELSE
    v_sent_card_id := v_proposal.payload ->> 'receive_card_id';
    v_sent_language := v_proposal.payload ->> 'receive_language';
    v_received_card_id := v_proposal.payload ->> 'offer_card_id';
  END IF;

  -- A listing has exactly one language (CONTEXT.md), so removing the listing
  -- in the sent language removes the card's listing. Revisit with #9
  -- (listings in several languages).
  IF COALESCE(p_remove_listing, false) AND EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_sent_card_id
      AND type = 'listing'
      AND (v_sent_language = 'ANY' OR language = v_sent_language)
  ) THEN
    v_changes := v_changes || jsonb_build_array(jsonb_build_object(
      'card_id', v_sent_card_id, 'wishlist', null, 'listing', null));
  END IF;

  -- Skipped when the card is also stored as a listing, which removing the
  -- card would take with it.
  IF COALESCE(p_remove_wishlist, false) AND EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_received_card_id
      AND type = 'wishlist'
  ) AND NOT EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_received_card_id
      AND type = 'listing'
  ) THEN
    v_changes := v_changes || jsonb_build_array(jsonb_build_object(
      'card_id', v_received_card_id, 'wishlist', null, 'listing', null));
  END IF;

  IF jsonb_array_length(v_changes) > 0 THEN
    PERFORM save_collection_changes(v_changes);
  END IF;

  INSERT INTO trade_completions (proposal_message_id, user_id)
  VALUES (p_message_id, v_user_id);

  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (
    v_proposal.conversation_id,
    v_user_id,
    'trade_completed',
    jsonb_build_object('proposal_message_id', p_message_id::text)
  )
  RETURNING * INTO v_completed;

  RETURN to_jsonb(v_completed);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.complete_trade(UUID, BOOLEAN, BOOLEAN)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_trade(UUID, BOOLEAN, BOOLEAN)
  TO authenticated;

COMMIT;
