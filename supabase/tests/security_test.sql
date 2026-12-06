-- Security: the automatable checks from
-- supabase/archive/security_verification_checklist.sql. Acts as the seeded
-- userA and userB, a non-participant userC, and anonymous players who move
-- their data to a new login.
-- Run with `supabase test db`; everything is rolled back.
--
-- The checklist's message kind, insert policy and respond_to_trade_message()
-- checks are in chat_message_kinds_test.sql.
--
-- Users the test makes:
--   userC  00000000-0000-0000-0000-00000000000c  in no conversation
--   Account migration, against userB (00000000-0000-0000-0000-00000000000b):
--     1  old a0000000-0000-0000-0000-000000000001 (anonymous)
--        new 00000000-0000-0000-0000-000000000001 sorts before userB
--     2  old 00000000-0000-0000-0000-000000000002 (anonymous)
--        new b0000000-0000-0000-0000-000000000002 sorts after userB
--     3  old a0000000-0000-0000-0000-000000000003 (anonymous)
--        new e0000000-0000-0000-0000-000000000003
--        Both already have a conversation with userB.
-- Cards in the trade condition checks:
--   A1-122 Gengar     ◊◊◊  userA lists it in the seed
--   A1-132 Gardevoir  ◊◊◊  userA wishlists it in the seed
--   A1-003 Venusaur   ◊◊◊  the card userA wants for Gengar
--   A1-001 Bulbasaur  ◊    a stale condition: userA doesn't list it
--   A1-008 Weedle     ◊    wanted by that stale condition

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(15);

-- As the database owner: the users ============================================
INSERT INTO auth.users (id, aud, role, is_anonymous)
VALUES
  ('00000000-0000-0000-0000-00000000000c', 'authenticated', 'authenticated', false),
  ('a0000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', true),
  ('00000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', false),
  ('00000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', true),
  ('b0000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', false),
  ('a0000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', true),
  ('e0000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', false);

-- 1. Conversations and messages ===============================================
-- userA starts a conversation with userB and sends a message.
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('test.conversation',
  get_or_create_conversation('00000000-0000-0000-0000-00000000000b')::text, true);
INSERT INTO messages (conversation_id, sender_id, kind, content)
VALUES (current_setting('test.conversation')::uuid,
        '00000000-0000-0000-0000-00000000000a', 'text', 'Hello');

-- As userC.
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000c',
  'role', 'authenticated')::text, true);

SELECT is(
  (SELECT count(*)::int FROM conversations
   WHERE id = current_setting('test.conversation')::uuid),
  0,
  'a non-participant cannot see the conversation');

SELECT is(
  (SELECT count(*)::int FROM messages
   WHERE conversation_id = current_setting('test.conversation')::uuid),
  0,
  'a non-participant cannot read its messages');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content)
  VALUES (current_setting('test.conversation')::uuid,
          '00000000-0000-0000-0000-00000000000c', 'text', 'Hi') $$,
  '42501', NULL,
  'a non-participant cannot send a message into it');

-- 2. Trade-match identity =====================================================
SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_proc
              WHERE proname = 'get_trade_matches'
                AND pronamespace = 'public'::regnamespace
                AND 'uuid'::regtype = ANY (proargtypes)),
  'get_trade_matches() takes no user id: it only uses auth.uid()');

-- Anonymous players have the authenticated role and nothing reads
-- is_anonymous, so trade_matches_test.sql covers them calling it.

-- 3. Anonymous account migration ==============================================
-- Each anonymous player talks with userB and starts a migration; the token
-- is kept in a setting for the new login to use.

-- Old player 1: userB sorts first, so the conversation is (userB, old 1).
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', 'a0000000-0000-0000-0000-000000000001',
  'role', 'authenticated', 'is_anonymous', true)::text, true);
SELECT get_or_create_conversation('00000000-0000-0000-0000-00000000000b');
INSERT INTO messages (conversation_id, sender_id, kind, content)
SELECT id, 'a0000000-0000-0000-0000-000000000001', 'text', 'Hi from 1'
FROM conversations;
SELECT set_config('test.token1', begin_user_migration(), true);

-- Old player 2: the conversation is (old 2, userB).
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-000000000002',
  'role', 'authenticated', 'is_anonymous', true)::text, true);
SELECT get_or_create_conversation('00000000-0000-0000-0000-00000000000b');
INSERT INTO messages (conversation_id, sender_id, kind, content)
SELECT id, '00000000-0000-0000-0000-000000000002', 'text', 'Hi from 2'
FROM conversations;
SELECT set_config('test.token2', begin_user_migration(), true);

-- Old player 3 sends userB two messages: userB has 2 unread.
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', 'a0000000-0000-0000-0000-000000000003',
  'role', 'authenticated', 'is_anonymous', true)::text, true);
SELECT set_config('test.old3_conversation',
  get_or_create_conversation('00000000-0000-0000-0000-00000000000b')::text, true);
INSERT INTO messages (conversation_id, sender_id, kind, content)
VALUES (current_setting('test.old3_conversation')::uuid,
        'a0000000-0000-0000-0000-000000000003', 'text', 'Hi from old 3'),
       (current_setting('test.old3_conversation')::uuid,
        'a0000000-0000-0000-0000-000000000003', 'text', 'Still there?');
SELECT set_config('test.token3', begin_user_migration(), true);

-- userB answers old player 3 once: old player 3 has 1 unread.
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000b',
  'role', 'authenticated')::text, true);
