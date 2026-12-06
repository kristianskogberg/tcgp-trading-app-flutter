


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE EXTENSION IF NOT EXISTS "pg_net" WITH SCHEMA "extensions";






COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE TYPE "public"."rarity" AS ENUM (
    'Common',
    'Uncommon',
    'Rare',
    'Double Rare',
    'Illustration Rare',
    'Super Rare',
    'Immersive',
    'Shiny Rare',
    'Shiny Super Rare',
    'Ultra Rare'
);


ALTER TYPE "public"."rarity" OWNER TO "postgres";


COMMENT ON TYPE "public"."rarity" IS 'rarity of a card';



CREATE TYPE "public"."set" AS ENUM (
    'a1',
    's1s',
    'a2',
    'a2a',
    'a2b',
    'a3',
    'a3a',
    'a3b',
    'a4',
    'a4a',
    'a4b',
    'b1',
    'b1a',
    'b2',
    'b2a',
    'promo-a',
    'promo-b'
);


ALTER TYPE "public"."set" OWNER TO "postgres";


COMMENT ON TYPE "public"."set" IS 'tcgp pocket sets';



CREATE OR REPLACE FUNCTION "public"."_collection_languages"("p_languages" "jsonb", "p_what" "text") RETURNS "text"[]
    LANGUAGE "plpgsql" IMMUTABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_languages TEXT[];
BEGIN
  IF p_languages IS NULL OR jsonb_typeof(p_languages) <> 'array' THEN
    RAISE EXCEPTION '% needs a languages array', p_what;
  END IF;

  SELECT coalesce(array_agg(DISTINCT l), '{}') INTO v_languages
  FROM jsonb_array_elements_text(p_languages) l;

  IF cardinality(v_languages) = 0 THEN
    RAISE EXCEPTION '% needs at least one language', p_what;
  END IF;
  IF 'ANY' = ANY (v_languages) AND cardinality(v_languages) > 1 THEN
    RAISE EXCEPTION '% cannot mix "any language" with specific languages',
      p_what;
  END IF;

  RETURN v_languages;
END;
$$;


ALTER FUNCTION "public"."_collection_languages"("p_languages" "jsonb", "p_what" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."begin_user_migration"() RETURNS "text"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'extensions', 'pg_temp'
    AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_token TEXT;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- This flow is only for upgrading an anonymous account to a real login.
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users u
    WHERE u.id = v_user_id
      AND u.is_anonymous = true
  ) THEN
    RAISE EXCEPTION 'Only anonymous users can start a migration';
  END IF;

  v_token := encode(gen_random_bytes(32), 'hex');

  INSERT INTO user_migration_tokens (old_user_id, token_hash, expires_at)
  VALUES (
    v_user_id,
    encode(digest(v_token, 'sha256'), 'hex'),
    now() + interval '15 minutes'
  )
  ON CONFLICT (old_user_id) DO UPDATE
    SET token_hash = EXCLUDED.token_hash,
        expires_at = EXCLUDED.expires_at,
        created_at = now();

  RETURN v_token;
END;
$$;


ALTER FUNCTION "public"."begin_user_migration"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."chat_message_is_well_formed"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") RETURNS boolean
    LANGUAGE "sql" IMMUTABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $_$
  -- COALESCE: a CHECK passes on NULL, so never return NULL.
  SELECT COALESCE(CASE p_kind
    WHEN 'text' THEN
      p_payload IS NULL
      AND char_length(p_content) BETWEEN 1 AND 100
    WHEN 'trade_proposal' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY[
        'offer_card_id', 'offer_language', 'receive_card_id',
        'receive_language', 'status'])
      AND p_payload ->> 'status' IN ('pending', 'accepted', 'denied')
    WHEN 'trade_result' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY[
        'proposal_message_id', 'outcome', 'offer_card_id', 'receive_card_id'])
      AND p_payload ->> 'outcome' IN ('accepted', 'denied')
    WHEN 'trade_completed' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY['proposal_message_id'])
    WHEN 'friend_id' THEN
      p_content IS NULL
      AND chat_payload_has_strings(p_payload, ARRAY['friend_id'])
      AND p_payload ->> 'friend_id' ~ '^[0-9]{1,16}$'
    ELSE false
  END, false);
$_$;


ALTER FUNCTION "public"."chat_message_is_well_formed"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."chat_message_summary"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") RETURNS "text"
    LANGUAGE "sql" IMMUTABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
  SELECT CASE p_kind
    WHEN 'text' THEN p_content
    WHEN 'trade_proposal' THEN 'Trade proposal'
    WHEN 'trade_result' THEN
      CASE p_payload ->> 'outcome'
        WHEN 'accepted' THEN 'Trade accepted'
        ELSE 'Trade denied'
      END
    WHEN 'trade_completed' THEN 'Trade completed'
    WHEN 'friend_id' THEN 'Shared Friend ID'
  END;
$$;


ALTER FUNCTION "public"."chat_message_summary"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."chat_payload_has_strings"("p_payload" "jsonb", "p_keys" "text"[]) RETURNS boolean
    LANGUAGE "sql" IMMUTABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
  SELECT COALESCE(jsonb_typeof(p_payload) = 'object', false)
     AND NOT EXISTS (
       SELECT 1 FROM unnest(p_keys) AS k
       WHERE jsonb_typeof(p_payload -> k) IS DISTINCT FROM 'string'
          OR p_payload ->> k = ''
     );
$$;


