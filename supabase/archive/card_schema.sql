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
create table cards (
    id         text primary key,
    name       text not null,
    type       text,
    rarity     text,
    pack       text,
    image      text,
    fullart    boolean default false,
    ex         boolean default false,
    updated_at timestamptz default now()
);

ALTER TABLE cards ENABLE ROW LEVEL SECURITY;

/* RLS: Allow authenticated users to read cards */
CREATE POLICY "Authenticated users can read cards"
ON cards FOR SELECT
TO authenticated
USING (true);