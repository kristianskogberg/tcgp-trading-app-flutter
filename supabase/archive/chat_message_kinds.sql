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
-- chat_message_kinds: store chat message content as a kind plus typed data
-- instead of a colon-delimited string (issue #11, "Chat" in CONTEXT.md).
--
-- Each message has a kind:
--   text            content holds the text (1-100 characters), no payload
--   trade_proposal  payload {offer_card_id, offer_language, receive_card_id,
--                   receive_language, status: pending|accepted|denied}
--   trade_result    payload {proposal_message_id, outcome: accepted|denied,
--                   offer_card_id, receive_card_id}
--   friend_id       payload {friend_id}
-- trade_completions.sql adds trade_completed and redefines the kind check
-- and summary below with it.
-- Player names are never stored in a message: the app takes them from the
-- sender. lib/chat/chat_message_content.dart reads and writes these columns;
-- keep the two in step.
--
-- Hand-run in the Supabase SQL editor.
--
-- Run guide
-- 1. Run this together with shipping the app build that reads `kind`. Older
--    builds can't send or read messages after it: fine while the app is not
--    in production.
-- 2. Paste this whole file into the SQL editor and run it. It runs in one
--    transaction, so if anything fails nothing is changed. Running it again
--    is safe: the deletion in step 1 below only touches conversations that
--    still have messages in the old string format.
-- 3. Open supabase/archive/chat_message_kinds_verify.sql, put two user ids in it as
--    the file says, and run it. It sends and answers messages as both users,
--    checks every result and rolls everything back. Expect one result row
--    reading "chat_message_kinds: all checks passed".
-- 4. Redeploy the push function, which now reads `kind`:
--      supabase functions deploy push-notification
--
-- This replaces increment_unread_count() with on_message_inserted(), so
-- rls_hardening.sql, which alters the old function, can no longer be rerun
-- as is. It also supersedes respond_to_trade_message in chat_schema.sql and
-- security_hardening_2026_05.sql.

BEGIN;

-- 1. Columns ----------------------------------------------------------------
ALTER TABLE public.messages
  ADD COLUMN IF NOT EXISTS kind TEXT,
  ADD COLUMN IF NOT EXISTS payload JSONB;
ALTER TABLE public.messages ALTER COLUMN content DROP NOT NULL;

-- The old string-format messages are test data: delete their conversations
-- (messages cascade). Conversations with no messages are kept.
DELETE FROM public.conversations
WHERE id IN (SELECT conversation_id FROM public.messages WHERE kind IS NULL);

ALTER TABLE public.messages ALTER COLUMN kind SET NOT NULL;

-- 2. Shape of each kind -----------------------------------------------------
-- True when p_payload is an object whose p_keys are all non-empty strings.
CREATE OR REPLACE FUNCTION public.chat_payload_has_strings(
  p_payload JSONB,
  p_keys TEXT[]
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(jsonb_typeof(p_payload) = 'object', false)
     AND NOT EXISTS (
       SELECT 1 FROM unnest(p_keys) AS k
       WHERE jsonb_typeof(p_payload -> k) IS DISTINCT FROM 'string'
          OR p_payload ->> k = ''
     );
$$;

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
    WHEN 'friend_id' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY['friend_id'])
      AND p_payload ->> 'friend_id' ~ '^[0-9]{1,16}$'
    ELSE false
  END, false);
$$;

ALTER TABLE public.messages DROP CONSTRAINT IF EXISTS messages_well_formed;
ALTER TABLE public.messages
  ADD CONSTRAINT messages_well_formed
  CHECK (public.chat_message_is_well_formed(kind, content, payload));

-- 3. Who may insert what ----------------------------------------------------
-- Clients send text, Friend ID shares and pending trade proposals. Trade
-- results only come from respond_to_trade_message(), so they can't be faked.
DROP POLICY IF EXISTS "Users insert messages in own conversations" ON public.messages;
CREATE POLICY "Users insert messages in own conversations" ON public.messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND (
      kind IN ('text', 'friend_id')
      OR (kind = 'trade_proposal' AND payload ->> 'status' = 'pending')
    )
    AND EXISTS (
      SELECT 1 FROM public.conversations c
      WHERE c.id = messages.conversation_id
        AND (c.user_a = auth.uid() OR c.user_b = auth.uid())
    )
  );

