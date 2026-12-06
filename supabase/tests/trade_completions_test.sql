-- complete_trade(): who can complete an accepted trade, and what it removes
-- from each player's collection. Converted from
-- supabase/archive/trade_completions_verify.sql. Acts as the seeded userA and
-- userB, in a conversation the test starts, and as an outsider with no
-- account (00000000-0000-0000-0000-0000000000ff).
-- Run with `supabase test db`; everything is rolled back.
--
-- Cards, all ◊:
--   A1-001 Bulbasaur  userA sends it, userB receives it
--   A1-008 Weedle     userB sends it, userA receives it
--   A1-009 Kakuna     a trade condition on userA's listing
-- Message ids:
--   c0000000-0000-0000-0000-000000000001  userA's proposal
--   c0000000-0000-0000-0000-000000000002  userB's proposal

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(18);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT get_or_create_conversation('00000000-0000-0000-0000-00000000000b');

-- userA lists A1-001 in JPN with a trade condition, and wishlists A1-008 in
-- two languages.
SELECT save_collection_changes($$[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["JPN"],
               "trade_conditions": [{"card_id": "A1-009", "languages": ["ANY"]}]}},
  {"card_id": "A1-008", "listing": null,
   "wishlist": {"languages": ["ENG", "KOR"]}}
]$$::jsonb);

-- userA proposes A1-001 in JPN for A1-008 in any language.
INSERT INTO messages (id, conversation_id, sender_id, kind, payload)
SELECT 'c0000000-0000-0000-0000-000000000001', id,
       '00000000-0000-0000-0000-00000000000a', 'trade_proposal',
       '{"offer_card_id": "A1-001", "offer_language": "JPN",
         "receive_card_id": "A1-008", "receive_language": "ANY",
         "status": "pending"}'
FROM conversations;

SELECT throws_ok(
  $$ SELECT complete_trade('c0000000-0000-0000-0000-000000000001', true, true) $$,
  'P0001', 'Trade proposal is not accepted',
  'a pending proposal cannot be completed');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'trade_completed',
         '{"proposal_message_id": "c0000000-0000-0000-0000-000000000001"}'
  FROM conversations $$,
  '42501', NULL,
  'a client cannot post a trade completion');

SELECT throws_ok($$
  INSERT INTO trade_completions (proposal_message_id, user_id)
  VALUES ('c0000000-0000-0000-0000-000000000001',
          '00000000-0000-0000-0000-00000000000a') $$,
  '42501', NULL,
  'a client cannot record a completion itself');

-- As userB ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000b',
  'role', 'authenticated')::text, true);

-- userB lists A1-008 in KOR (the proposal asked for any language) and
-- wishlists A1-001 in any language.
SELECT save_collection_changes($$[
  {"card_id": "A1-008", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-001", "listing": null,
   "wishlist": {"languages": ["ANY"]}}
]$$::jsonb);

SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000001', 'accepted');

-- As an outsider ================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-0000000000ff',
  'role', 'authenticated')::text, true);

SELECT throws_ok(
  $$ SELECT complete_trade('c0000000-0000-0000-0000-000000000001', true, true) $$,
  'P0001', 'Not authorized to complete this trade',
  'someone outside the conversation cannot complete the trade');

-- Back as userA =================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);

SELECT throws_ok(
  $$ SELECT complete_trade(
       (SELECT id FROM messages WHERE kind = 'trade_result'
          AND payload ->> 'proposal_message_id'
              = 'c0000000-0000-0000-0000-000000000001'),
       false, false) $$,
  'P0001', 'Message is not a trade proposal',
  'only a trade proposal can be completed');

-- userA completes, removing the listing but keeping the wishlist entry.
-- The ids sort userA first, so userB's unread count is unread_count_b.
SELECT set_config('test.unread_before',
  (SELECT unread_count_b FROM conversations)::text, true);
SELECT set_config('test.completed',
  complete_trade('c0000000-0000-0000-0000-000000000001', true, false)::text,
  true);

