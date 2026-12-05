import 'package:tcgp_trading_app/collection/collection.dart';

/// Where collections are stored. [CollectionStore] reads and saves the
/// signed-in user's collection through it.
abstract interface class CollectionSource {
  /// [userId]'s collection, all of it or nothing: throws rather than return
  /// a collection missing its trade conditions. Without
  /// [withTradeConditions], every listing comes back with none.
  Future<Collection> fetch(String userId, {required bool withTradeConditions});

  /// Saves the desired state of each changed card of the signed-in user's
  /// collection in one atomic call, or throws and saves nothing.
  /// See docs/adr/0001-collection-writes-via-atomic-rpc.md.
  Future<void> save(Map<String, CardState> changes);

  /// Removes every wishlist entry and listing of [userId].
  Future<void> deleteAll(String userId);
}