INSERT INTO messages (conversation_id, sender_id, kind, content)
VALUES (current_setting('test.old3_conversation')::uuid,
        '00000000-0000-0000-0000-00000000000b', 'text', 'Yes');

-- New login 3 already talks with userB too: userB has 1 more unread.
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', 'e0000000-0000-0000-0000-000000000003',
  'role', 'authenticated')::text, true);
SELECT set_config('test.new3_conversation',
  get_or_create_conversation('00000000-0000-0000-0000-00000000000b')::text, true);
INSERT INTO messages (conversation_id, sender_id, kind, content)
VALUES (current_setting('test.new3_conversation')::uuid,
        'e0000000-0000-0000-0000-000000000003', 'text', 'Hi from new 3');

-- Each new login moves its old player's data.
SELECT migrate_user_data('a0000000-0000-0000-0000-000000000003',
                         'e0000000-0000-0000-0000-000000000003',
                         current_setting('test.token3'));

SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-000000000001',
  'role', 'authenticated')::text, true);
SELECT migrate_user_data('a0000000-0000-0000-0000-000000000001',
                         '00000000-0000-0000-0000-000000000001',
                         current_setting('test.token1'));

SELECT set_config('request.jwt.claims', json_build_object(
  'sub', 'b0000000-0000-0000-0000-000000000002',
  'role', 'authenticated')::text, true);
SELECT migrate_user_data('00000000-0000-0000-0000-000000000002',
                         'b0000000-0000-0000-0000-000000000002',
                         current_setting('test.token2'));

-- As the database owner, to see every conversation.
RESET ROLE;

SELECT is(
  (SELECT array_agg(ARRAY[user_a, user_b]) FROM conversations
   WHERE '00000000-0000-0000-0000-000000000001' IN (user_a, user_b)),
  ARRAY[ARRAY['00000000-0000-0000-0000-000000000001',
              '00000000-0000-0000-0000-00000000000b']::uuid[]],
  'migration succeeds when the new user id sorts before the other participant');

SELECT is(
  (SELECT array_agg(ARRAY[user_a, user_b]) FROM conversations
   WHERE 'b0000000-0000-0000-0000-000000000002' IN (user_a, user_b)),
  ARRAY[ARRAY['00000000-0000-0000-0000-00000000000b',
              'b0000000-0000-0000-0000-000000000002']::uuid[]],
  'migration succeeds when the new user id sorts after the other participant');

SELECT is(
  (SELECT count(*)::int FROM conversations
   WHERE user_a IN ('a0000000-0000-0000-0000-000000000001',
                    '00000000-0000-0000-0000-000000000002',
                    'a0000000-0000-0000-0000-000000000003')
      OR user_b IN ('a0000000-0000-0000-0000-000000000001',
                    '00000000-0000-0000-0000-000000000002',
                    'a0000000-0000-0000-0000-000000000003')),
  0,
  'no conversation is left with an old player');

SELECT is(
  (SELECT array_agg(id) FROM conversations
   WHERE 'e0000000-0000-0000-0000-000000000003' IN (user_a, user_b)),
  ARRAY[current_setting('test.new3_conversation')::uuid],
  'the two conversations with the same player become the new login''s one');

SELECT is(
  (SELECT count(*)::int FROM messages
   WHERE conversation_id = current_setting('test.new3_conversation')::uuid),
  4,
  'the old conversation''s messages are moved into it');

SELECT is(
  (SELECT ARRAY[unread_count_a, unread_count_b] FROM conversations
   WHERE id = current_setting('test.new3_conversation')::uuid),
  ARRAY[3, 1],
  'unread counts are kept: 3 for userB, 1 for the new login');

-- 4. Trade conditions =========================================================
-- A stale condition on A1-001, which userA does not list.
INSERT INTO trade_conditions (user_id, listed_card_id, wanted_card_id, wanted_language)
VALUES ('00000000-0000-0000-0000-00000000000a', 'A1-001', 'A1-008', 'ANY');

SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

-- userA lists Gengar (A1-122) in the seed.
SELECT set_trade_conditions('A1-122', '{"A1-003": ["ANY"]}');

SELECT ok(
  EXISTS (SELECT 1 FROM trade_conditions
          WHERE user_id = '00000000-0000-0000-0000-00000000000a'
            AND listed_card_id = 'A1-122' AND wanted_card_id = 'A1-003'
            AND wanted_language = 'ANY'),
  'set_trade_conditions() accepts an object for a card the player lists');

SELECT throws_ok(
  $$ SELECT set_trade_conditions('A1-122', '["A1-003"]') $$,
  'P0001', 'Wanted conditions must be a JSON object',
  'set_trade_conditions() rejects a payload that is not an object');

SELECT throws_ok(
  $$ SELECT set_trade_conditions('A1-122', '{"A1-003": "ENG"}') $$,
  'P0001', 'Wanted languages must be arrays',
  'set_trade_conditions() rejects languages that are not an array');

-- userA wishlists Gardevoir (A1-132), so it is not their listing.
SELECT throws_ok(
  $$ SELECT set_trade_conditions('A1-132', '{"A1-003": ["ANY"]}') $$,
  'P0001', 'Listed card must be a listing of the current user',
  'set_trade_conditions() rejects conditions on a card the player does not list');

SELECT set_trade_conditions('A1-001', '{}');

SELECT is(
  (SELECT count(*)::int FROM trade_conditions
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND listed_card_id = 'A1-001'),
  0,
  'set_trade_conditions() with {} clears the player''s stale conditions');

SELECT * FROM finish();
ROLLBACK;
