-- supporters: who can read, grant and revoke Supporter (issue #14).
-- Converted from supabase/archive/supporters_verify.sql. Acts as the seeded
-- userA and userB, as the service role and as an anonymous visitor.
-- Run with `supabase test db`; everything is rolled back.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(19);

-- As userA ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000a',
  'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT grant_supporter('00000000-0000-0000-0000-00000000000a', 'purchase') $$,
  '42501', NULL,
  'a client cannot call grant_supporter()');

SELECT throws_ok(
  $$ SELECT revoke_purchase_supporter('00000000-0000-0000-0000-00000000000a') $$,
  '42501', NULL,
  'a client cannot call revoke_purchase_supporter()');

SELECT throws_ok(
  $$ INSERT INTO supporters (user_id, source)
     VALUES ('00000000-0000-0000-0000-00000000000a', 'purchase') $$,
  '42501', NULL,
  'a client cannot make themselves a Supporter');

-- As the service role ========================================================
-- Start both users from no Supporter row, then use the grants the
-- server-side code has.
RESET ROLE;
DELETE FROM supporters
WHERE user_id IN ('00000000-0000-0000-0000-00000000000a',
                  '00000000-0000-0000-0000-00000000000b');
SET LOCAL ROLE service_role;

SELECT throws_ok(
  $$ SELECT grant_supporter('00000000-0000-0000-0000-00000000000a', 'gift') $$,
  '23514', NULL,
  'only the known sources are accepted');

SELECT is(
  grant_supporter('00000000-0000-0000-0000-00000000000b', 'beta'), true,
  'granting userB reports a new Supporter');

SELECT is(
  grant_supporter('00000000-0000-0000-0000-00000000000b', 'purchase'), false,
  'granting userB again does not report a new Supporter');

SELECT is(
  (SELECT source FROM supporters
   WHERE user_id = '00000000-0000-0000-0000-00000000000b'), 'beta',
  'userB keeps their first source');

-- Each revoke runs in its own statement: a query that called it and also read
-- supporters would still see the row as it was before the delete.
SELECT is(
  revoke_purchase_supporter('00000000-0000-0000-0000-00000000000b'), false,
  'a refund does not report taking away a beta Supporter');

SELECT ok(
  EXISTS (SELECT 1 FROM supporters
          WHERE user_id = '00000000-0000-0000-0000-00000000000b'),
  'a refund keeps userB''s beta Supporter');

SELECT grant_supporter('00000000-0000-0000-0000-00000000000a', 'purchase');

SELECT is(
  revoke_purchase_supporter('00000000-0000-0000-0000-00000000000a'), true,
  'a refund reports taking away a purchase Supporter');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM supporters
              WHERE user_id = '00000000-0000-0000-0000-00000000000a'),
  'a refund takes away userA''s purchase Supporter');

-- userA is a Supporter again for the read checks below.
SELECT grant_supporter('00000000-0000-0000-0000-00000000000a', 'launch_offer');

-- Back as userA =================================================================
SET LOCAL ROLE authenticated;

SELECT is(
  (SELECT source FROM supporters
   WHERE user_id = '00000000-0000-0000-0000-00000000000a'), 'launch_offer',
  'a player sees their own Supporter row');

SELECT is(
  (SELECT count(*)::int FROM supporters
   WHERE user_id <> '00000000-0000-0000-0000-00000000000a'), 0,
  'a player sees no one else''s Supporter row');

SELECT throws_ok(
  $$ UPDATE supporters SET source = 'purchase'
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '42501', NULL,
  'a client cannot change their own Supporter row');

SELECT throws_ok(
  $$ DELETE FROM supporters
     WHERE user_id = '00000000-0000-0000-0000-00000000000a' $$,
  '42501', NULL,
  'a client cannot remove their own Supporter row');

-- As userB ======================================================================
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', '00000000-0000-0000-0000-00000000000b',
  'role', 'authenticated')::text, true);

SELECT is(
  (SELECT source FROM supporters
   WHERE user_id = '00000000-0000-0000-0000-00000000000b'), 'beta',
  'userB sees their own Supporter row');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM supporters
              WHERE user_id = '00000000-0000-0000-0000-00000000000a'),
  'userB cannot tell that userA is a Supporter');

-- As an anonymous visitor ====================================================
SET LOCAL ROLE anon;

SELECT throws_ok(
  $$ SELECT count(*) FROM supporters $$,
  '42501', NULL,
  'an anonymous visitor cannot read supporters');

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM information_schema.role_routine_grants
    WHERE routine_name IN ('grant_supporter', 'revoke_purchase_supporter')
      AND grantee IN ('anon', 'authenticated', 'PUBLIC')),
  'neither function is granted to anon, authenticated or PUBLIC');

SELECT * FROM finish();
ROLLBACK;
