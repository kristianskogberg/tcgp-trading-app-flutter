-- Local dev seed (issue #26). `supabase db reset` runs it after the
-- migrations. Never run it against production.
--
--   userA  00000000-0000-0000-0000-00000000000a  usera@test.local / salasana
--   userB  00000000-0000-0000-0000-00000000000b  userb@test.local / salasana
--
-- Both are confirmed email users, so they can sign in straight away.
-- userA and userB are always a trade match with each other:
--   userA lists Gengar (A1-122) and wishlists Gardevoir (A1-132),
--   userB lists Gardevoir and wishlists Gengar.
-- Both cards are ◊◊◊ and in English, so each sees the other as a Perfect
-- match.
-- No chat threads, completed trades or supporter rows: tests make those.

-- 1. Cards --------------------------------------------------------------------
-- 50 real cards from the production cards table (the Mewtwo pack), so dev
-- does not depend on tcgp_webscraper.
INSERT INTO public.cards
  (id, name, rarity, pack, image, fullart, ex, type, card_type)
VALUES
  ('A1-001', 'Bulbasaur', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_001_EN_SM.webp', false, false, 'Grass', 'Basic'),
  ('A1-002', 'Ivysaur', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_002_EN_SM.webp', false, false, 'Grass', 'Stage 1'),
  ('A1-003', 'Venusaur', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_003_EN_SM.webp', false, false, 'Grass', 'Stage 2'),
  ('A1-004', 'Venusaur ex', '◊◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_004_EN_SM.webp', false, true, 'Grass', 'Stage 2'),
  ('A1-008', 'Weedle', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_008_EN_SM.webp', false, false, 'Grass', 'Basic'),
  ('A1-009', 'Kakuna', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_009_EN_SM.webp', false, false, 'Grass', 'Stage 1'),
  ('A1-010', 'Beedrill', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_010_EN_SM.webp', false, false, 'Grass', 'Stage 2'),
  ('A1-016', 'Venonat', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_016_EN_SM.webp', false, false, 'Grass', 'Basic'),
  ('A1-017', 'Venomoth', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_017_EN_SM.webp', false, false, 'Grass', 'Stage 1'),
  ('A1-025', 'Scyther', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_025_EN_SM.webp', false, false, 'Grass', 'Basic'),
  ('A1-049', 'Salandit', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_049_EN_SM.webp', false, false, 'Fire', 'Basic'),
  ('A1-050', 'Salazzle', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_050_EN_SM.webp', false, false, 'Fire', 'Stage 1'),
  ('A1-062', 'Tentacool', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_062_EN_SM.webp', false, false, 'Water', 'Basic'),
  ('A1-063', 'Tentacruel', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_063_EN_SM.webp', false, false, 'Water', 'Stage 1'),
  ('A1-066', 'Shellder', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_066_EN_SM.webp', false, false, 'Water', 'Basic'),
  ('A1-067', 'Cloyster', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_067_EN_SM.webp', false, false, 'Water', 'Stage 1'),
  ('A1-068', 'Krabby', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_068_EN_SM.webp', false, false, 'Water', 'Basic'),
  ('A1-069', 'Kingler', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_069_EN_SM.webp', false, false, 'Water', 'Stage 1'),
  ('A1-080', 'Vaporeon', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_080_EN_SM.webp', false, false, 'Water', 'Stage 1'),
  ('A1-083', 'Articuno', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_083_EN_SM.webp', false, false, 'Water', 'Basic'),
  ('A1-084', 'Articuno ex', '◊◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_084_EN_SM.webp', false, true, 'Water', 'Basic'),
  ('A1-107', 'Tynamo', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_107_EN_SM.webp', false, false, 'Lightning', 'Basic'),
  ('A1-108', 'Eelektrik', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_108_EN_SM.webp', false, false, 'Lightning', 'Stage 1'),
  ('A1-109', 'Eelektross', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_109_EN_SM.webp', false, false, 'Lightning', 'Stage 2'),
  ('A1-120', 'Gastly', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_120_EN_SM.webp', false, false, 'Psychic', 'Basic'),
  ('A1-121', 'Haunter', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_121_EN_SM.webp', false, false, 'Psychic', 'Stage 1'),
  ('A1-122', 'Gengar', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_122_EN_SM.webp', false, false, 'Psychic', 'Stage 2'),
  ('A1-123', 'Gengar ex', '◊◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_123_EN_SM.webp', false, true, 'Psychic', 'Stage 2'),
  ('A1-126', 'Mr. Mime', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_126_EN_SM.webp', false, false, 'Psychic', 'Basic'),
  ('A1-127', 'Jynx', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_127_EN_SM.webp', false, false, 'Psychic', 'Basic'),
  ('A1-128', 'Mewtwo', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_128_EN_SM.webp', false, false, 'Psychic', 'Basic'),
  ('A1-129', 'Mewtwo ex', '◊◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_129_EN_SM.webp', false, true, 'Psychic', 'Basic'),
  ('A1-130', 'Ralts', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_130_EN_SM.webp', false, false, 'Psychic', 'Basic'),
  ('A1-131', 'Kirlia', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_131_EN_SM.webp', false, false, 'Psychic', 'Stage 1'),
  ('A1-132', 'Gardevoir', '◊◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_132_EN_SM.webp', false, false, 'Psychic', 'Stage 2'),
  ('A1-151', 'Cubone', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_151_EN_SM.webp', false, false, 'Fighting', 'Basic'),
  ('A1-152', 'Marowak', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_152_EN_SM.webp', false, false, 'Fighting', 'Stage 1'),
  ('A1-154', 'Hitmonlee', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_154_EN_SM.webp', false, false, 'Fighting', 'Basic'),
  ('A1-156', 'Rhyhorn', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_156_EN_SM.webp', false, false, 'Fighting', 'Basic'),
  ('A1-157', 'Rhydon', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_157_EN_SM.webp', false, false, 'Fighting', 'Stage 1'),
  ('A1-172', 'Zubat', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_172_EN_SM.webp', false, false, 'Darkness', 'Basic'),
  ('A1-173', 'Golbat', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_173_EN_SM.webp', false, false, 'Darkness', 'Stage 1'),
  ('A1-174', 'Grimer', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_174_EN_SM.webp', false, false, 'Darkness', 'Basic'),
  ('A1-176', 'Koffing', '◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_176_EN_SM.webp', false, false, 'Darkness', 'Basic'),
  ('A1-184', 'Dragonair', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_184_EN_SM.webp', false, false, 'Dragon', 'Stage 1'),
  ('A1-201', 'Lickitung', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_201_EN_SM.webp', false, false, 'Colorless', 'Basic'),
  ('A1-209', 'Porygon', '◊◊', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_209_EN_SM.webp', false, false, 'Colorless', 'Basic'),
  ('A1-227', 'Bulbasaur', '☆', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_227_EN_SM.webp', true, false, 'Grass', 'Basic'),
  ('A1-239', 'Cubone', '☆', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_239_EN_SM.webp', true, false, 'Fighting', 'Basic'),
  ('A1-242', 'Golbat', '☆', 'Mewtwo', 'https://limitlesstcg.nyc3.cdn.digitaloceanspaces.com/pocket/A1/A1_242_EN_SM.webp', true, false, 'Darkness', 'Stage 1');

-- 2. Test users -----------------------------------------------------------------
-- Confirmed email users with an email identity each. Auth reads the token
-- columns as strings, so they are '' rather than NULL.
INSERT INTO auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new,
  email_change_token_current, email_change, phone_change,
  phone_change_token, reauthentication_token
)
SELECT '00000000-0000-0000-0000-000000000000', u.id, 'authenticated',
       'authenticated', u.email, extensions.crypt('salasana', extensions.gen_salt('bf')),
       now(), '{"provider": "email", "providers": ["email"]}', '{}',
       now(), now(),
       '', '', '', '', '', '', '', ''
FROM (VALUES
  ('00000000-0000-0000-0000-00000000000a'::uuid, 'usera@test.local'),
  ('00000000-0000-0000-0000-00000000000b'::uuid, 'userb@test.local')
) AS u(id, email);

INSERT INTO auth.identities (
  provider_id, user_id, identity_data, provider,
  last_sign_in_at, created_at, updated_at
)
SELECT u.id::text, u.id,
       jsonb_build_object('sub', u.id::text, 'email', u.email,
                          'email_verified', true, 'phone_verified', false),
       'email', now(), now(), now()
FROM auth.users u
WHERE u.id IN ('00000000-0000-0000-0000-00000000000a',
               '00000000-0000-0000-0000-00000000000b');

-- 3. Profiles -----------------------------------------------------------------
INSERT INTO public.profiles
  (user_id, player_name, friend_id, icon, preferred_language)
VALUES
  ('00000000-0000-0000-0000-00000000000a', 'userA', 1111222233334444, 'pikachu.png', 'ENG'),
  ('00000000-0000-0000-0000-00000000000b', 'userB', 5555666677778888, 'eevee.png', 'ENG');

-- 4. Listings and wishlists -------------------------------------------------
-- As save_collection_changes() would store them: a listing is in exactly one
-- language, and a wishlist entry may be in any language (ANY).
INSERT INTO public.user_cards (user_id, card_id, type, language)
VALUES
  -- userA
  ('00000000-0000-0000-0000-00000000000a', 'A1-122', 'listing',  'ENG'), -- Gengar: the match
  ('00000000-0000-0000-0000-00000000000a', 'A1-132', 'wishlist', 'ENG'), -- Gardevoir: the match
  ('00000000-0000-0000-0000-00000000000a', 'A1-002', 'listing',  'JPN'),
  ('00000000-0000-0000-0000-00000000000a', 'A1-063', 'listing',  'ENG'),
  ('00000000-0000-0000-0000-00000000000a', 'A1-129', 'wishlist', 'ANY'),
  ('00000000-0000-0000-0000-00000000000a', 'A1-227', 'wishlist', 'ENG'),
  -- userB
  ('00000000-0000-0000-0000-00000000000b', 'A1-132', 'listing',  'ENG'), -- Gardevoir: the match
  ('00000000-0000-0000-0000-00000000000b', 'A1-122', 'wishlist', 'ENG'), -- Gengar: the match
  ('00000000-0000-0000-0000-00000000000b', 'A1-004', 'listing',  'DEU'),
  ('00000000-0000-0000-0000-00000000000b', 'A1-239', 'listing',  'ENG'),
  ('00000000-0000-0000-0000-00000000000b', 'A1-173', 'wishlist', 'ANY'),
  ('00000000-0000-0000-0000-00000000000b', 'A1-080', 'wishlist', 'ENG');
