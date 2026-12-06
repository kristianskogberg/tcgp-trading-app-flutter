// Integration tests against the local Supabase stack, as the seeded userA
// and userB (supabase/seed.sql). They are tagged `integration`, which
// dart_test.yaml skips, so plain `flutter test` leaves them out. Run them
// with:
//
//   supabase start          (and `supabase db reset` for a fresh seed)
//   flutter test test/integration --tags integration --run-skipped
//
// They run on the host, not on a device, so they reach the stack at
// 127.0.0.1. Override with --dart-define=SUPABASE_URL=... and
// --dart-define=SUPABASE_API_KEY=... if yours differs.
@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tcgp_trading_app/models/card.dart';
import 'package:tcgp_trading_app/trading/supabase_trade_match_source.dart';
import 'package:tcgp_trading_app/trading/trade_match.dart';

const _url = String.fromEnvironment('SUPABASE_URL',
    defaultValue: 'http://127.0.0.1:54321');
// The local stack's default publishable key, as `supabase status` prints it.
const _apiKey = String.fromEnvironment('SUPABASE_API_KEY',
    defaultValue: 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH');

const _userA = '00000000-0000-0000-0000-00000000000a';
const _userB = '00000000-0000-0000-0000-00000000000b';
const _gengar = 'A1-122'; // userA lists it, userB wishlists it
const _gardevoir = 'A1-132'; // userB lists it, userA wishlists it

/// A client signed in as one of the seeded users.
Future<SupabaseClient> _signIn(String email) async {
  final client = SupabaseClient(
    _url,
    _apiKey,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  await client.auth.signInWithPassword(email: email, password: 'salasana');
  return client;
}

Future<PocketCard> _card(SupabaseClient client, String id) async =>
    PocketCard.fromJson(
        await client.from('cards').select().eq('id', id).single());

Future<List<TradeMatchRow>> _matches(
  SupabaseClient client,
  String cardId,
  TradeDirection direction,
) async =>
    SupabaseTradeMatchSource(client).fetchPage(
      await _card(client, cardId),
      direction,
      TradeMatchFilter(),
      offset: 0,
      limit: 50,
    );

void main() {
  late SupabaseClient userA;
  late SupabaseClient userB;

  setUpAll(() async {
    userA = await _signIn('usera@test.local');
    userB = await _signIn('userb@test.local');
  });

  tearDownAll(() async {
    await userA.auth.signOut();
    await userB.auth.signOut();
    await userA.dispose();
    await userB.dispose();
  });

  test('userA sees userB as a trade match', () async {
    final rows = await _matches(userA, _gardevoir, TradeDirection.receiving);

    final match = rows.singleWhere(
      (r) => r.userId == _userB && r.sendCardId == _gengar,
    );
    expect(match.playerName, 'userB');
    expect(match.receiveCardId, _gardevoir);
    expect(match.isPerfect, isTrue);
  });

  test('userA sees userB when offering the card userB wishlists', () async {
    final rows = await _matches(userA, _gengar, TradeDirection.sending);

    expect(
      rows.where((r) => r.userId == _userB && r.receiveCardId == _gardevoir),
      hasLength(1),
    );
  });

  test('userB sees userA as a trade match', () async {
    final rows = await _matches(userB, _gengar, TradeDirection.receiving);

    final match = rows.singleWhere(
      (r) => r.userId == _userA && r.sendCardId == _gardevoir,
    );
    expect(match.playerName, 'userA');
    expect(match.isPerfect, isTrue);
  });

  test('a player never sees themselves as a trade match', () async {
    final rows = await _matches(userA, _gardevoir, TradeDirection.receiving);

    expect(rows.where((r) => r.userId == _userA), isEmpty);
  });
}
