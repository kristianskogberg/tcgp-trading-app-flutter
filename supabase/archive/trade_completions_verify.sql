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
-- Verifies trade_completions (see trade_completions.sql, step 2).
--
-- 1. Find two user ids. Users who signed in anonymously have no email, so
--    look them up by player name:
--      SELECT user_id, player_name FROM public.profiles ORDER BY player_name;
-- 2. Replace PUT-USER-A-ID-HERE and PUT-USER-B-ID-HERE below with them.
--    Don't commit the ids.
-- 3. Run this whole file in the SQL editor. It acts as user A, then as user
--    B, proposes, accepts and completes trades in their conversation, checks
--    each result and ROLLS BACK at the end: nothing is changed, collections
--    included. Expect one result row reading
--    "trade_completions: all checks passed". A failed check shows an error
--    starting "Check failed:" instead.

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
  v_rarity TEXT;
  v_offer TEXT;       -- A sends it, B receives it
  v_receive TEXT;     -- B sends it, A receives it
  v_condition TEXT;   -- a trade condition on A's listing
  v_conversation UUID;
  v_a_is_user_a BOOLEAN;
  v_proposal UUID;
  v_second UUID;
  v_completed JSONB;
  v_error TEXT;
  v_rejected BOOLEAN;
  v_summary TEXT;
  v_unread_before INT;
  v_unread_after INT;
  v_count INT;
