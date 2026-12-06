-- ARCHIVED (issue #26). This file was hand-run on production and is now
-- part of supabase/migrations/20261206000000_remote_schema.sql: never run
-- it again. Schema changes are migration files now (see "Database" in the
-- README). The run guide below is history. The *_verify.sql checks are
-- pgTAP tests in supabase/tests/ now: run `supabase db reset` and then
-- `supabase test db`, on the local stack only (issue #28).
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