-- Chat message kinds: what a player can send, and how a trade proposal is
-- answered with respond_to_trade_message(). Converted from
-- supabase/archive/chat_message_kinds_verify.sql. Acts as the seeded userA
-- and userB, in a conversation the test starts.
-- Run with `supabase test db`; everything is rolled back.
--
-- Cards in the trade proposal:
--   A1-001 Bulbasaur  ◊   userA offers it
--   A1-002 Ivysaur    ◊◊  userA asks for it
-- Message ids:
--   c0000000-0000-0000-0000-000000000001  userA's text message
--   c0000000-0000-0000-0000-000000000002  userA's trade proposal

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(29);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT get_or_create_conversation('00000000-0000-0000-0000-00000000000b');

-- The ids sort userA first, so userB's unread count is unread_count_b.
SELECT is(
  (SELECT user_a FROM conversations),
  '00000000-0000-0000-0000-00000000000a'::uuid,
  'userA is user_a in the conversation');

-- Text is stored, summarised and counted as unread for userB ---------------
INSERT INTO messages (id, conversation_id, sender_id, kind, content)
SELECT 'c0000000-0000-0000-0000-000000000001', id,
       '00000000-0000-0000-0000-00000000000a', 'text', 'Hello: trade?'
FROM conversations;

SELECT is((SELECT last_message_text FROM conversations), 'Hello: trade?',
  'a text message is the conversation''s summary');

SELECT is((SELECT unread_count_b FROM conversations), 1,
  'a text message is unread for userB');

-- Malformed messages and kinds a client may not send are rejected ----------
-- 23514: the message is not well formed. 42501: a client may not send it.
SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'text', repeat('a', 101)
  FROM conversations $$,
  '23514', NULL, 'text over 100 characters is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'text', ''
  FROM conversations $$,
  '23514', NULL, 'empty text is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'text', 'Hi',
         '{"friend_id": "123456789012"}'
  FROM conversations $$,
  '23514', NULL, 'text with a payload is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'sticker', '{}'
  FROM conversations $$,
  '42501', NULL, 'an unknown kind is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content)
  SELECT id, '00000000-0000-0000-0000-00000000000a', NULL, 'Hi'
  FROM conversations $$,
  '42501', NULL, 'a message without a kind is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'trade_proposal',
         '{"offer_card_id": "A1-001", "offer_language": "JPN",
           "receive_card_id": "A1-002", "status": "pending"}'
  FROM conversations $$,
  '23514', NULL, 'a trade proposal missing a field is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'trade_proposal',
         '{"offer_card_id": "A1-001", "offer_language": "JPN",
           "receive_card_id": "A1-002", "receive_language": "FRA",
           "status": "accepted"}'
  FROM conversations $$,
  '42501', NULL, 'a trade proposal cannot be sent already accepted');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'trade_proposal',
         'TRADE:A1-001',
         '{"offer_card_id": "A1-001", "offer_language": "JPN",
           "receive_card_id": "A1-002", "receive_language": "FRA",
           "status": "pending"}'
  FROM conversations $$,
  '23514', NULL, 'a trade proposal with content is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'trade_result',
         '{"proposal_message_id": "x", "outcome": "accepted",
           "offer_card_id": "A1-001", "receive_card_id": "A1-002"}'
  FROM conversations $$,
  '42501', NULL, 'a client cannot send a trade result');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'friend_id',
         '{"friend_id": "abc"}'
  FROM conversations $$,
  '23514', NULL, 'a Friend ID that is not digits is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  SELECT id, '00000000-0000-0000-0000-00000000000a', 'friend_id',
         '{"friend_id": 123456789012}'
  FROM conversations $$,
  '23514', NULL, 'a Friend ID as a number is rejected');

SELECT throws_ok($$
  INSERT INTO messages (conversation_id, sender_id, kind, content)
  SELECT id, '00000000-0000-0000-0000-00000000000b', 'text', 'I am B'
  FROM conversations $$,
  '42501', NULL, 'a message cannot be sent as someone else');

-- A Friend ID share is stored and summarised ----------------------------------
INSERT INTO messages (conversation_id, sender_id, kind, payload)
SELECT id, '00000000-0000-0000-0000-00000000000a', 'friend_id',
       '{"friend_id": "123456789012"}'