SELECT is(
  ARRAY[current_setting('test.completed')::jsonb ->> 'kind',
        current_setting('test.completed')::jsonb ->> 'sender_id',
        current_setting('test.completed')::jsonb #>> '{payload,proposal_message_id}'],
  ARRAY['trade_completed', '00000000-0000-0000-0000-00000000000a',
        'c0000000-0000-0000-0000-000000000001'],
  'completing returns the trade completion message');

SELECT ok(
  EXISTS (SELECT 1 FROM trade_completions
          WHERE proposal_message_id = 'c0000000-0000-0000-0000-000000000001'
            AND user_id = '00000000-0000-0000-0000-00000000000a'),
  'userA''s completion is recorded');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM user_cards
              WHERE user_id = '00000000-0000-0000-0000-00000000000a'
                AND card_id = 'A1-001'),
  'userA''s listing of the sent card is removed');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM trade_conditions
              WHERE user_id = '00000000-0000-0000-0000-00000000000a'
                AND listed_card_id = 'A1-001'),
  'the removed listing''s trade conditions are removed');

SELECT is(
  (SELECT array_agg(language ORDER BY language) FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND card_id = 'A1-008' AND type = 'wishlist'),
  ARRAY['ENG', 'KOR'],
  'userA''s kept wishlist entry is unchanged');

SELECT is((SELECT last_message_text FROM conversations), 'Trade completed',
  'the trade completion is summarised');

SELECT is(
  (SELECT unread_count_b FROM conversations),
  current_setting('test.unread_before')::int + 1,
  'the trade completion is unread for userB');

SELECT throws_ok(
  $$ SELECT complete_trade('c0000000-0000-0000-0000-000000000001', false, false) $$,
  'P0001', 'Trade already completed',
  'a player completes a trade only once');

-- As userB ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000b',
  'role', 'authenticated')::text, true);

SELECT is(
  (SELECT count(*)::int FROM trade_completions
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'),
  0,
  'userB cannot read userA''s completions');

-- userB completes too: a listing sent in any language and a whole wishlist
-- entry are removed.
SELECT complete_trade('c0000000-0000-0000-0000-000000000001', true, true);

SELECT ok(
  NOT EXISTS (SELECT 1 FROM user_cards
              WHERE user_id = '00000000-0000-0000-0000-00000000000b'
                AND card_id IN ('A1-001', 'A1-008')),
  'userB''s listing and wishlist entry are removed');

SELECT is(
  (SELECT count(*)::int FROM trade_completions
   WHERE proposal_message_id = 'c0000000-0000-0000-0000-000000000001'),
  1,
  'userB sees only their own completion');

-- A removal with nothing to remove is skipped, not an error ----------------
-- userB proposes A1-008 in FRA for A1-001 in ENG. userA then lists A1-001 in
-- JPN (not the language userA sends) and doesn't wishlist A1-008.
INSERT INTO messages (id, conversation_id, sender_id, kind, payload)
SELECT 'c0000000-0000-0000-0000-000000000002', id,
       '00000000-0000-0000-0000-00000000000b', 'trade_proposal',
       '{"offer_card_id": "A1-008", "offer_language": "FRA",
         "receive_card_id": "A1-001", "receive_language": "ENG",
         "status": "pending"}'
FROM conversations;

SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);

SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000002', 'accepted');
SELECT save_collection_changes($$[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["JPN"], "trade_conditions": []}},
  {"card_id": "A1-008", "wishlist": null, "listing": null}
]$$::jsonb);

SELECT complete_trade('c0000000-0000-0000-0000-000000000002', true, true);

SELECT ok(
  EXISTS (SELECT 1 FROM user_cards
          WHERE user_id = '00000000-0000-0000-0000-00000000000a'
            AND card_id = 'A1-001' AND type = 'listing' AND language = 'JPN'),
  'a listing in another language than the one sent is kept');

SELECT ok(
  EXISTS (SELECT 1 FROM trade_completions
          WHERE proposal_message_id = 'c0000000-0000-0000-0000-000000000002'
            AND user_id = '00000000-0000-0000-0000-00000000000a'),
  'a completion with nothing to remove is recorded');

SELECT * FROM finish();
ROLLBACK;