BEGIN
  IF auth.uid() IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION 'Check failed: not acting as %, put the user ids in', v_a;
  END IF;
  IF v_a = v_b THEN
    RAISE EXCEPTION 'Check failed: user A and user B must be different users';
  END IF;

  SELECT rarity INTO v_rarity
  FROM cards GROUP BY rarity HAVING count(*) >= 3
  ORDER BY count(*) DESC LIMIT 1;
  SELECT id INTO v_offer FROM cards WHERE rarity = v_rarity ORDER BY id LIMIT 1;
  SELECT id INTO v_receive FROM cards
  WHERE rarity = v_rarity AND id <> v_offer ORDER BY id LIMIT 1;
  SELECT id INTO v_condition FROM cards
  WHERE rarity = v_rarity AND id NOT IN (v_offer, v_receive)
  ORDER BY id LIMIT 1;

  v_conversation := get_or_create_conversation(v_b);
  SELECT user_a = v_a INTO v_a_is_user_a
  FROM conversations WHERE id = v_conversation;

  -- As user A ===============================================================

  -- A lists the offered card in JPN with a trade condition, and wishlists the
  -- card they will receive in two languages.
  PERFORM save_collection_changes(jsonb_build_array(
    jsonb_build_object('card_id', v_offer, 'wishlist', null,
      'listing', jsonb_build_object(
        'languages', jsonb_build_array('JPN'),
        'trade_conditions', jsonb_build_array(
          jsonb_build_object('card_id', v_condition,
                             'languages', jsonb_build_array('ANY'))))),
    jsonb_build_object('card_id', v_receive, 'listing', null,
      'wishlist', jsonb_build_object(
        'languages', jsonb_build_array('ENG', 'KOR')))));

  -- A proposes: v_offer in JPN for v_receive in any language.
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (v_conversation, v_a, 'trade_proposal', jsonb_build_object(
    'offer_card_id', v_offer, 'offer_language', 'JPN',
    'receive_card_id', v_receive, 'receive_language', 'ANY',
    'status', 'pending'))
  RETURNING id INTO v_proposal;

  -- A pending proposal can't be completed ----------------------------------
  v_error := NULL;
  BEGIN
    PERFORM complete_trade(v_proposal, true, true);
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Trade proposal is not accepted' THEN
    RAISE EXCEPTION 'Check failed: completing a pending proposal gave %',
      v_error;
  END IF;

  -- A client can't post a trade completion or record one itself ------------
  v_rejected := false;
  BEGIN
    INSERT INTO messages (conversation_id, sender_id, kind, payload)
    VALUES (v_conversation, v_a, 'trade_completed',
      jsonb_build_object('proposal_message_id', v_proposal::text));
  EXCEPTION WHEN check_violation OR insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client posted a trade completion';
  END IF;

  v_rejected := false;
  BEGIN
    INSERT INTO trade_completions (proposal_message_id, user_id)
    VALUES (v_proposal, v_a);
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Check failed: a client recorded a completion itself';
  END IF;

  -- As user B ===============================================================
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_b, 'role', 'authenticated')::text,
    true);
  IF auth.uid() IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION 'Check failed: could not switch to user B';
  END IF;

  -- B lists the card they send in KOR (the proposal asked for any language)
  -- and wishlists the card they receive in any language.
  PERFORM save_collection_changes(jsonb_build_array(
    jsonb_build_object('card_id', v_receive, 'wishlist', null,
      'listing', jsonb_build_object(
        'languages', jsonb_build_array('KOR'),
        'trade_conditions', '[]'::jsonb)),
    jsonb_build_object('card_id', v_offer, 'listing', null,
      'wishlist', jsonb_build_object(
        'languages', jsonb_build_array('ANY')))));

  PERFORM respond_to_trade_message(v_proposal, 'accepted');

  -- Someone outside the conversation can't complete it ---------------------
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text,
    true);
  v_error := NULL;
  BEGIN
    PERFORM complete_trade(v_proposal, true, true);
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Not authorized to complete this trade' THEN
    RAISE EXCEPTION 'Check failed: an outsider completing gave %', v_error;
  END IF;

  -- Back as user A ==========================================================
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_a, 'role', 'authenticated')::text,
    true);

  -- Only a trade proposal can be completed ---------------------------------
  v_error := NULL;
  BEGIN
    PERFORM complete_trade(
      (SELECT id FROM messages WHERE conversation_id = v_conversation
         AND kind = 'trade_result'
         AND payload ->> 'proposal_message_id' = v_proposal::text),
      false, false);
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Message is not a trade proposal' THEN
    RAISE EXCEPTION 'Check failed: completing a trade result gave %', v_error;
  END IF;

  -- A completes, removing the listing but keeping the wishlist entry --------
  SELECT CASE WHEN v_a_is_user_a THEN unread_count_b ELSE unread_count_a END
    INTO v_unread_before FROM conversations WHERE id = v_conversation;

  v_completed := complete_trade(v_proposal, true, false);

  IF v_completed ->> 'kind' IS DISTINCT FROM 'trade_completed'
     OR v_completed ->> 'sender_id' IS DISTINCT FROM v_a::text
     OR v_completed #>> '{payload,proposal_message_id}'
          IS DISTINCT FROM v_proposal::text THEN
    RAISE EXCEPTION 'Check failed: returned trade completion was %',
      v_completed;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM trade_completions
                 WHERE proposal_message_id = v_proposal AND user_id = v_a) THEN
    RAISE EXCEPTION 'Check failed: A''s completion was not recorded';
  END IF;
  IF EXISTS (SELECT 1 FROM user_cards WHERE user_id = v_a
               AND card_id = v_offer)
     OR EXISTS (SELECT 1 FROM trade_conditions WHERE user_id = v_a
                  AND listed_card_id = v_offer) THEN
    RAISE EXCEPTION 'Check failed: A''s listing or its trade conditions remain';
  END IF;
  IF (SELECT array_agg(language ORDER BY language) FROM user_cards
      WHERE user_id = v_a AND card_id = v_receive AND type = 'wishlist')
     IS DISTINCT FROM ARRAY['ENG', 'KOR'] THEN
    RAISE EXCEPTION 'Check failed: A''s kept wishlist entry changed';
  END IF;

  SELECT last_message_text,
         CASE WHEN v_a_is_user_a THEN unread_count_b ELSE unread_count_a END
    INTO v_summary, v_unread_after
  FROM conversations WHERE id = v_conversation;
  IF v_summary IS DISTINCT FROM 'Trade completed' THEN
    RAISE EXCEPTION 'Check failed: trade completion summary was %', v_summary;
  END IF;
  IF v_unread_after IS DISTINCT FROM COALESCE(v_unread_before, 0) + 1 THEN
    RAISE EXCEPTION 'Check failed: B''s unread count went from % to %',
      v_unread_before, v_unread_after;
  END IF;

  -- A player completes a trade only once -----------------------------------
  v_error := NULL;
  BEGIN
    PERFORM complete_trade(v_proposal, false, false);
  EXCEPTION WHEN raise_exception THEN
    v_error := SQLERRM;
  END;
  IF v_error IS DISTINCT FROM 'Trade already completed' THEN
    RAISE EXCEPTION 'Check failed: completing twice gave %', v_error;
  END IF;

  -- B can read none of A's completions -------------------------------------
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_b, 'role', 'authenticated')::text,
    true);
  SELECT count(*) INTO v_count FROM trade_completions WHERE user_id = v_a;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Check failed: B can read A''s completions';
  END IF;

  -- B completes too: a listing sent in any language and a whole wishlist ----
  -- entry are removed.
  PERFORM complete_trade(v_proposal, true, true);

  IF EXISTS (SELECT 1 FROM user_cards WHERE user_id = v_b
               AND card_id IN (v_offer, v_receive)) THEN
    RAISE EXCEPTION 'Check failed: B''s listing or wishlist entry remains';
  END IF;
  SELECT count(*) INTO v_count FROM trade_completions
  WHERE proposal_message_id = v_proposal;
  IF v_count IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Check failed: B sees % completions of their own', v_count;
  END IF;

  -- A removal with nothing to remove is skipped, not an error ---------------
  -- B proposes v_receive in FRA for v_offer in ENG. A then lists v_offer in
  -- JPN (not the language A sends) and doesn't wishlist v_receive.
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (v_conversation, v_b, 'trade_proposal', jsonb_build_object(
    'offer_card_id', v_receive, 'offer_language', 'FRA',
    'receive_card_id', v_offer, 'receive_language', 'ENG',
    'status', 'pending'))
  RETURNING id INTO v_second;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', v_a, 'role', 'authenticated')::text,
    true);
  PERFORM respond_to_trade_message(v_second, 'accepted');
  PERFORM save_collection_changes(jsonb_build_array(
    jsonb_build_object('card_id', v_offer, 'wishlist', null,
      'listing', jsonb_build_object(
        'languages', jsonb_build_array('JPN'),
        'trade_conditions', '[]'::jsonb)),
    jsonb_build_object('card_id', v_receive, 'wishlist', null,
      'listing', null)));

  PERFORM complete_trade(v_second, true, true);

  IF NOT EXISTS (SELECT 1 FROM user_cards WHERE user_id = v_a
                   AND card_id = v_offer AND type = 'listing'
                   AND language = 'JPN') THEN
    RAISE EXCEPTION 'Check failed: a listing in another language was removed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM trade_completions
                 WHERE proposal_message_id = v_second AND user_id = v_a) THEN
    RAISE EXCEPTION 'Check failed: the completion with nothing to remove was not recorded';
  END IF;
END;
$$;

-- Only reached when every check above passed. The SQL editor shows this row
-- as the result; it does not show notices.
SELECT 'trade_completions: all checks passed' AS result;

ROLLBACK;
