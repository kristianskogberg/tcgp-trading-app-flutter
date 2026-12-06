import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/collection/collection_rows.dart';
import 'package:tcgp_trading_app/collection/collection_source.dart';
import 'package:tcgp_trading_app/utils/async_utils.dart';

/// Reads collections from the `user_cards` and `trade_conditions` tables and
/// saves them through the `save_collection_changes` RPC.
class SupabaseCollectionSource implements CollectionSource {
  final SupabaseClient _client;

  SupabaseCollectionSource([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  @override
  Future<Collection> fetch(
    String userId, {
    required bool withTradeConditions,
  }) async {
    final cardRows = await withTimeout(_client
        .from('user_cards')
        .select('card_id, type, language')
        .eq('user_id', userId));
    final conditionRows = withTradeConditions
        ? await withTimeout(_client
            .from('trade_conditions')
            .select('listed_card_id, wanted_card_id, wanted_language')
            .eq('user_id', userId))
        : const <Map<String, dynamic>>[];
    return collectionFromRows(cardRows: cardRows, conditionRows: conditionRows);
  }

  @override
  Future<void> save(Map<String, CardState> changes) async {
    // See supabase/archive/save_collection_changes.sql.
    await withTimeout(_client.rpc('save_collection_changes', params: {
      'p_changes': changesToSavePayload(changes),
    }));
  }

  @override
  Future<void> deleteAll(String userId) async {
    await withTimeout(
        _client.from('user_cards').delete().eq('user_id', userId));
  }
}
