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
-- Verifies chat_message_kinds (see chat_message_kinds.sql, step 3).
--
-- 1. Find two user ids. Users who signed in anonymously have no email, so
--    look them up by player name:
--      SELECT user_id, player_name FROM public.profiles ORDER BY player_name;
-- 2. Replace PUT-USER-A-ID-HERE and PUT-USER-B-ID-HERE below with them.
--    Don't commit the ids.
-- 3. Run this whole file in the SQL editor. It acts as user A, then as user
--    B, sends and answers messages in their conversation, checks each result
--    and ROLLS BACK at the end: nothing is changed. Expect one result row
--    reading "chat_message_kinds: all checks passed". A failed check shows
--    an error starting "Check failed:" instead.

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
  v_conversation UUID;
  v_a_is_user_a BOOLEAN;
  v_text UUID;
  v_proposal UUID;
  v_response JSONB;
  v_rejected BOOLEAN;
  v_error TEXT;
  v_summary TEXT;
  v_unread_before INT;
  v_unread_after INT;
  v_count INT;
  v_bad RECORD;
BEGIN
  IF auth.uid() IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'Check failed: not acting as %, put the user ids in', v_a;
  END IF;
  IF v_a = v_b THEN
    RAISE EXCEPTION 'Check failed: user A and user B must be different users';
  END IF;

  v_conversation := get_or_create_conversation(v_b);
  SELECT user_a = v_a INTO v_a_is_user_a
  FROM conversations WHERE id = v_conversation;

  -- As user A ===============================================================

  -- Text is stored, summarised and counted as unread for B -----------------
  SELECT CASE WHEN v_a_is_user_a THEN unread_count_b ELSE unread_count_a END
    INTO v_unread_before FROM conversations WHERE id = v_conversation;

  INSERT INTO messages (conversation_id, sender_id, kind, content)
  VALUES (v_conversation, v_a, 'text', 'Hello: trade?')
  RETURNING id INTO v_text;

  SELECT last_message_text,
         CASE WHEN v_a_is_user_a THEN unread_count_b ELSE unread_count_a END
    INTO v_summary, v_unread_after
  FROM conversations WHERE id = v_conversation;
  IF v_summary IS DISTINCT FROM 'Hello: trade?' THEN
    RAISE EXCEPTION 'Check failed: text summary was %', v_summary;
  END IF;
  IF v_unread_after IS DISTINCT FROM COALESCE(v_unread_before, 0) + 1 THEN
    RAISE EXCEPTION 'Check failed: B''s unread count went from % to %',
      v_unread_before, v_unread_after;
  END IF;

  -- Malformed messages and kinds a client may not send are rejected --------
  FOR v_bad IN
    SELECT * FROM (VALUES
      ('text over 100 characters', 'text', repeat('a', 101), NULL::jsonb),
      ('empty text', 'text', '', NULL),
      ('text with a payload', 'text', 'Hi', '{"friend_id": "123456789012"}'),
      ('unknown kind', 'sticker', NULL, '{}'),
      ('missing kind', NULL, 'Hi', NULL),
      ('proposal missing a field', 'trade_proposal', NULL,
        '{"offer_card_id": "A1-001", "offer_language": "JPN",
          "receive_card_id": "A1-002", "status": "pending"}'),
      ('proposal sent already accepted', 'trade_proposal', NULL,
        '{"offer_card_id": "A1-001", "offer_language": "JPN",
          "receive_card_id": "A1-002", "receive_language": "FRA",
          "status": "accepted"}'),
      ('proposal with content', 'trade_proposal', 'TRADE:A1-001',
        '{"offer_card_id": "A1-001", "offer_language": "JPN",
          "receive_card_id": "A1-002", "receive_language": "FRA",
          "status": "pending"}'),
      ('trade result sent by a client', 'trade_result', NULL,
        '{"proposal_message_id": "x", "outcome": "accepted",
          "offer_card_id": "A1-001", "receive_card_id": "A1-002"}'),
      ('Friend ID that is not digits', 'friend_id', NULL,
        '{"friend_id": "abc"}'),
      ('Friend ID as a number', 'friend_id', NULL,
        '{"friend_id": 123456789012}')
    ) AS t(name, kind, content, payload)
  LOOP
    v_rejected := false;
    BEGIN
      INSERT INTO messages (conversation_id, sender_id, kind, content, payload)
      VALUES (v_conversation, v_a, v_bad.kind, v_bad.content, v_bad.payload);
    EXCEPTION
      WHEN check_violation OR not_null_violation OR insufficient_privilege THEN
        v_rejected := true;
    END;
    IF NOT v_rejected THEN
      RAISE EXCEPTION 'Check failed: % was accepted', v_bad.name;
    END IF;
  END LOOP;

  -- A message can't be sent as someone else -------------------------------
  v_rejected := false;
  BEGIN
    INSERT INTO messages (conversation_id, sender_id, kind, content)
    VALUES (v_conversation, v_b, 'text', 'I am B');
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: A sent a message as B';
  END IF;

  -- A Friend ID share is stored and summarised -----------------------------
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (v_conversation, v_a, 'friend_id', '{"friend_id": "123456789012"}');
  SELECT last_message_text INTO v_summary
  FROM conversations WHERE id = v_conversation;
  IF v_summary IS DISTINCT FROM 'Shared Friend ID' THEN
    RAISE EXCEPTION 'Check failed: Friend ID summary was %', v_summary;
  END IF;

  -- A pending trade proposal is stored, summarised and listed --------------
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (v_conversation, v_a, 'trade_proposal',
    '{"offer_card_id": "A1-001", "offer_language": "JPN",
      "receive_card_id": "A1-002", "receive_language": "ANY",
      "status": "pending"}')
  RETURNING id INTO v_proposal;

  SELECT last_message_text INTO v_summary
  FROM conversations WHERE id = v_conversation;
  IF v_summary IS DISTINCT FROM 'Trade proposal' THEN
    RAISE EXCEPTION 'Check failed: proposal summary was %', v_summary;
  END IF;

  SELECT count(*) INTO v_count FROM get_my_pending_proposals()
  WHERE other_user_id = v_b
    AND offer_card_id = 'A1-001' AND receive_card_id = 'A1-002';
  IF v_count < 1 THEN
    RAISE EXCEPTION 'Check failed: the proposal is not in A''s pending proposals';
  END IF;

  -- A can't answer their own proposal --------------------------------------
  v_error := NULL;
  BEGIN
    PERFORM respond_to_trade_message(v_proposal, 'accepted');
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Not authorized to respond to this trade' THEN
    RAISE EXCEPTION 'Check failed: A answering own proposal gave %', v_error;
  END IF;

  -- As user B ===============================================================
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_b, 'role', 'authenticated')::text,
    true);
  IF auth.uid() IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION 'Check failed: could not switch to user B';
  END IF;

  -- An unknown outcome is rejected ----------------------------------------
  v_error := NULL;
  BEGIN
    PERFORM respond_to_trade_message(v_proposal, 'pending');
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Invalid trade outcome' THEN
    RAISE EXCEPTION 'Check failed: outcome "pending" gave %', v_error;
  END IF;

  -- Only a trade proposal can be answered ----------------------------------
  v_error := NULL;
  BEGIN
    PERFORM respond_to_trade_message(v_text, 'accepted');
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Message is not a trade proposal' THEN
    RAISE EXCEPTION 'Check failed: answering a text message gave %', v_error;
  END IF;

  -- B can't change the proposal directly -----------------------------------
  UPDATE messages SET payload = jsonb_set(payload, '{status}', '"accepted"')
  WHERE id = v_proposal;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Check failed: B updated the proposal directly';
  END IF;

  -- Accepting sets the status and posts the trade result -------------------
  SELECT CASE WHEN v_a_is_user_a THEN unread_count_a ELSE unread_count_b END
    INTO v_unread_before FROM conversations WHERE id = v_conversation;

  v_response := respond_to_trade_message(v_proposal, 'accepted');

  IF v_response #>> '{proposal,id}' IS DISTINCT FROM v_proposal::text
     OR v_response #>> '{proposal,payload,status}' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION 'Check failed: returned proposal was %',
      v_response -> 'proposal';
  END IF;
  IF v_response #>> '{result,kind}' IS DISTINCT FROM 'trade_result'
     OR v_response #>> '{result,sender_id}' IS DISTINCT FROM v_b::text
     OR v_response #>> '{result,payload,outcome}' IS DISTINCT FROM 'accepted'
     OR v_response #>> '{result,payload,proposal_message_id}'
          IS DISTINCT FROM v_proposal::text
     OR v_response #>> '{result,payload,offer_card_id}' IS DISTINCT FROM 'A1-001'
     OR v_response #>> '{result,payload,receive_card_id}' IS DISTINCT FROM 'A1-002' THEN
    RAISE EXCEPTION 'Check failed: returned trade result was %',
      v_response -> 'result';
  END IF;

  SELECT count(*) INTO v_count FROM messages
  WHERE id = v_proposal AND payload ->> 'status' = 'accepted';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Check failed: the stored proposal is not accepted';
  END IF;

  SELECT last_message_text,
         CASE WHEN v_a_is_user_a THEN unread_count_a ELSE unread_count_b END
    INTO v_summary, v_unread_after
  FROM conversations WHERE id = v_conversation;
  IF v_summary IS DISTINCT FROM 'Trade accepted' THEN
    RAISE EXCEPTION 'Check failed: trade result summary was %', v_summary;
  END IF;
  IF v_unread_after IS DISTINCT FROM COALESCE(v_unread_before, 0) + 1 THEN
    RAISE EXCEPTION 'Check failed: A''s unread count went from % to %',
      v_unread_before, v_unread_after;
  END IF;

  -- A proposal can only be answered once -----------------------------------
  v_error := NULL;
  BEGIN
    PERFORM respond_to_trade_message(v_proposal, 'denied');
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Trade proposal is no longer pending' THEN
    RAISE EXCEPTION 'Check failed: answering twice gave %', v_error;
  END IF;

  -- Back as user A ==========================================================
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_a, 'role', 'authenticated')::text,
    true);

  SELECT count(*) INTO v_count FROM get_my_pending_proposals()
  WHERE other_user_id = v_b
    AND offer_card_id = 'A1-001' AND receive_card_id = 'A1-002';
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Check failed: the answered proposal is still pending';
  END IF;
END;
$$;

-- Only reached when every check above passed. The SQL editor shows this row
-- as the result; it does not show notices.
SELECT 'chat_message_kinds: all checks passed' AS result;

ROLLBACK;
