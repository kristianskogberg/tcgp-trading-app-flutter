-- get_trade_matches(): who a player is matched with, in which languages, and
-- which matches are perfect. Converted from
-- supabase/archive/trade_matches_verify.sql. Makes 21 test players, gives
-- them and the seeded userA collections on cards no seeded collection holds,
-- and checks userA's trade matches.
-- Run with `supabase test db`; everything is rolled back.
--
-- Cards, all ◊, named as in the original script:
--   r  A1-001   s1 A1-008   s2 A1-009   s3 A1-016   s4 A1-025   s5 A1-049
--   s6 A1-050   t  A1-062   y1 A1-066   y2 A1-068   y3 A1-107   y4 A1-120
--   u  A1-127   y5 A1-130   y6 A1-151   m  A1-154   n  A1-156   y7 A1-172
--   y8 A1-174

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

SELECT ok(
  to_regprocedure('public.get_trade_matches_for_wanted(text,text[],boolean,integer,integer)') IS NULL
  AND to_regprocedure('public.get_trade_matches_for_listing(text,text[],boolean,integer,integer)') IS NULL,
  'the old get_trade_matches_for_* functions are gone');

-- As the database owner: the test players and collections ===================
-- Test players are named 'test <label>'. K5 and K6 were active longest ago,
-- so they sort last.
CREATE TEMP TABLE test_players (label text PRIMARY KEY, id uuid NOT NULL);
INSERT INTO test_players (label, id)
SELECT label, format('d0000000-0000-0000-0000-%s', lpad(n::text, 12, '0'))::uuid
FROM unnest(ARRAY['P1', 'P2', 'P3', 'P4', 'P5', 'Q1', 'Q2',
                  'W1', 'W2', 'W3', 'W4', 'W5', 'W6', 'W7', 'W8',
                  'K1', 'K2', 'K3', 'K4', 'K5', 'K6'])
     WITH ORDINALITY AS l(label, n);

INSERT INTO auth.users (id, aud, role)
SELECT id, 'authenticated', 'authenticated' FROM test_players;

INSERT INTO profiles (user_id, player_name, friend_id, last_active_at)
SELECT id, 'test ' || label,
       9000000000000000 + row_number() OVER (ORDER BY label),
       CASE WHEN label IN ('K5', 'K6') THEN now() - interval '30 days'
            ELSE now() END
FROM test_players;

