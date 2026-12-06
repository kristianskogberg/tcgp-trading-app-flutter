# tcgp_trading_app

A Flutter app for finding trade partners in Pokémon TCG Pocket, backed by
Supabase.

## Environments

| Environment | Supabase | Used for |
|---|---|---|
| **dev** | A local stack in Docker (`supabase start`) | Development and tests |
| **prod** | The hosted Supabase project | Real players |

The app reads its settings from `.env.dev` or `.env.prod`. Create both from
`.env.example`, because the build needs both files to exist. Then pick one with
`--dart-define=ENV=dev|prod`. If you don't pass ENV, **release builds use prod**
and debug builds use dev.

`.env.dev` for the Android emulator, which reaches your machine at `10.0.2.2`:

```
SUPABASE_URL=http://10.0.2.2:54321
SUPABASE_API_KEY=<the Publishable key from `supabase status`>
GOOGLE_WEB_CLIENT_ID=<same as prod>
```

Debug builds allow plain `http` to `10.0.2.2` only
(`android/app/src/debug/res/xml/network_security_config.xml`). Release builds
stay https-only.

## Local Supabase stack

You need the Supabase CLI and Docker Desktop running.

```powershell
supabase start    # start the stack; prints URLs and keys (again: supabase status)
supabase stop     # stop it; the data is kept for the next start
```

On start you get Studio at http://127.0.0.1:54323 and Mailpit, which catches
auth emails, at http://127.0.0.1:54324.

**Google sign-in in dev.** Copy `supabase/.env.example` to `supabase/.env` and
fill in the web OAuth client ID and secret the app already uses. The CLI reads
this file on `supabase start`, so restart the stack after you change it.

**Push notifications do nothing in dev.** Nothing in the database calls the
`push-notification` edge function, and the local stack doesn't run it.

### Seeded test users

`supabase db reset` loads `supabase/seed.sql`:

| | userA | userB |
|---|---|---|
| email | `usera@test.local` | `userb@test.local` |
| password | `salasana` | `salasana` |
| id | `00000000-0000-0000-0000-00000000000a` | `00000000-0000-0000-0000-00000000000b` |

The seed also has 50 real cards (the Mewtwo pack) and is set up so that userA
and userB are always a trade match: userA lists Gengar and wishlists
Gardevoir, and userB does the opposite. It has no chats, completed trades or
supporters, because tests create those themselves.

## Running the app

```powershell
flutter run --dart-define=ENV=dev     # against the local stack (emulator)
flutter run --dart-define=ENV=prod    # against production
flutter build appbundle               # release: prod by default
```

## Database

Every schema change is a file in `supabase/migrations/`. The first one,
`20261206000000_remote_schema.sql`, is the production schema as it was when
this workflow started. The old hand-run scripts are in `supabase/archive/`
for history. Don't run them again.

```powershell
supabase migration new add_something   # creates supabase/migrations/<timestamp>_add_something.sql
# write the SQL, then rebuild the local database from scratch:
supabase db reset                      # all migrations + seed.sql, on the local stack only
supabase test db                       # the pgTAP tests in supabase/tests/
# when it's ready, apply the new migrations to production:
supabase db push                       # asks before applying; production is the linked project
```

`supabase db push` applies only the migrations production hasn't recorded
yet. `supabase db reset` without `--linked` only ever touches the local stack.

> **Before the first `supabase db push`:** production must record the
> baseline as already applied. Otherwise `db push` would run the whole
> baseline against it. Run this once (it changes only the migration history
> table, not the schema). It also retires four migrations from May 2026 that
> production lists but that have no local file:
>
> ```powershell
> supabase migration repair --status reverted 20260501154811 20260501155315 20260501155935 20260501160014
> supabase migration repair --status applied 20261206000000
> supabase migration list   # every row should now have Local and Remote filled in
> ```
>
> Remove this note once it's done.

## Tests

```powershell
flutter test                           # unit and widget tests; skips integration tests
supabase test db                       # database tests (pgTAP), local stack
flutter test test/integration --tags integration --run-skipped
                                       # Dart tests against the local stack as userA and userB
```

The integration tests run on your machine, not on a device, and call the
stack at `http://127.0.0.1:54321`. Run `supabase start` first, and run
`supabase db reset` if earlier runs changed the data.

## Firebase

Firebase files are local-only because they identify your Firebase project.
Generate them with FlutterFire instead of committing them:

```powershell
dart pub global activate flutterfire_cli
flutterfire configure --project <your-firebase-project-id>
```

After that, Android builds need `android/app/google-services.json`, and
Flutter imports `lib/firebase_options.dart`.