ALTER FUNCTION "public"."chat_payload_has_strings"("p_payload" "jsonb", "p_keys" "text"[]) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."complete_trade"("p_message_id" "uuid", "p_remove_listing" boolean, "p_remove_wishlist" boolean) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_proposal messages;
  v_user_a UUID;
  v_user_b UUID;
  v_is_proposer BOOLEAN;
  v_sent_card_id TEXT;
  v_sent_language TEXT;
  v_received_card_id TEXT;
  v_changes JSONB := '[]'::jsonb;
  v_completed messages;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- Locked so two completions by the same player can't race.
  SELECT * INTO v_proposal FROM messages WHERE id = p_message_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Message not found';
  END IF;

  SELECT user_a, user_b INTO v_user_a, v_user_b
  FROM conversations WHERE id = v_proposal.conversation_id;

  IF v_user_id IS DISTINCT FROM v_user_a
     AND v_user_id IS DISTINCT FROM v_user_b THEN
    RAISE EXCEPTION 'Not authorized to complete this trade';
  END IF;

  IF v_proposal.kind <> 'trade_proposal' THEN
    RAISE EXCEPTION 'Message is not a trade proposal';
  END IF;

  IF v_proposal.payload ->> 'status' <> 'accepted' THEN
    RAISE EXCEPTION 'Trade proposal is not accepted';
  END IF;

  IF EXISTS (SELECT 1 FROM trade_completions
             WHERE proposal_message_id = p_message_id
               AND user_id = v_user_id) THEN
    RAISE EXCEPTION 'Trade already completed';
  END IF;

  v_is_proposer := v_proposal.sender_id = v_user_id;
  IF v_is_proposer THEN
    v_sent_card_id := v_proposal.payload ->> 'offer_card_id';
    v_sent_language := v_proposal.payload ->> 'offer_language';
    v_received_card_id := v_proposal.payload ->> 'receive_card_id';
  ELSE
    v_sent_card_id := v_proposal.payload ->> 'receive_card_id';
    v_sent_language := v_proposal.payload ->> 'receive_language';
    v_received_card_id := v_proposal.payload ->> 'offer_card_id';
  END IF;

  -- A listing has exactly one language (CONTEXT.md), so removing the listing
  -- in the sent language removes the card's listing. Revisit with #9
  -- (listings in several languages).
  IF COALESCE(p_remove_listing, false) AND EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_sent_card_id
      AND type = 'listing'
      AND (v_sent_language = 'ANY' OR language = v_sent_language)
  ) THEN
    v_changes := v_changes || jsonb_build_array(jsonb_build_object(
      'card_id', v_sent_card_id, 'wishlist', null, 'listing', null));
  END IF;

  -- Skipped when the card is also stored as a listing, which removing the
  -- card would take with it.
  IF COALESCE(p_remove_wishlist, false) AND EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_received_card_id
      AND type = 'wishlist'
  ) AND NOT EXISTS (
    SELECT 1 FROM user_cards
    WHERE user_id = v_user_id
      AND card_id = v_received_card_id
      AND type = 'listing'
  ) THEN
    v_changes := v_changes || jsonb_build_array(jsonb_build_object(
      'card_id', v_received_card_id, 'wishlist', null, 'listing', null));
  END IF;

  IF jsonb_array_length(v_changes) > 0 THEN
    PERFORM save_collection_changes(v_changes);
  END IF;

  INSERT INTO trade_completions (proposal_message_id, user_id)
  VALUES (p_message_id, v_user_id);

  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (
    v_proposal.conversation_id,
    v_user_id,
    'trade_completed',
    jsonb_build_object('proposal_message_id', p_message_id::text)
  )
  RETURNING * INTO v_completed;

  RETURN to_jsonb(v_completed);
END;
$$;