INSERT INTO user_cards (user_id, card_id, type, language)
SELECT p.id, c.card, c.kind, c.lang
FROM (VALUES
  -- Receiving r. The other players accept s1..s5 as in the language table.
  ('P1', 'A1-001', 'listing', 'JPN'), ('P1', 'A1-008', 'wishlist', 'JPN'),
  ('P2', 'A1-001', 'listing', 'JPN'), ('P2', 'A1-009', 'wishlist', 'JPN'),
  ('P3', 'A1-001', 'listing', 'JPN'), ('P3', 'A1-016', 'wishlist', 'JPN'),
  ('P4', 'A1-001', 'listing', 'JPN'), ('P4', 'A1-025', 'wishlist', 'ANY'),
  ('P5', 'A1-001', 'listing', 'JPN'), ('P5', 'A1-049', 'wishlist', 'ANY'),
  -- Q1 lists r in a language userA did not wishlist it in.
  ('Q1', 'A1-001', 'listing', 'KOR'), ('Q1', 'A1-016', 'wishlist', 'JPN'),
  -- Q2's listing of r has a trade condition (below), so their wishlist
  -- doesn't count for it.
  ('Q2', 'A1-001', 'listing', 'JPN'), ('Q2', 'A1-016', 'wishlist', 'JPN'),
  -- Sending t, which userA lists in ENG.
  ('W1', 'A1-062', 'wishlist', 'JPN'), ('W1', 'A1-066', 'listing', 'FRA'),
  ('W2', 'A1-062', 'wishlist', 'ENG'), ('W2', 'A1-068', 'listing', 'KOR'),
  ('W3', 'A1-062', 'wishlist', 'ANY'), ('W3', 'A1-107', 'listing', 'KOR'),
  ('W4', 'A1-062', 'wishlist', 'ENG'), ('W4', 'A1-120', 'listing', 'KOR'),
  -- Sending u, which userA lists in ENG accepting only y5.
  ('W5', 'A1-127', 'wishlist', 'ENG'), ('W5', 'A1-130', 'listing', 'DEU'),
  ('W6', 'A1-127', 'wishlist', 'ENG'), ('W6', 'A1-151', 'listing', 'DEU'),
  -- Sending n, which userA hasn't listed: they send it in whatever the
  -- other player accepts.
  ('W7', 'A1-156', 'wishlist', 'ENG'), ('W7', 'A1-156', 'wishlist', 'JPN'),
  ('W7', 'A1-172', 'listing', 'FRA'),
  ('W8', 'A1-156', 'wishlist', 'ANY'), ('W8', 'A1-174', 'listing', 'FRA'),
  -- Receiving m, which userA hasn't wishlisted. K1..K4 accept s3, which
  -- userA doesn't list; K5 and K6 accept s2, which they do.
  ('K1', 'A1-154', 'listing', 'ENG'), ('K1', 'A1-016', 'wishlist', 'ANY'),
  ('K2', 'A1-154', 'listing', 'ENG'), ('K2', 'A1-016', 'wishlist', 'ANY'),
  ('K3', 'A1-154', 'listing', 'ENG'), ('K3', 'A1-016', 'wishlist', 'ANY'),
  ('K4', 'A1-154', 'listing', 'ENG'), ('K4', 'A1-016', 'wishlist', 'ANY'),
  ('K5', 'A1-154', 'listing', 'ENG'), ('K5', 'A1-009', 'wishlist', 'ANY'),
  ('K6', 'A1-154', 'listing', 'ENG'), ('K6', 'A1-009', 'wishlist', 'ANY')
) AS c(label, card, kind, lang)
JOIN test_players p USING (label);

INSERT INTO trade_conditions (user_id, listed_card_id, wanted_card_id, wanted_language)
SELECT id, 'A1-001', 'A1-050', 'ANY' FROM test_players WHERE label = 'Q2'
UNION ALL
-- W3 only gives y3 for y1, not for t.
SELECT id, 'A1-107', 'A1-066', 'ANY' FROM test_players WHERE label = 'W3'
UNION ALL
SELECT '00000000-0000-0000-0000-00000000000a', 'A1-127', 'A1-130', 'ANY';

-- userA's side.
INSERT INTO user_cards (user_id, card_id, type, language)
SELECT '00000000-0000-0000-0000-00000000000a', card, kind, lang
FROM (VALUES
  ('A1-001', 'wishlist', 'ENG'), ('A1-001', 'wishlist', 'JPN'),  -- r
  ('A1-008', 'listing', 'ENG'),                                  -- s1
  ('A1-009', 'listing', 'JPN'),                                  -- s2
  ('A1-025', 'listing', 'ENG'),                                  -- s4
  ('A1-062', 'listing', 'ENG'),                                  -- t
  ('A1-068', 'wishlist', 'ANY'),                                 -- y2
  ('A1-127', 'listing', 'ENG')                                   -- u
) AS c(card, kind, lang);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

