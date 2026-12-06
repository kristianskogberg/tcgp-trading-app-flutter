-- get_trade_matches(): who a player is matched with, in which languages, and
-- which matches are perfect. Converted from
-- supabase/archive/trade_matches_verify.sql. Makes 21 test players, gives
-- them and the seeded userA collections on ◊ cards no seeded collection
-- holds, and checks userA's trade matches.
-- Run with `supabase test db`; everything is rolled back.
--
-- Cards are named as in the cards table. pg_temp.card() looks up a ◊ card's
-- id by name; pg_temp.matches() lists userA's matches with test players as
-- 'test <player>: send <card> <language>, receive <card> <language>,
-- perfect|partial'.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

CREATE FUNCTION pg_temp.card(p_name text) RETURNS text
LANGUAGE sql STABLE
AS $$ SELECT id FROM public.cards WHERE name = p_name AND rarity = '◊' $$;

CREATE FUNCTION pg_temp.matches(p_card text, p_direction text, p_only_mine boolean)
RETURNS text[]
LANGUAGE sql STABLE
AS $$
  SELECT array_agg(
           format('%s: send %s %s, receive %s %s, %s',
                  m.player_name, sent.name, m.send_language,
                  received.name, m.receive_language,
                  CASE WHEN m.is_perfect THEN 'perfect' ELSE 'partial' END)
           ORDER BY m.player_name)
  FROM public.get_trade_matches(pg_temp.card(p_card), p_direction, '{}',
                                false, p_only_mine, 100, 0) m
  JOIN public.cards sent ON sent.id = m.send_card_id
  JOIN public.cards received ON received.id = m.receive_card_id
  WHERE m.player_name LIKE 'test %'
$$;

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
SELECT p.id, pg_temp.card(c.card), c.kind, c.lang
FROM (VALUES
  -- Receiving Bulbasaur. The other players accept Weedle, Kakuna, Venonat,
  -- Scyther and Salandit, covering the language table.
  ('P1', 'Bulbasaur', 'listing', 'JPN'), ('P1', 'Weedle',   'wishlist', 'JPN'),
  ('P2', 'Bulbasaur', 'listing', 'JPN'), ('P2', 'Kakuna',   'wishlist', 'JPN'),
  ('P3', 'Bulbasaur', 'listing', 'JPN'), ('P3', 'Venonat',  'wishlist', 'JPN'),
  ('P4', 'Bulbasaur', 'listing', 'JPN'), ('P4', 'Scyther',  'wishlist', 'ANY'),
  ('P5', 'Bulbasaur', 'listing', 'JPN'), ('P5', 'Salandit', 'wishlist', 'ANY'),
  -- Q1 lists Bulbasaur in a language userA did not wishlist it in.
  ('Q1', 'Bulbasaur', 'listing', 'KOR'), ('Q1', 'Venonat',  'wishlist', 'JPN'),
  -- Q2's listing of Bulbasaur has a trade condition (below), so their
  -- wishlist doesn't count for it.
  ('Q2', 'Bulbasaur', 'listing', 'JPN'), ('Q2', 'Venonat',  'wishlist', 'JPN'),
  -- Sending Tentacool, which userA lists in ENG.
  ('W1', 'Tentacool', 'wishlist', 'JPN'), ('W1', 'Shellder', 'listing', 'FRA'),
  ('W2', 'Tentacool', 'wishlist', 'ENG'), ('W2', 'Krabby',   'listing', 'KOR'),
  ('W3', 'Tentacool', 'wishlist', 'ANY'), ('W3', 'Tynamo',   'listing', 'KOR'),
  ('W4', 'Tentacool', 'wishlist', 'ENG'), ('W4', 'Gastly',   'listing', 'KOR'),
  -- Sending Jynx, which userA lists in ENG accepting only Ralts.
  ('W5', 'Jynx', 'wishlist', 'ENG'), ('W5', 'Ralts',  'listing', 'DEU'),
  ('W6', 'Jynx', 'wishlist', 'ENG'), ('W6', 'Cubone', 'listing', 'DEU'),
  -- Sending Rhyhorn, which userA hasn't listed: they send it in whatever the
  -- other player accepts.
  ('W7', 'Rhyhorn', 'wishlist', 'ENG'), ('W7', 'Rhyhorn', 'wishlist', 'JPN'),
  ('W7', 'Zubat',   'listing',  'FRA'),
  ('W8', 'Rhyhorn', 'wishlist', 'ANY'), ('W8', 'Grimer',  'listing',  'FRA'),
  -- Receiving Hitmonlee, which userA hasn't wishlisted. K1..K4 accept
  -- Venonat, which userA doesn't list; K5 and K6 accept Kakuna, which they do.
  ('K1', 'Hitmonlee', 'listing', 'ENG'), ('K1', 'Venonat', 'wishlist', 'ANY'),
  ('K2', 'Hitmonlee', 'listing', 'ENG'), ('K2', 'Venonat', 'wishlist', 'ANY'),
  ('K3', 'Hitmonlee', 'listing', 'ENG'), ('K3', 'Venonat', 'wishlist', 'ANY'),
  ('K4', 'Hitmonlee', 'listing', 'ENG'), ('K4', 'Venonat', 'wishlist', 'ANY'),
  ('K5', 'Hitmonlee', 'listing', 'ENG'), ('K5', 'Kakuna',  'wishlist', 'ANY'),
  ('K6', 'Hitmonlee', 'listing', 'ENG'), ('K6', 'Kakuna',  'wishlist', 'ANY')
) AS c(label, card, kind, lang)
JOIN test_players p USING (label);