FROM conversations;

SELECT is((SELECT last_message_text FROM conversations), 'Shared Friend ID',
  'a Friend ID share is summarised');

-- A pending trade proposal is stored, summarised and listed ---------------
INSERT INTO messages (id, conversation_id, sender_id, kind, payload)
SELECT 'c0000000-0000-0000-0000-000000000002', id,
       '00000000-0000-0000-0000-00000000000a', 'trade_proposal',
       '{"offer_card_id": "A1-001", "offer_language": "JPN",
         "receive_card_id": "A1-002", "receive_language": "ANY",
         "status": "pending"}'
FROM conversations;

SELECT is((SELECT last_message_text FROM conversations), 'Trade proposal',
  'a trade proposal is summarised');

SELECT is(
  (SELECT count(*)::int FROM get_my_pending_proposals()
   WHERE other_user_id = '00000000-0000-0000-0000-00000000000b'
     AND offer_card_id = 'A1-001' AND receive_card_id = 'A1-002'),
  1,
  'the proposal is in userA''s pending proposals');

SELECT throws_ok(
  $$ SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000002', 'accepted') $$,
  'P0001', 'Not authorized to respond to this trade',
  'a player cannot answer their own proposal');

-- As userB ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000b',
  'role', 'authenticated')::text, true);

SELECT throws_ok(
  $$ SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000002', 'pending') $$,
  'P0001', 'Invalid trade outcome',
  'an unknown outcome is rejected');

SELECT throws_ok(
  $$ SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000001', 'accepted') $$,
  'P0001', 'Message is not a trade proposal',
  'only a trade proposal can be answered');

WITH changed AS (
  UPDATE messages SET payload = jsonb_set(payload, '{status}', '"accepted"')
  WHERE id = 'c0000000-0000-0000-0000-000000000002'
  RETURNING 1
)
SELECT is((SELECT count(*)::int FROM changed), 0,
  'userB cannot change the proposal directly');

-- Accepting sets the status and posts the trade result --------------------
SELECT set_config('test.response',
  respond_to_trade_message('c0000000-0000-0000-0000-000000000002', 'accepted')::text,
  true);

SELECT is(
  ARRAY[current_setting('test.response')::jsonb #>> '{proposal,id}',
        current_setting('test.response')::jsonb #>> '{proposal,payload,status}'],
  ARRAY['c0000000-0000-0000-0000-000000000002', 'accepted'],
  'accepting returns the accepted proposal');

SELECT is(
  ARRAY[current_setting('test.response')::jsonb #>> '{result,kind}',
        current_setting('test.response')::jsonb #>> '{result,sender_id}',
        current_setting('test.response')::jsonb #>> '{result,payload,outcome}',
        current_setting('test.response')::jsonb #>> '{result,payload,proposal_message_id}',
        current_setting('test.response')::jsonb #>> '{result,payload,offer_card_id}',
        current_setting('test.response')::jsonb #>> '{result,payload,receive_card_id}'],
  ARRAY['trade_result', '00000000-0000-0000-0000-00000000000b', 'accepted',
        'c0000000-0000-0000-0000-000000000002', 'A1-001', 'A1-002'],
  'accepting returns the trade result');

SELECT is(
  (SELECT payload ->> 'status' FROM messages
   WHERE id = 'c0000000-0000-0000-0000-000000000002'),
  'accepted',
  'the stored proposal is accepted');

SELECT is((SELECT last_message_text FROM conversations), 'Trade accepted',
  'the trade result is summarised');

SELECT is((SELECT unread_count_a FROM conversations), 1,
  'the trade result is unread for userA');

SELECT throws_ok(
  $$ SELECT respond_to_trade_message('c0000000-0000-0000-0000-000000000002', 'denied') $$,
  'P0001', 'Trade proposal is no longer pending',
  'a proposal can only be answered once');

-- Back as userA =================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);

SELECT is(
  (SELECT count(*)::int FROM get_my_pending_proposals()
   WHERE other_user_id = '00000000-0000-0000-0000-00000000000b'
     AND offer_card_id = 'A1-001' AND receive_card_id = 'A1-002'),
  0,
  'an answered proposal is no longer pending');

SELECT * FROM finish();
ROLLBACK;