-- Receiving: the language table, receiver protection and is_perfect -------
SELECT is(
  (SELECT array_agg(format('%s %s %s %s %s %s', player_name,
            send_card_id, send_language, receive_card_id, receive_language,
            CASE WHEN is_perfect THEN 'perfect' ELSE 'partial' END)
          ORDER BY player_name)
   FROM get_trade_matches('A1-001', 'receiving', '{}', false, false, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY[
    -- P1 accepts s1 in JPN, userA lists it in ENG: hidden.
    'test P2 A1-009 JPN A1-001 JPN perfect',  -- listed JPN
    'test P3 A1-016 JPN A1-001 JPN partial',  -- not listed
    'test P4 A1-025 ENG A1-001 JPN perfect',  -- ANY, listed ENG
    'test P5 A1-049 ANY A1-001 JPN partial',  -- ANY, not listed
    -- Q1 lists r in KOR, which userA didn't wishlist it in: hidden.
    -- Q2 only accepts its trade condition s6, not its wishlist entry s3.
    'test Q2 A1-050 ANY A1-001 JPN partial'
  ],
  'receiving matches follow the language table and protect the receiver');

-- Perfect matches come first, in either order.
SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM (SELECT player_name
         FROM get_trade_matches('A1-001', 'receiving', '{}', false, false, 100, 0)
         WHERE player_name LIKE 'test %'
         LIMIT 2) first_two),
  ARRAY['test P2', 'test P4'],
  'perfect matches come first');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM get_trade_matches('A1-001', 'receiving', '{}', false, true, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY['test P2', 'test P4'],
  'receiving with p_only_mine offers only cards userA lists');

-- Sending: receiver protection and is_perfect ---------------------------------
SELECT is(
  (SELECT array_agg(format('%s %s %s %s %s %s', player_name,
            send_card_id, send_language, receive_card_id, receive_language,
            CASE WHEN is_perfect THEN 'perfect' ELSE 'partial' END)
          ORDER BY player_name)
   FROM get_trade_matches('A1-062', 'sending', '{}', false, false, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY[
    -- W1 wishlists t in JPN, userA lists it in ENG: hidden.
    'test W2 A1-062 ENG A1-068 KOR perfect',
    -- W3's trade condition on y3 doesn't accept t: hidden.
    'test W4 A1-062 ENG A1-120 KOR partial'
  ],
  'sending matches protect the receiver');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM get_trade_matches('A1-062', 'sending', '{}', false, true, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY['test W2'],
  'sending with p_only_mine receives only cards userA wishlists');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM get_trade_matches('A1-127', 'sending', '{}', false, false, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY['test W5'],
  'userA''s own trade conditions narrow what they receive');

-- Sending a card userA hasn't listed: partial matches in what the other
-- player accepts, one per card they list.
SELECT is(
  (SELECT array_agg(format('%s %s %s %s %s %s', player_name,
            send_card_id, send_language, receive_card_id, receive_language,
            CASE WHEN is_perfect THEN 'perfect' ELSE 'partial' END)
          ORDER BY player_name)
   FROM get_trade_matches('A1-156', 'sending', '{}', false, false, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY[
    'test W7 A1-156 ENG A1-172 FRA partial',
    'test W8 A1-156 ANY A1-174 FRA partial'
  ],
  'sending an unlisted card gives partial matches in what the other accepts');

-- Paging with p_only_mine returns full pages ----------------------------------
-- K1..K4 sort before K5 and K6 but are filtered out, so filtering after
-- LIMIT would make the first pages empty.
SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches('A1-154', 'receiving', '{}', false, true, 1, 0)),
  1,
  'only-mine page 0 is full');

SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches('A1-154', 'receiving', '{}', false, true, 1, 1)),
  1,
  'only-mine page 1 is full');

SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches('A1-154', 'receiving', '{}', false, true, 1, 2)),
  0,
  'only-mine page 2 is empty');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name) FROM (
     SELECT player_name
     FROM get_trade_matches('A1-154', 'receiving', '{}', false, true, 1, 0)
     UNION ALL
     SELECT player_name
     FROM get_trade_matches('A1-154', 'receiving', '{}', false, true, 1, 1)
   ) pages),
  ARRAY['test K5', 'test K6'],
  'the only-mine pages hold K5 and K6');

SELECT throws_ok(
  $$ SELECT * FROM get_trade_matches('A1-001', 'wanted', '{}', false, false, 1, 0) $$,
  'P0001', NULL,
  'an unknown direction is rejected');

SELECT * FROM finish();
ROLLBACK;