INSERT INTO trade_conditions (user_id, listed_card_id, wanted_card_id, wanted_language)
SELECT p.id, pg_temp.card(c.listed), pg_temp.card(c.wanted), 'ANY'
FROM (VALUES
  ('Q2', 'Bulbasaur', 'Salazzle'),
  -- W3 only gives Tynamo for Shellder, not for Tentacool.
  ('W3', 'Tynamo', 'Shellder')
) AS c(label, listed, wanted)
JOIN test_players p USING (label)
UNION ALL
SELECT '00000000-0000-0000-0000-00000000000a',
       pg_temp.card('Jynx'), pg_temp.card('Ralts'), 'ANY';

-- userA's side.
INSERT INTO user_cards (user_id, card_id, type, language)
SELECT '00000000-0000-0000-0000-00000000000a', pg_temp.card(card), kind, lang
FROM (VALUES
  ('Bulbasaur', 'wishlist', 'ENG'), ('Bulbasaur', 'wishlist', 'JPN'),
  ('Weedle',    'listing',  'ENG'),
  ('Kakuna',    'listing',  'JPN'),
  ('Scyther',   'listing',  'ENG'),
  ('Tentacool', 'listing',  'ENG'),
  ('Krabby',    'wishlist', 'ANY'),
  ('Jynx',      'listing',  'ENG')
) AS c(card, kind, lang);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

-- Receiving: the language table, receiver protection and is_perfect -------
SELECT is(
  pg_temp.matches('Bulbasaur', 'receiving', false),
  ARRAY[
    -- P1 accepts Weedle in JPN, userA lists it in ENG: hidden.
    'test P2: send Kakuna JPN, receive Bulbasaur JPN, perfect',    -- listed JPN
    'test P3: send Venonat JPN, receive Bulbasaur JPN, partial',   -- not listed
    'test P4: send Scyther ENG, receive Bulbasaur JPN, perfect',   -- ANY, listed ENG
    'test P5: send Salandit ANY, receive Bulbasaur JPN, partial',  -- ANY, not listed
    -- Q1 lists Bulbasaur in KOR, which userA didn't wishlist it in: hidden.
    -- Q2 only accepts its trade condition Salazzle, not its wishlist entry.
    'test Q2: send Salazzle ANY, receive Bulbasaur JPN, partial'
  ],
  'receiving matches follow the language table and protect the receiver');

-- Perfect matches come first, in either order.
SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM (SELECT player_name
         FROM get_trade_matches(pg_temp.card('Bulbasaur'), 'receiving', '{}',
                                false, false, 100, 0)
         WHERE player_name LIKE 'test %'
         LIMIT 2) first_two),
  ARRAY['test P2', 'test P4'],
  'perfect matches come first');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM get_trade_matches(pg_temp.card('Bulbasaur'), 'receiving', '{}',
                          false, true, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY['test P2', 'test P4'],
  'receiving with p_only_mine offers only cards userA lists');

-- Sending: receiver protection and is_perfect ---------------------------------
SELECT is(
  pg_temp.matches('Tentacool', 'sending', false),
  ARRAY[
    -- W1 wishlists Tentacool in JPN, userA lists it in ENG: hidden.
    'test W2: send Tentacool ENG, receive Krabby KOR, perfect',
    -- W3's trade condition on Tynamo doesn't accept Tentacool: hidden.
    'test W4: send Tentacool ENG, receive Gastly KOR, partial'
  ],
  'sending matches protect the receiver');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name)
   FROM get_trade_matches(pg_temp.card('Tentacool'), 'sending', '{}',
                          false, true, 100, 0)
   WHERE player_name LIKE 'test %'),
  ARRAY['test W2'],
  'sending with p_only_mine receives only cards userA wishlists');

SELECT is(
  pg_temp.matches('Jynx', 'sending', false),
  ARRAY['test W5: send Jynx ENG, receive Ralts DEU, partial'],
  'userA''s own trade conditions narrow what they receive');

-- Sending a card userA hasn't listed: partial matches in what the other
-- player accepts, one per card they list.
SELECT is(
  pg_temp.matches('Rhyhorn', 'sending', false),
  ARRAY[
    'test W7: send Rhyhorn ENG, receive Zubat FRA, partial',
    'test W8: send Rhyhorn ANY, receive Grimer FRA, partial'
  ],
  'sending an unlisted card gives partial matches in what the other accepts');

-- Paging with p_only_mine returns full pages ----------------------------------
-- K1..K4 sort before K5 and K6 but are filtered out, so filtering after
-- LIMIT would make the first pages empty.
SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches(pg_temp.card('Hitmonlee'), 'receiving', '{}',
                          false, true, 1, 0)),
  1,
  'only-mine page 0 is full');

SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches(pg_temp.card('Hitmonlee'), 'receiving', '{}',
                          false, true, 1, 1)),
  1,
  'only-mine page 1 is full');

SELECT is(
  (SELECT count(*)::int
   FROM get_trade_matches(pg_temp.card('Hitmonlee'), 'receiving', '{}',
                          false, true, 1, 2)),
  0,
  'only-mine page 2 is empty');

SELECT is(
  (SELECT array_agg(player_name ORDER BY player_name) FROM (
     SELECT player_name
     FROM get_trade_matches(pg_temp.card('Hitmonlee'), 'receiving', '{}',
                            false, true, 1, 0)
     UNION ALL
     SELECT player_name
     FROM get_trade_matches(pg_temp.card('Hitmonlee'), 'receiving', '{}',
                            false, true, 1, 1)
   ) pages),
  ARRAY['test K5', 'test K6'],
  'the only-mine pages hold K5 and K6');

SELECT throws_ok(
  $$ SELECT * FROM get_trade_matches(pg_temp.card('Bulbasaur'), 'wanted', '{}',
                                     false, false, 1, 0) $$,
  'P0001', NULL,
  'an unknown direction is rejected');

SELECT * FROM finish();
ROLLBACK;