ALTER FUNCTION "public"."complete_trade"("p_message_id" "uuid", "p_remove_listing" boolean, "p_remove_wishlist" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."delete_account"() RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_id UUID := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- App data. ON DELETE CASCADE on auth.users would handle most of this,
  -- but being explicit keeps the intent clear and avoids relying on
  -- cascade semantics if FKs ever change.
  DELETE FROM device_tokens    WHERE user_id = v_user_id;
  DELETE FROM trade_conditions WHERE user_id = v_user_id;
  DELETE FROM user_cards       WHERE user_id = v_user_id;
  -- messages cascade via conversations.ON DELETE CASCADE
  DELETE FROM conversations
    WHERE user_a = v_user_id OR user_b = v_user_id;
  DELETE FROM profiles         WHERE user_id = v_user_id;

  -- Finally remove the auth user. This also cascades to any remaining
  -- rows with ON DELETE CASCADE FKs to auth.users.
  DELETE FROM auth.users WHERE id = v_user_id;
END;
$$;


ALTER FUNCTION "public"."delete_account"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_my_pending_proposals"() RETURNS TABLE("other_user_id" "uuid", "offer_card_id" "text", "receive_card_id" "text")
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
  SELECT
    CASE WHEN c.user_a = auth.uid() THEN c.user_b ELSE c.user_a END AS other_user_id,
    m.payload ->> 'offer_card_id' AS offer_card_id,
    m.payload ->> 'receive_card_id' AS receive_card_id
  FROM messages m
  JOIN conversations c ON c.id = m.conversation_id
  WHERE m.sender_id = auth.uid()
    AND m.kind = 'trade_proposal'
    AND m.payload ->> 'status' = 'pending';
$$;


ALTER FUNCTION "public"."get_my_pending_proposals"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_or_create_conversation"("p_other_user_id" "uuid") RETURNS "uuid"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_a UUID;
  v_user_b UUID;
  v_id UUID;
BEGIN
  IF auth.uid() < p_other_user_id THEN
    v_user_a := auth.uid();
    v_user_b := p_other_user_id;
  ELSE
    v_user_a := p_other_user_id;
    v_user_b := auth.uid();
  END IF;

  SELECT id INTO v_id
  FROM conversations
  WHERE user_a = v_user_a AND user_b = v_user_b;

  IF v_id IS NULL THEN
    INSERT INTO conversations (user_a, user_b)
    VALUES (v_user_a, v_user_b)
    ON CONFLICT (user_a, user_b) DO UPDATE
      SET user_a = conversations.user_a
    RETURNING id INTO v_id;
  END IF;

  RETURN v_id;
END;
$$;


ALTER FUNCTION "public"."get_or_create_conversation"("p_other_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_trade_matches"("p_card_id" "text", "p_direction" "text", "p_languages" "text"[], "p_fullart_only" boolean, "p_only_mine" boolean, "p_limit" integer, "p_offset" integer) RETURNS TABLE("send_card_id" "text", "send_language" "text", "receive_card_id" "text", "receive_language" "text", "user_id" "uuid", "player_name" "text", "friend_id" "text", "icon" "text", "last_active_at" timestamp with time zone, "is_perfect" boolean)
    LANGUAGE "plpgsql" STABLE
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
#variable_conflict use_column
BEGIN
  IF p_direction IS NULL OR p_direction NOT IN ('receiving', 'sending') THEN
    RAISE EXCEPTION 'Direction must be receiving or sending, not %', p_direction;
  END IF;

  RETURN QUERY
  WITH
  -- Every swap another player's collection allows that involves p_card_id:
  -- a listing of theirs and a card they accept for it.
  their_swaps AS (
    -- A listing with trade conditions accepts exactly its conditions.
    SELECT listing.user_id,
           listing.card_id AS listed_card,
           listing.language AS listed_language,
           tc.wanted_card_id AS accepted_card,
           tc.wanted_language AS accepted_language
    FROM user_cards listing
    JOIN trade_conditions tc
      ON tc.user_id = listing.user_id
     AND tc.listed_card_id = listing.card_id
    WHERE listing.type = 'listing'
      AND listing.user_id <> auth.uid()
      AND ((p_direction = 'receiving' AND listing.card_id = p_card_id)
        OR (p_direction = 'sending' AND tc.wanted_card_id = p_card_id))

    UNION ALL

    -- A listing without trade conditions accepts the player's wishlist.
    SELECT listing.user_id,
           listing.card_id,
           listing.language,
           wish.card_id,
           wish.language
    FROM user_cards listing
    JOIN user_cards wish
      ON wish.user_id = listing.user_id
     AND wish.type = 'wishlist'
     AND wish.card_id <> listing.card_id
    WHERE listing.type = 'listing'
      AND listing.user_id <> auth.uid()
      AND ((p_direction = 'receiving' AND listing.card_id = p_card_id)
        OR (p_direction = 'sending' AND wish.card_id = p_card_id))
      AND NOT EXISTS (
        SELECT 1 FROM trade_conditions tc
        WHERE tc.user_id = listing.user_id AND tc.listed_card_id = listing.card_id
      )
  ),
  -- The same swaps from the user's side: they send the accepted card and
  -- receive the listed one. Adds what the user's collection says about both.
  candidates AS (
    SELECT s.user_id,
           s.accepted_card AS send_card,
           s.accepted_language,
           s.listed_card AS receive_card,
           s.listed_language AS receive_language,
           CASE p_direction WHEN 'receiving' THEN s.accepted_card
                            ELSE s.listed_card END AS other_card,
           CASE p_direction WHEN 'receiving' THEN s.accepted_language
                            ELSE s.listed_language END AS other_language,
           my_listing.language AS my_listing_language,
           my_conditions.has_any AS my_listing_has_conditions,
           my_conditions.allows_receive AS my_conditions_allow_receive,
           my_wish.has_any AS wishlists_receive,
           my_wish.in_language AS wishlists_receive_in_language
    FROM their_swaps s
    JOIN cards listed ON listed.id = s.listed_card
    JOIN cards accepted
      ON accepted.id = s.accepted_card
     AND accepted.rarity = listed.rarity
    LEFT JOIN user_cards my_listing
      ON my_listing.user_id = auth.uid()
     AND my_listing.card_id = s.accepted_card
     AND my_listing.type = 'listing'
    CROSS JOIN LATERAL (
      SELECT count(*) > 0 AS has_any,
             COALESCE(bool_or(
               tc.wanted_card_id = s.listed_card
               AND (tc.wanted_language = 'ANY'
                 OR s.listed_language = 'ANY'
                 OR tc.wanted_language = s.listed_language)), false) AS allows_receive
      FROM trade_conditions tc
      WHERE tc.user_id = auth.uid() AND tc.listed_card_id = s.accepted_card
    ) my_conditions
    CROSS JOIN LATERAL (
      SELECT count(*) > 0 AS has_any,
             COALESCE(bool_or(
               w.language = 'ANY'
               OR s.listed_language = 'ANY'
               OR w.language = s.listed_language), false) AS in_language
      FROM user_cards w
      WHERE w.user_id = auth.uid()
        AND w.card_id = s.listed_card
        AND w.type = 'wishlist'
    ) my_wish
  ),
  -- Drop what the user's own declarations rule out.
  allowed AS (
    SELECT c.*,
           COALESCE(c.my_listing_language, c.accepted_language) AS send_language,
           c.my_listing_language IS NOT NULL AS lists_send
    FROM candidates c
    WHERE (NOT c.wishlists_receive OR c.wishlists_receive_in_language)
      AND (c.my_listing_language IS NULL OR (
            (c.my_listing_language = 'ANY'
              OR c.accepted_language = 'ANY'
              OR c.my_listing_language = c.accepted_language)
            AND (NOT c.my_listing_has_conditions OR c.my_conditions_allow_receive)))
  ),
  -- Apply the filters and keep one row per other player, other card and the
  -- other card's language as the trade match shows it. (Sending, an unlisted
  -- card the other player wishlists in several languages would otherwise
  -- repeat each card they list; the first send language is kept.)
  filtered AS (
    SELECT DISTINCT ON (a.user_id, a.send_card, a.receive_card,
                        CASE p_direction WHEN 'receiving' THEN a.send_language
                                         ELSE a.receive_language END)
           a.user_id,
           a.send_card,
           a.send_language,
           a.receive_card,
           a.receive_language,
           a.lists_send AND a.wishlists_receive AS perfect
    FROM allowed a
    JOIN cards other_card ON other_card.id = a.other_card
    WHERE (array_length(p_languages, 1) IS NULL
        OR a.other_language = 'ANY'
        OR a.other_language = ANY(p_languages))
      AND (NOT p_fullart_only
        OR (other_card.fullart = true AND other_card.type = 'Trainer'))
      AND (NOT p_only_mine OR CASE p_direction
            WHEN 'receiving' THEN a.lists_send
            ELSE a.wishlists_receive END)
    ORDER BY a.user_id, a.send_card, a.receive_card,
             CASE p_direction WHEN 'receiving' THEN a.send_language
                              ELSE a.receive_language END,
             a.send_language
  ),
  ranked AS (
    SELECT f.*,
           p.player_name AS p_player_name,
           p.friend_id::text AS p_friend_id,
           p.icon AS p_icon,
           p.last_active_at AS p_last_active_at,
           -- The other player could also make a perfect trade with the user
           -- the opposite way round: receiving, they list another card of
           -- this rarity the user wishlists; sending, they wishlist another
           -- one the user lists. For ordering only.
           EXISTS (
             SELECT 1
             FROM user_cards theirs
             JOIN user_cards mine
               ON mine.user_id = auth.uid()
              AND mine.card_id = theirs.card_id
              AND mine.type = CASE p_direction WHEN 'receiving' THEN 'wishlist'
                                               ELSE 'listing' END
             JOIN cards c ON c.id = theirs.card_id
             JOIN cards viewed ON viewed.id = p_card_id AND viewed.rarity = c.rarity
             WHERE theirs.user_id = f.user_id
               AND theirs.type = CASE p_direction WHEN 'receiving' THEN 'listing'
                                                  ELSE 'wishlist' END
               AND theirs.card_id <> p_card_id
               AND (mine.language = 'ANY'
                 OR theirs.language = 'ANY'
                 OR mine.language = theirs.language)
           ) AS has_mutual_match
    FROM filtered f
    JOIN profiles p ON p.user_id = f.user_id
  )
  SELECT r.send_card,
         r.send_language,
         r.receive_card,
         r.receive_language,
         r.user_id,
         r.p_player_name,
         r.p_friend_id,
         r.p_icon,
         r.p_last_active_at,
         r.perfect
  FROM ranked r
  ORDER BY r.perfect DESC,
           r.has_mutual_match DESC,
           r.p_last_active_at DESC NULLS LAST,
           r.user_id, r.send_card, r.receive_card,
           r.send_language, r.receive_language
  LIMIT p_limit OFFSET p_offset;
END;
$$;


ALTER FUNCTION "public"."get_trade_matches"("p_card_id" "text", "p_direction" "text", "p_languages" "text"[], "p_fullart_only" boolean, "p_only_mine" boolean, "p_limit" integer, "p_offset" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."grant_supporter"("p_user_id" "uuid", "p_source" "text") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
BEGIN
  INSERT INTO supporters (user_id, source)
  VALUES (p_user_id, p_source)
  ON CONFLICT (user_id) DO NOTHING;
  RETURN FOUND;
END;
$$;


ALTER FUNCTION "public"."grant_supporter"("p_user_id" "uuid", "p_source" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."migrate_user_data"("p_old_id" "uuid", "p_new_id" "uuid", "p_token" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'extensions', 'pg_temp'
    AS $$
DECLARE
  v_conversation RECORD;
  v_existing_id UUID;
  v_new_user_a UUID;
  v_new_user_b UUID;
  v_source_unread_a INT;
  v_source_unread_b INT;
BEGIN
  IF p_old_id IS NULL OR p_new_id IS NULL OR p_token IS NULL OR p_old_id = p_new_id THEN
    RETURN;
  END IF;

  -- Only the current auth user can migrate INTO their own id.
  IF p_new_id <> auth.uid() THEN
    RAISE EXCEPTION 'Not authorized to migrate into user %', p_new_id;
  END IF;

  -- The caller must prove they controlled p_old_id immediately before linking.
  DELETE FROM user_migration_tokens t
  WHERE t.old_user_id = p_old_id
    AND t.expires_at > now()
    AND t.token_hash = encode(digest(p_token, 'sha256'), 'hex');

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invalid or expired migration token';
  END IF;

  UPDATE profiles
  SET user_id = p_new_id
  WHERE user_id = p_old_id
    AND NOT EXISTS (SELECT 1 FROM profiles WHERE user_id = p_new_id);
  DELETE FROM profiles WHERE user_id = p_old_id;

  INSERT INTO user_cards (user_id, card_id, type, language, created_at)
  SELECT p_new_id, card_id, type, language, created_at
  FROM user_cards
  WHERE user_id = p_old_id
  ON CONFLICT DO NOTHING;
  DELETE FROM user_cards WHERE user_id = p_old_id;

  FOR v_conversation IN
    SELECT *
    FROM conversations
    WHERE user_a = p_old_id OR user_b = p_old_id
    ORDER BY created_at
  LOOP
    IF v_conversation.user_a = p_old_id THEN
      v_new_user_a := LEAST(p_new_id, v_conversation.user_b);
      v_new_user_b := GREATEST(p_new_id, v_conversation.user_b);
      v_source_unread_a := CASE
        WHEN v_new_user_a = p_new_id THEN COALESCE(v_conversation.unread_count_a, 0)
        ELSE COALESCE(v_conversation.unread_count_b, 0)
      END;
      v_source_unread_b := CASE
        WHEN v_new_user_b = p_new_id THEN COALESCE(v_conversation.unread_count_a, 0)
        ELSE COALESCE(v_conversation.unread_count_b, 0)
      END;
    ELSE
      v_new_user_a := LEAST(v_conversation.user_a, p_new_id);
      v_new_user_b := GREATEST(v_conversation.user_a, p_new_id);
      v_source_unread_a := CASE
        WHEN v_new_user_a = p_new_id THEN COALESCE(v_conversation.unread_count_b, 0)
        ELSE COALESCE(v_conversation.unread_count_a, 0)
      END;
      v_source_unread_b := CASE
        WHEN v_new_user_b = p_new_id THEN COALESCE(v_conversation.unread_count_b, 0)
        ELSE COALESCE(v_conversation.unread_count_a, 0)
      END;
    END IF;

    -- If old and new users had a conversation with each other, it becomes a
    -- self-conversation after migration and should not be kept.
    IF v_new_user_a = v_new_user_b THEN
      DELETE FROM conversations WHERE id = v_conversation.id;
      CONTINUE;
    END IF;

    SELECT id INTO v_existing_id
    FROM conversations
    WHERE user_a = v_new_user_a
      AND user_b = v_new_user_b
      AND id <> v_conversation.id;

    IF v_existing_id IS NOT NULL THEN
      UPDATE messages
      SET conversation_id = v_existing_id
      WHERE conversation_id = v_conversation.id;

      UPDATE conversations c
      SET
        last_message_at = GREATEST(
          COALESCE(c.last_message_at, '-infinity'::timestamptz),
          COALESCE(v_conversation.last_message_at, '-infinity'::timestamptz)
        ),
        last_message_text = CASE
          WHEN COALESCE(v_conversation.last_message_at, '-infinity'::timestamptz) >=
               COALESCE(c.last_message_at, '-infinity'::timestamptz)
          THEN v_conversation.last_message_text
          ELSE c.last_message_text
        END,
        unread_count_a = COALESCE(c.unread_count_a, 0) + v_source_unread_a,
        unread_count_b = COALESCE(c.unread_count_b, 0) + v_source_unread_b
      WHERE c.id = v_existing_id;

      DELETE FROM conversations WHERE id = v_conversation.id;
    ELSE
      UPDATE conversations
      SET user_a = v_new_user_a,
          user_b = v_new_user_b,
          unread_count_a = v_source_unread_a,
          unread_count_b = v_source_unread_b
      WHERE id = v_conversation.id;
    END IF;
  END LOOP;

  INSERT INTO trade_conditions (
    user_id,
    listed_card_id,
    wanted_card_id,
    wanted_language,
    created_at
  )
  SELECT
    p_new_id,
    listed_card_id,
    wanted_card_id,
    wanted_language,
    created_at
  FROM trade_conditions
  WHERE user_id = p_old_id
  ON CONFLICT DO NOTHING;
  DELETE FROM trade_conditions WHERE user_id = p_old_id;
END;
$$;


ALTER FUNCTION "public"."migrate_user_data"("p_old_id" "uuid", "p_new_id" "uuid", "p_token" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."on_message_inserted"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
BEGIN
  UPDATE conversations c
  SET last_message_at = COALESCE(NEW.created_at, now()),
      last_message_text =
        chat_message_summary(NEW.kind, NEW.content, NEW.payload),
      unread_count_a = CASE WHEN NEW.sender_id = c.user_b
        THEN COALESCE(c.unread_count_a, 0) + 1 ELSE c.unread_count_a END,
      unread_count_b = CASE WHEN NEW.sender_id = c.user_a
        THEN COALESCE(c.unread_count_b, 0) + 1 ELSE c.unread_count_b END
  WHERE c.id = NEW.conversation_id;
  RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."on_message_inserted"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."respond_to_trade_message"("p_message_id" "uuid", "p_outcome" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_message messages;
  v_user_a UUID;
  v_user_b UUID;
  v_proposal messages;
  v_result messages;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_outcome IS NULL OR p_outcome NOT IN ('accepted', 'denied') THEN
    RAISE EXCEPTION 'Invalid trade outcome';
  END IF;

  SELECT * INTO v_message FROM messages WHERE id = p_message_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Message not found';
  END IF;

  SELECT user_a, user_b INTO v_user_a, v_user_b
  FROM conversations WHERE id = v_message.conversation_id;

  IF v_user_id NOT IN (v_user_a, v_user_b)
     OR v_message.sender_id = v_user_id THEN
    RAISE EXCEPTION 'Not authorized to respond to this trade';
  END IF;

  IF v_message.kind <> 'trade_proposal' THEN
    RAISE EXCEPTION 'Message is not a trade proposal';
  END IF;

  IF v_message.payload ->> 'status' <> 'pending' THEN
    RAISE EXCEPTION 'Trade proposal is no longer pending';
  END IF;

  UPDATE messages
  SET payload = jsonb_set(payload, '{status}', to_jsonb(p_outcome))
  WHERE id = p_message_id
  RETURNING * INTO v_proposal;

  INSERT INTO messages (conversation_id, sender_id, kind, payload)
  VALUES (
    v_message.conversation_id,
    v_user_id,
    'trade_result',
    jsonb_build_object(
      'proposal_message_id', p_message_id::text,
      'outcome', p_outcome,
      'offer_card_id', v_message.payload ->> 'offer_card_id',
      'receive_card_id', v_message.payload ->> 'receive_card_id'
    )
  )
  RETURNING * INTO v_result;

  RETURN jsonb_build_object(
    'proposal', to_jsonb(v_proposal),
    'result', to_jsonb(v_result)
  );
END;
$$;


ALTER FUNCTION "public"."respond_to_trade_message"("p_message_id" "uuid", "p_outcome" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."revoke_purchase_supporter"("p_user_id" "uuid") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
BEGIN
  DELETE FROM supporters
  WHERE user_id = p_user_id AND source = 'purchase';
  RETURN FOUND;
END;
$$;


ALTER FUNCTION "public"."revoke_purchase_supporter"("p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."save_collection_changes"("p_changes" "jsonb") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_change JSONB;
  v_card_id TEXT;
  v_wishlist JSONB;
  v_listing JSONB;
  v_languages TEXT[];
  v_listing_language TEXT;
  v_listing_rarity TEXT;
  v_condition JSONB;
  v_condition_card_id TEXT;
  v_condition_languages TEXT[];
  v_condition_rarity TEXT;
  v_seen TEXT[] := '{}';
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_changes IS NULL OR jsonb_typeof(p_changes) <> 'array' THEN
    RAISE EXCEPTION 'Changes must be a JSON array';
  END IF;

  FOR v_change IN SELECT * FROM jsonb_array_elements(p_changes) LOOP
    IF jsonb_typeof(v_change) <> 'object' THEN
      RAISE EXCEPTION 'Each change must be a JSON object';
    END IF;

    v_card_id := v_change->>'card_id';
    IF v_card_id IS NULL OR v_card_id = '' THEN
      RAISE EXCEPTION 'Each change needs a card_id';
    END IF;
    IF v_card_id = ANY (v_seen) THEN
      RAISE EXCEPTION 'Card % appears more than once', v_card_id;
    END IF;
    v_seen := v_seen || v_card_id;

    v_wishlist := NULLIF(v_change->'wishlist', 'null'::jsonb);
    v_listing := NULLIF(v_change->'listing', 'null'::jsonb);

    IF v_wishlist IS NOT NULL AND v_listing IS NOT NULL THEN
      RAISE EXCEPTION 'Card % cannot be both a wishlist entry and a listing',
        v_card_id;
    END IF;

    -- Replace whatever is stored for this card.
    DELETE FROM public.user_cards
    WHERE user_id = v_user_id AND card_id = v_card_id;
    DELETE FROM public.trade_conditions
    WHERE user_id = v_user_id AND listed_card_id = v_card_id;

    IF v_wishlist IS NOT NULL THEN
      v_languages := public._collection_languages(
        v_wishlist->'languages', format('Wishlist entry %s', v_card_id));

      INSERT INTO public.user_cards (user_id, card_id, type, language)
      SELECT v_user_id, v_card_id, 'wishlist', l FROM unnest(v_languages) l;
    END IF;

    IF v_listing IS NOT NULL THEN
      v_languages := public._collection_languages(
        v_listing->'languages', format('Listing %s', v_card_id));
      IF cardinality(v_languages) <> 1 OR v_languages[1] = 'ANY' THEN
        RAISE EXCEPTION 'Listing % must have exactly one specific language',
          v_card_id;
      END IF;
      v_listing_language := v_languages[1];

      INSERT INTO public.user_cards (user_id, card_id, type, language)
      VALUES (v_user_id, v_card_id, 'listing', v_listing_language);

      IF v_listing->'trade_conditions' IS NOT NULL
         AND v_listing->'trade_conditions' <> 'null'::jsonb THEN
        IF jsonb_typeof(v_listing->'trade_conditions') <> 'array' THEN
          RAISE EXCEPTION 'Trade conditions of listing % must be an array',
            v_card_id;
        END IF;

        SELECT rarity INTO v_listing_rarity
        FROM public.cards WHERE id = v_card_id;

        FOR v_condition IN
          SELECT * FROM jsonb_array_elements(v_listing->'trade_conditions')
        LOOP
          v_condition_card_id := v_condition->>'card_id';
          IF v_condition_card_id IS NULL OR v_condition_card_id = '' THEN
            RAISE EXCEPTION 'Each trade condition of listing % needs a card_id',
              v_card_id;
          END IF;
          IF v_condition_card_id = v_card_id THEN
            RAISE EXCEPTION 'Listing % cannot be its own trade condition',
              v_card_id;
          END IF;

          SELECT rarity INTO v_condition_rarity
          FROM public.cards WHERE id = v_condition_card_id;
          IF v_listing_rarity IS NULL
             OR v_condition_rarity IS DISTINCT FROM v_listing_rarity THEN
            RAISE EXCEPTION
              'Trade condition % must be the same rarity as listing %',
              v_condition_card_id, v_card_id;
          END IF;

          -- A repeat could mix "any language" with specific languages.
          IF EXISTS (SELECT 1 FROM public.trade_conditions
                     WHERE user_id = v_user_id
                       AND listed_card_id = v_card_id
                       AND wanted_card_id = v_condition_card_id) THEN
            RAISE EXCEPTION
              'Trade condition % appears more than once on listing %',
              v_condition_card_id, v_card_id;
          END IF;

          v_condition_languages := public._collection_languages(
            v_condition->'languages',
            format('Trade condition %s of listing %s',
              v_condition_card_id, v_card_id));

          INSERT INTO public.trade_conditions
            (user_id, listed_card_id, wanted_card_id, wanted_language)
          SELECT v_user_id, v_card_id, v_condition_card_id, l
          FROM unnest(v_condition_languages) l;
        END LOOP;
      END IF;
    END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."save_collection_changes"("p_changes" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_trade_conditions"("p_listed_card_id" "text", "p_wanted" "jsonb") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_entry jsonb;
  v_wanted_card text;
  v_lang text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_wanted IS NOT NULL AND jsonb_typeof(p_wanted) <> 'object' THEN
    RAISE EXCEPTION 'Wanted conditions must be a JSON object';
  END IF;

  IF p_wanted IS NOT NULL AND p_wanted <> '{}'::jsonb THEN
    IF NOT EXISTS (
      SELECT 1
      FROM user_cards uc
      WHERE uc.user_id = v_user_id
        AND uc.card_id = p_listed_card_id
        AND uc.type = 'listing'
    ) THEN
      RAISE EXCEPTION 'Listed card must be a listing of the current user';
    END IF;
  END IF;

  DELETE FROM trade_conditions
  WHERE user_id = v_user_id AND listed_card_id = p_listed_card_id;

  IF p_wanted IS NULL OR p_wanted = '{}'::jsonb THEN
    RETURN;
  END IF;

  FOR v_wanted_card, v_entry IN SELECT * FROM jsonb_each(p_wanted) LOOP
    IF jsonb_typeof(v_entry) <> 'array' THEN
      RAISE EXCEPTION 'Wanted languages must be arrays';
    END IF;

    FOR v_lang IN SELECT jsonb_array_elements_text(v_entry) LOOP
      INSERT INTO trade_conditions (user_id, listed_card_id, wanted_card_id, wanted_language)
      VALUES (v_user_id, p_listed_card_id, v_wanted_card, v_lang);
    END LOOP;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."set_trade_conditions"("p_listed_card_id" "text", "p_wanted" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_cards_timestamp"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
  BEGIN
    NEW.updated_at = now();
    RETURN NEW;
  END;
  $$;


ALTER FUNCTION "public"."update_cards_timestamp"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_last_active"() RETURNS "void"
    LANGUAGE "sql"
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
    UPDATE profiles SET last_active_at = now() WHERE user_id = auth.uid();
  $$;


ALTER FUNCTION "public"."update_last_active"() OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."cards" (
    "id" "text" NOT NULL,
    "name" "text" NOT NULL,
    "rarity" "text" NOT NULL,
    "pack" "text" NOT NULL,
    "image" "text",
    "fullart" boolean DEFAULT false NOT NULL,
    "ex" boolean DEFAULT false NOT NULL,
    "type" "text",
    "card_type" "text",
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."cards" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."conversations" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_a" "uuid" NOT NULL,
    "user_b" "uuid" NOT NULL,
    "last_message_at" timestamp with time zone DEFAULT "now"(),
    "last_message_text" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "unread_count_a" integer DEFAULT 0,
    "unread_count_b" integer DEFAULT 0,
    CONSTRAINT "conversations_check" CHECK (("user_a" < "user_b"))
);


ALTER TABLE "public"."conversations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."device_tokens" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "token" "text" NOT NULL,
    "platform" "text" DEFAULT 'android'::"text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."device_tokens" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."feedback" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "type" "text" NOT NULL,
    "description" "text",
    "app_version" "text",
    "platform" "text",
    "status" "text" DEFAULT 'new'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "card_id" "text",
    CONSTRAINT "feedback_description_check" CHECK (("char_length"("description") <= 1000)),
    CONSTRAINT "feedback_status_check" CHECK (("status" = ANY (ARRAY['new'::"text", 'reviewed'::"text", 'in_progress'::"text", 'resolved'::"text", 'closed'::"text"]))),
    CONSTRAINT "feedback_type_check" CHECK (("type" = ANY (ARRAY['bug_report'::"text", 'feature_request'::"text", 'general'::"text", 'card_report'::"text"])))
);


ALTER TABLE "public"."feedback" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."messages" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "conversation_id" "uuid" NOT NULL,
    "sender_id" "uuid" NOT NULL,
    "content" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "kind" "text" NOT NULL,
    "payload" "jsonb",
    CONSTRAINT "messages_well_formed" CHECK ("public"."chat_message_is_well_formed"("kind", "content", "payload"))
);


ALTER TABLE "public"."messages" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" bigint NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "user_id" "uuid",
    "player_name" "text" DEFAULT ''::"text",
    "friend_id" bigint NOT NULL,
    "last_active_at" timestamp with time zone DEFAULT "now"(),
    "icon" "text",
    "preferred_language" "text",
    CONSTRAINT "profiles_player_name_check" CHECK (("length"("player_name") <= 14)),
    CONSTRAINT "profiles_preferred_language_check" CHECK (("preferred_language" = ANY (ARRAY['ENG'::"text", 'JPN'::"text", 'FRA'::"text", 'ITA'::"text", 'DEU'::"text", 'ESP'::"text", 'POR'::"text", 'CHN'::"text", 'KOR'::"text"])))
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


ALTER TABLE "public"."profiles" ALTER COLUMN "id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."profiles_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "public"."supporters" (
    "user_id" "uuid" NOT NULL,
    "source" "text" NOT NULL,
    "granted_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "supporters_source_check" CHECK (("source" = ANY (ARRAY['purchase'::"text", 'beta'::"text", 'launch_offer'::"text"])))
);


ALTER TABLE "public"."supporters" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."trade_completions" (
    "proposal_message_id" "uuid" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "completed_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."trade_completions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."trade_conditions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "listed_card_id" "text" NOT NULL,
    "wanted_card_id" "text" NOT NULL,
    "wanted_language" "text" DEFAULT 'ANY'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "trade_conditions_language_check" CHECK (("wanted_language" = ANY (ARRAY['ANY'::"text", 'ENG'::"text", 'JPN'::"text", 'FRA'::"text", 'ITA'::"text", 'DEU'::"text", 'ESP'::"text", 'POR'::"text", 'CHN'::"text", 'KOR'::"text"])))
);


ALTER TABLE "public"."trade_conditions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_cards" (
    "user_id" "uuid" NOT NULL,
    "card_id" "text" NOT NULL,
    "type" "text" NOT NULL,
    "language" "text" DEFAULT 'ANY'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "user_cards_type_check" CHECK (("type" = ANY (ARRAY['wishlist'::"text", 'listing'::"text"]))),
    CONSTRAINT "valid_language" CHECK (("language" = ANY (ARRAY['ANY'::"text", 'ENG'::"text", 'JPN'::"text", 'FRA'::"text", 'ITA'::"text", 'DEU'::"text", 'ESP'::"text", 'POR'::"text", 'CHN'::"text", 'KOR'::"text"])))
);


ALTER TABLE "public"."user_cards" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_migration_tokens" (
    "old_user_id" "uuid" NOT NULL,
    "token_hash" "text" NOT NULL,
    "expires_at" timestamp with time zone NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."user_migration_tokens" OWNER TO "postgres";


ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."conversations"
    ADD CONSTRAINT "conversations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."conversations"
    ADD CONSTRAINT "conversations_user_a_user_b_key" UNIQUE ("user_a", "user_b");



ALTER TABLE ONLY "public"."device_tokens"
    ADD CONSTRAINT "device_tokens_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."device_tokens"
    ADD CONSTRAINT "device_tokens_user_id_token_key" UNIQUE ("user_id", "token");



ALTER TABLE ONLY "public"."feedback"
    ADD CONSTRAINT "feedback_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."messages"
    ADD CONSTRAINT "messages_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_user_id_key" UNIQUE ("user_id");



ALTER TABLE ONLY "public"."supporters"
    ADD CONSTRAINT "supporters_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."trade_completions"
    ADD CONSTRAINT "trade_completions_pkey" PRIMARY KEY ("proposal_message_id", "user_id");



ALTER TABLE ONLY "public"."trade_conditions"
    ADD CONSTRAINT "trade_conditions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."trade_conditions"
    ADD CONSTRAINT "trade_conditions_user_id_listed_card_id_wanted_card_id_want_key" UNIQUE ("user_id", "listed_card_id", "wanted_card_id", "wanted_language");



ALTER TABLE ONLY "public"."user_cards"
    ADD CONSTRAINT "user_cards_pkey" PRIMARY KEY ("user_id", "card_id", "type", "language");



ALTER TABLE ONLY "public"."user_migration_tokens"
    ADD CONSTRAINT "user_migration_tokens_pkey" PRIMARY KEY ("old_user_id");



CREATE INDEX "idx_conversations_last_msg" ON "public"."conversations" USING "btree" ("last_message_at" DESC);



CREATE INDEX "idx_conversations_user_a" ON "public"."conversations" USING "btree" ("user_a");



CREATE INDEX "idx_conversations_user_b" ON "public"."conversations" USING "btree" ("user_b");



CREATE INDEX "idx_feedback_status" ON "public"."feedback" USING "btree" ("status", "created_at" DESC);



CREATE INDEX "idx_feedback_user" ON "public"."feedback" USING "btree" ("user_id");



CREATE INDEX "idx_messages_conversation" ON "public"."messages" USING "btree" ("conversation_id", "created_at" DESC);



CREATE INDEX "idx_messages_sender_id" ON "public"."messages" USING "btree" ("sender_id");



CREATE INDEX "idx_trade_completions_completed_at" ON "public"."trade_completions" USING "btree" ("completed_at");



CREATE INDEX "idx_trade_completions_user" ON "public"."trade_completions" USING "btree" ("user_id");



CREATE INDEX "idx_user_cards_card_type" ON "public"."user_cards" USING "btree" ("card_id", "type");



CREATE INDEX "idx_user_cards_user_type" ON "public"."user_cards" USING "btree" ("user_id", "type");



CREATE OR REPLACE TRIGGER "cards_updated_at" BEFORE UPDATE ON "public"."cards" FOR EACH ROW EXECUTE FUNCTION "public"."update_cards_timestamp"();



CREATE OR REPLACE TRIGGER "on_message_inserted" AFTER INSERT ON "public"."messages" FOR EACH ROW EXECUTE FUNCTION "public"."on_message_inserted"();



ALTER TABLE ONLY "public"."conversations"
    ADD CONSTRAINT "conversations_user_a_fkey" FOREIGN KEY ("user_a") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."conversations"
    ADD CONSTRAINT "conversations_user_b_fkey" FOREIGN KEY ("user_b") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."device_tokens"
    ADD CONSTRAINT "device_tokens_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."feedback"
    ADD CONSTRAINT "feedback_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."messages"
    ADD CONSTRAINT "messages_conversation_id_fkey" FOREIGN KEY ("conversation_id") REFERENCES "public"."conversations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."messages"
    ADD CONSTRAINT "messages_sender_id_fkey" FOREIGN KEY ("sender_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."supporters"
    ADD CONSTRAINT "supporters_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."trade_completions"
    ADD CONSTRAINT "trade_completions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."trade_conditions"
    ADD CONSTRAINT "trade_conditions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."user_cards"
    ADD CONSTRAINT "user_cards_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."user_migration_tokens"
    ADD CONSTRAINT "user_migration_tokens_old_user_id_fkey" FOREIGN KEY ("old_user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



CREATE POLICY "Authenticated users can read cards" ON "public"."cards" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Authenticated users can read profiles" ON "public"."profiles" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Authenticated users can read trade conditions" ON "public"."trade_conditions" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Authenticated users can view user_cards" ON "public"."user_cards" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Users can delete own trade conditions" ON "public"."trade_conditions" FOR DELETE TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own feedback" ON "public"."feedback" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own trade conditions" ON "public"."trade_conditions" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can manage their own profile" ON "public"."profiles" TO "authenticated" USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can manage their own tokens" ON "public"."device_tokens" TO "authenticated" USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can read own feedback" ON "public"."feedback" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users delete own cards" ON "public"."user_cards" FOR DELETE TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users delete own conversations" ON "public"."conversations" FOR DELETE TO "authenticated" USING ((("auth"."uid"() = "user_a") OR ("auth"."uid"() = "user_b")));



CREATE POLICY "Users insert messages in own conversations" ON "public"."messages" FOR INSERT TO "authenticated" WITH CHECK ((("sender_id" = "auth"."uid"()) AND (("kind" = ANY (ARRAY['text'::"text", 'friend_id'::"text"])) OR (("kind" = 'trade_proposal'::"text") AND (("payload" ->> 'status'::"text") = 'pending'::"text"))) AND (EXISTS ( SELECT 1
   FROM "public"."conversations" "c"
  WHERE (("c"."id" = "messages"."conversation_id") AND (("c"."user_a" = "auth"."uid"()) OR ("c"."user_b" = "auth"."uid"())))))));



CREATE POLICY "Users insert own cards" ON "public"."user_cards" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users insert own conversations" ON "public"."conversations" FOR INSERT TO "authenticated" WITH CHECK (((("auth"."uid"() = "user_a") OR ("auth"."uid"() = "user_b")) AND ("user_a" < "user_b")));



CREATE POLICY "Users see messages in own conversations" ON "public"."messages" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."conversations" "c"
  WHERE (("c"."id" = "messages"."conversation_id") AND (("c"."user_a" = "auth"."uid"()) OR ("c"."user_b" = "auth"."uid"()))))));



CREATE POLICY "Users see own conversations" ON "public"."conversations" FOR SELECT TO "authenticated" USING ((("auth"."uid"() = "user_a") OR ("auth"."uid"() = "user_b")));



CREATE POLICY "Users see own supporter status" ON "public"."supporters" FOR SELECT TO "authenticated" USING (("user_id" = "auth"."uid"()));



CREATE POLICY "Users see own trade completions" ON "public"."trade_completions" FOR SELECT TO "authenticated" USING (("user_id" = "auth"."uid"()));



CREATE POLICY "Users update own conversations" ON "public"."conversations" FOR UPDATE TO "authenticated" USING ((("auth"."uid"() = "user_a") OR ("auth"."uid"() = "user_b")));



ALTER TABLE "public"."cards" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."conversations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."device_tokens" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."feedback" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."messages" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."supporters" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."trade_completions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."trade_conditions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_cards" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_migration_tokens" ENABLE ROW LEVEL SECURITY;




ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";






ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."messages";






-- Added by hand (issue #26): pg_dump writes grants relative to Postgres's
-- built-in defaults, but Supabase's default privileges have already given
-- anon, authenticated and service_role ALL on every object created above.
-- Production revoked many of those. Start these roles from nothing, so the
-- grants below are the whole truth, as they are in production.
REVOKE ALL ON ALL TABLES IN SCHEMA "public" FROM "anon", "authenticated", "service_role";
REVOKE ALL ON ALL SEQUENCES IN SCHEMA "public" FROM "anon", "authenticated", "service_role";
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "public" FROM "anon", "authenticated", "service_role";

GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";






















































































































































REVOKE ALL ON FUNCTION "public"."_collection_languages"("p_languages" "jsonb", "p_what" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."_collection_languages"("p_languages" "jsonb", "p_what" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."begin_user_migration"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."begin_user_migration"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."begin_user_migration"() TO "service_role";



GRANT ALL ON FUNCTION "public"."chat_message_is_well_formed"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "anon";
GRANT ALL ON FUNCTION "public"."chat_message_is_well_formed"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."chat_message_is_well_formed"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "service_role";



GRANT ALL ON FUNCTION "public"."chat_message_summary"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "anon";
GRANT ALL ON FUNCTION "public"."chat_message_summary"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."chat_message_summary"("p_kind" "text", "p_content" "text", "p_payload" "jsonb") TO "service_role";



GRANT ALL ON FUNCTION "public"."chat_payload_has_strings"("p_payload" "jsonb", "p_keys" "text"[]) TO "anon";
GRANT ALL ON FUNCTION "public"."chat_payload_has_strings"("p_payload" "jsonb", "p_keys" "text"[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."chat_payload_has_strings"("p_payload" "jsonb", "p_keys" "text"[]) TO "service_role";



REVOKE ALL ON FUNCTION "public"."complete_trade"("p_message_id" "uuid", "p_remove_listing" boolean, "p_remove_wishlist" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."complete_trade"("p_message_id" "uuid", "p_remove_listing" boolean, "p_remove_wishlist" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."complete_trade"("p_message_id" "uuid", "p_remove_listing" boolean, "p_remove_wishlist" boolean) TO "service_role";



REVOKE ALL ON FUNCTION "public"."delete_account"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."delete_account"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_account"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_my_pending_proposals"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_my_pending_proposals"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_my_pending_proposals"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_or_create_conversation"("p_other_user_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_or_create_conversation"("p_other_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_or_create_conversation"("p_other_user_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_trade_matches"("p_card_id" "text", "p_direction" "text", "p_languages" "text"[], "p_fullart_only" boolean, "p_only_mine" boolean, "p_limit" integer, "p_offset" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_trade_matches"("p_card_id" "text", "p_direction" "text", "p_languages" "text"[], "p_fullart_only" boolean, "p_only_mine" boolean, "p_limit" integer, "p_offset" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_trade_matches"("p_card_id" "text", "p_direction" "text", "p_languages" "text"[], "p_fullart_only" boolean, "p_only_mine" boolean, "p_limit" integer, "p_offset" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."grant_supporter"("p_user_id" "uuid", "p_source" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."grant_supporter"("p_user_id" "uuid", "p_source" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."migrate_user_data"("p_old_id" "uuid", "p_new_id" "uuid", "p_token" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."migrate_user_data"("p_old_id" "uuid", "p_new_id" "uuid", "p_token" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."migrate_user_data"("p_old_id" "uuid", "p_new_id" "uuid", "p_token" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."on_message_inserted"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."on_message_inserted"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."respond_to_trade_message"("p_message_id" "uuid", "p_outcome" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."respond_to_trade_message"("p_message_id" "uuid", "p_outcome" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."respond_to_trade_message"("p_message_id" "uuid", "p_outcome" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."revoke_purchase_supporter"("p_user_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."revoke_purchase_supporter"("p_user_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."save_collection_changes"("p_changes" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."save_collection_changes"("p_changes" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."save_collection_changes"("p_changes" "jsonb") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_trade_conditions"("p_listed_card_id" "text", "p_wanted" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_trade_conditions"("p_listed_card_id" "text", "p_wanted" "jsonb") TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_trade_conditions"("p_listed_card_id" "text", "p_wanted" "jsonb") TO "service_role";



GRANT ALL ON FUNCTION "public"."update_cards_timestamp"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_cards_timestamp"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_cards_timestamp"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_last_active"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_last_active"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_last_active"() TO "service_role";


















GRANT ALL ON TABLE "public"."cards" TO "anon";
GRANT ALL ON TABLE "public"."cards" TO "authenticated";
GRANT ALL ON TABLE "public"."cards" TO "service_role";



GRANT ALL ON TABLE "public"."conversations" TO "anon";
GRANT ALL ON TABLE "public"."conversations" TO "authenticated";
GRANT ALL ON TABLE "public"."conversations" TO "service_role";



GRANT ALL ON TABLE "public"."device_tokens" TO "anon";
GRANT ALL ON TABLE "public"."device_tokens" TO "authenticated";
GRANT ALL ON TABLE "public"."device_tokens" TO "service_role";



GRANT ALL ON TABLE "public"."feedback" TO "anon";
GRANT ALL ON TABLE "public"."feedback" TO "authenticated";
GRANT ALL ON TABLE "public"."feedback" TO "service_role";



GRANT ALL ON TABLE "public"."messages" TO "anon";
GRANT ALL ON TABLE "public"."messages" TO "authenticated";
GRANT ALL ON TABLE "public"."messages" TO "service_role";



GRANT ALL ON TABLE "public"."profiles" TO "anon";
GRANT ALL ON TABLE "public"."profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."profiles" TO "service_role";



GRANT ALL ON SEQUENCE "public"."profiles_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."profiles_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."profiles_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."supporters" TO "service_role";
GRANT SELECT ON TABLE "public"."supporters" TO "authenticated";



GRANT ALL ON TABLE "public"."trade_completions" TO "service_role";
GRANT SELECT ON TABLE "public"."trade_completions" TO "authenticated";



GRANT ALL ON TABLE "public"."trade_conditions" TO "anon";
GRANT ALL ON TABLE "public"."trade_conditions" TO "authenticated";
GRANT ALL ON TABLE "public"."trade_conditions" TO "service_role";



GRANT ALL ON TABLE "public"."user_cards" TO "anon";
GRANT ALL ON TABLE "public"."user_cards" TO "authenticated";
GRANT ALL ON TABLE "public"."user_cards" TO "service_role";



GRANT ALL ON TABLE "public"."user_migration_tokens" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";