-- 4. Conversation summary and unread count ----------------------------------
-- What the conversation list shows as a conversation's last message.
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
    WHEN 'friend_id' THEN 'Shared Friend ID'
  END;
$$;

DROP TRIGGER IF EXISTS on_new_message_increment_unread ON public.messages;
DROP FUNCTION IF EXISTS public.increment_unread_count();

CREATE OR REPLACE FUNCTION public.on_message_inserted()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  UPDATE conversations c
  SET last_message_at = COALESCE(NEW.created_at, now()),
      last_message_text =
        chat_message_summary(NEW.kind, NEW.content, NEW.payload),
      unread_count_a = CASE WHEN NEW.sender_id = c.user_b
        THEN COALESCE(c.unread_count_a, 0) + 1 ELSE c.unread_count_a END,
      unread_count_b = CASE WHEN NEW.sender_id = c.user_a
        THEN COALESCE(c.unread_count_b, 0) + 1 ELSE c.unread_count_b END
  WHERE c.id = NEW.conversation_id;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.on_message_inserted() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_message_inserted ON public.messages;
CREATE TRIGGER on_message_inserted
  AFTER INSERT ON public.messages
  FOR EACH ROW
  EXECUTE FUNCTION public.on_message_inserted();

-- 5. Answering a trade proposal ---------------------------------------------
-- The other player accepts or denies a pending proposal. In one transaction
-- this sets its status and posts the trade result, sent by the player who
-- answered. Returns {proposal, result}: both message rows.
DROP FUNCTION IF EXISTS public.respond_to_trade_message(UUID, TEXT);
CREATE FUNCTION public.respond_to_trade_message(
  p_message_id UUID,
  p_outcome TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_message messages;
  v_user_a UUID;
  v_user_b UUID;
  v_proposal messages;
  v_result messages;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_outcome IS NULL OR p_outcome NOT IN ('accepted', 'denied') THEN
    RAISE EXCEPTION 'Invalid trade outcome';
  END IF;

  SELECT * INTO v_message FROM messages WHERE id = p_message_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Message not found';
  END IF;

  SELECT user_a, user_b INTO v_user_a, v_user_b
  FROM conversations WHERE id = v_message.conversation_id;

  IF v_user_id NOT IN (v_user_a, v_user_b)
     OR v_message.sender_id = v_user_id THEN
    RAISE EXCEPTION 'Not authorized to respond to this trade';
  END IF;

  IF v_message.kind <> 'trade_proposal' THEN
    RAISE EXCEPTION 'Message is not a trade proposal';
  END IF;

  IF v_message.payload ->> 'status' <> 'pending' THEN
    RAISE EXCEPTION 'Trade proposal is no longer pending';
  END IF;

  UPDATE messages
  SET payload = jsonb_set(payload, '{status}', to_jsonb(p_outcome))
  WHERE id = p_message_id
  RETURNING * INTO v_proposal;

  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (
    v_message.conversation_id,
    v_user_id,
    'trade_result',
    jsonb_build_object(
      'proposal_message_id', p_message_id::text,
      'outcome', p_outcome,
      'offer_card_id', v_message.payload ->> 'offer_card_id',
      'receive_card_id', v_message.payload ->> 'receive_card_id'
    )
  )
  RETURNING * INTO v_result;

  RETURN jsonb_build_object(
    'proposal', to_jsonb(v_proposal),
    'result', to_jsonb(v_result)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.respond_to_trade_message(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_to_trade_message(UUID, TEXT) TO authenticated;

-- 6. Pending proposals for trade matching -----------------------------------
-- Same definition as in trade_matches_schema.sql; keep the two in step.
CREATE OR REPLACE FUNCTION public.get_my_pending_proposals()
RETURNS TABLE(other_user_id UUID, offer_card_id TEXT, receive_card_id TEXT)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
  SELECT
    CASE WHEN c.user_a = auth.uid() THEN c.user_b ELSE c.user_a END AS other_user_id,
    m.payload ->> 'offer_card_id' AS offer_card_id,
    m.payload ->> 'receive_card_id' AS receive_card_id
  FROM messages m
  JOIN conversations c ON c.id = m.conversation_id
  WHERE m.sender_id = auth.uid()
    AND m.kind = 'trade_proposal'
    AND m.payload ->> 'status' = 'pending';
$$;

REVOKE EXECUTE ON FUNCTION public.get_my_pending_proposals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_pending_proposals() TO authenticated;

COMMIT;
