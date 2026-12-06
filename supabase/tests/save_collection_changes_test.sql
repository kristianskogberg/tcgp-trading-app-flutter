-- save_collection_changes(): which collection edits are saved and which are
-- rejected. Converted from supabase/archive/save_collection_changes_verify.sql.
-- Acts as the seeded userA.
-- Run with `supabase test db`; everything is rolled back.
--
-- Cards:
--   A1-001 Bulbasaur  ◊   listed in the checks
--   A1-008 Weedle     ◊   same rarity: a trade condition on A1-001
--   A1-009 Kakuna     ◊   wishlisted in the checks
--   A1-002 Ivysaur    ◊◊  another rarity; the seed lists it for userA

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(21);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

-- A valid multi-card save -------------------------------------------------------
SELECT save_collection_changes($$[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["ENG"],
               "trade_conditions": [{"card_id": "A1-008", "languages": ["ANY"]}]}},
  {"card_id": "A1-009", "listing": null,
   "wishlist": {"languages": ["JPN", "KOR"]}},
  {"card_id": "A1-002", "wishlist": null, "listing": null}
]$$::jsonb);

SELECT is(
  (SELECT array_agg(type || ' ' || language) FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a' AND card_id = 'A1-001'),
  ARRAY['listing ENG'],
  'a listing is saved as one row in its language');

SELECT is(
  (SELECT array_agg(language ORDER BY language) FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND card_id = 'A1-009' AND type = 'wishlist'),
  ARRAY['JPN', 'KOR'],
  'a wishlist entry is saved in each of its languages');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM user_cards
              WHERE user_id = '00000000-0000-0000-0000-00000000000a'
                AND card_id = 'A1-002'),
  'a removed card has no rows left');

SELECT ok(
  EXISTS (SELECT 1 FROM trade_conditions
          WHERE user_id = '00000000-0000-0000-0000-00000000000a'
            AND listed_card_id = 'A1-001' AND wanted_card_id = 'A1-008'
            AND wanted_language = 'ANY'),
  'a trade condition is saved');

-- A language change keeps the trade conditions --------------------------------
SELECT save_collection_changes($$[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["FRA"],
               "trade_conditions": [{"card_id": "A1-008", "languages": ["ANY"]}]}}
]$$::jsonb);

SELECT is(
  (SELECT language FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND card_id = 'A1-001' AND type = 'listing'),
  'FRA',
  'a listing''s language can change');

SELECT is(
  (SELECT count(*)::int FROM trade_conditions
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND listed_card_id = 'A1-001'),
  1,
  'a language change keeps the trade conditions');

-- Each invalid save is rejected --------------------------------------------------
-- Every case also re-lists A1-001 in KOR first; the checks after the cases
-- show that a rejected save leaves even its valid cards untouched.
SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009",
   "wishlist": {"languages": ["ENG"]},
   "listing": {"languages": ["ENG"], "trade_conditions": []}}
]') $$, 'P0001', NULL,
  'a card cannot be both a wishlist entry and a listing');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ENG", "JPN"], "trade_conditions": []}}
]') $$, 'P0001', NULL,
  'a listing cannot have two languages');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ANY"], "trade_conditions": []}}
]') $$, 'P0001', NULL,
  'a listing cannot be in "any language"');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": [], "trade_conditions": []}}
]') $$, 'P0001', NULL,
  'a listing needs a language');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "listing": null,
   "wishlist": {"languages": ["ANY", "ENG"]}}
]') $$, 'P0001', NULL,
  'a wishlist entry cannot mix "any language" with specific ones');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ENG"],
               "trade_conditions": [{"card_id": "A1-008",
                                     "languages": ["ANY", "JPN"]}]}}
]') $$, 'P0001', NULL,
  'a trade condition cannot mix "any language" with specific ones');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ENG"],
               "trade_conditions": [{"card_id": "A1-008", "languages": ["ANY"]},
                                    {"card_id": "A1-008", "languages": ["JPN"]}]}}
]') $$, 'P0001', NULL,
  'a trade condition cannot be repeated to mix languages');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ENG"],
               "trade_conditions": [{"card_id": "A1-002", "languages": ["ANY"]}]}}
]') $$, 'P0001', NULL,
  'a trade condition must be the listing''s rarity');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-009", "wishlist": null,
   "listing": {"languages": ["ENG"],
               "trade_conditions": [{"card_id": "A1-009", "languages": ["ANY"]}]}}
]') $$, 'P0001', NULL,
  'a trade condition cannot be the listed card itself');

SELECT throws_ok($$ SELECT save_collection_changes('[
  {"card_id": "A1-001", "wishlist": null,
   "listing": {"languages": ["KOR"], "trade_conditions": []}},
  {"card_id": "A1-001", "listing": null,
   "wishlist": {"languages": ["ANY"]}}
]') $$, 'P0001', NULL,
  'a save cannot change the same card twice');

SELECT is(
  (SELECT language FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND card_id = 'A1-001' AND type = 'listing'),
  'FRA',
  'a rejected save leaves the listing''s language unchanged');

SELECT is(
  (SELECT count(*)::int FROM trade_conditions
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND listed_card_id = 'A1-001'),
  1,
  'a rejected save leaves the trade conditions unchanged');

SELECT is(
  (SELECT count(*)::int FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND card_id = 'A1-009'),
  2,
  'a rejected save leaves the wishlist entry unchanged');

-- A listing that becomes a wishlist entry loses its trade conditions --------
SELECT save_collection_changes($$[
  {"card_id": "A1-001", "listing": null,
   "wishlist": {"languages": ["FRA"]}}
]$$::jsonb);

SELECT is(
  (SELECT count(*)::int FROM trade_conditions
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'
     AND listed_card_id = 'A1-001'),
  0,
  'a listing that becomes a wishlist entry loses its trade conditions');

SELECT is(
  (SELECT array_agg(type || ' ' || language) FROM user_cards
   WHERE user_id = '00000000-0000-0000-0000-00000000000a' AND card_id = 'A1-001'),
  ARRAY['wishlist FRA'],
  'the listing is now a wishlist entry');

SELECT * FROM finish();
ROLLBACK;
