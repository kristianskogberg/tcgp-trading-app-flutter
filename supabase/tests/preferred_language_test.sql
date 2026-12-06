-- preferred_language: which values a player can store on their profile.
-- Converted from supabase/archive/preferred_language_verify.sql. Acts as the
-- seeded userA.
-- Run with `supabase test db`; everything is rolled back.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(8);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

UPDATE profiles SET preferred_language = 'JPN'
WHERE user_id = '00000000-0000-0000-0000-00000000000a';

SELECT is(
  (SELECT preferred_language FROM profiles
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'), 'JPN',
  'a specific language is stored');

UPDATE profiles SET preferred_language = NULL
WHERE user_id = '00000000-0000-0000-0000-00000000000a';

SELECT is(
  (SELECT preferred_language FROM profiles
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'), NULL,
  'the preferred language can be unset');

SELECT throws_ok(
  $$ UPDATE profiles SET preferred_language = 'ANY'
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '23514', NULL,
  '"any language" is not a preferred language');

SELECT throws_ok(
  $$ UPDATE profiles SET preferred_language = 'XYZ'
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '23514', NULL,
  'an unknown language is rejected');

SELECT throws_ok(
  $$ UPDATE profiles SET preferred_language = 'jpn'
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '23514', NULL,
  'a lower-case language is rejected');

SELECT throws_ok(
  $$ UPDATE profiles SET preferred_language = ''
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '23514', NULL,
  'an empty language is rejected');

-- Row security limits the update to the player's own row.
WITH changed AS (
  UPDATE profiles SET preferred_language = 'KOR'
  WHERE user_id <> '00000000-0000-0000-0000-00000000000a'
  RETURNING 1
)
SELECT is((SELECT count(*)::int FROM changed), 0,
  'a player changes no one else''s preferred language');

-- As the database owner, to see every row ===================================
RESET ROLE;

SELECT is(
  (SELECT preferred_language FROM profiles
   WHERE user_id = '00000000-0000-0000-0000-00000000000b'), 'ENG',
  'userB keeps their preferred language');

SELECT * FROM finish();
ROLLBACK;
