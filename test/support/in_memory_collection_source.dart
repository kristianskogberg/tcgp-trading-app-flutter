import 'dart:async';

import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/collection/collection_source.dart';

/// Collections kept in memory, for tests of code that reads or saves them.
class InMemoryCollectionSource implements CollectionSource {
  InMemoryCollectionSource({
    required this.signedInUserId,
    Map<String, Collection> collections = const {},
  }) : collections = {...collections};

  /// The user whose collection [save] and [deleteAll] change, like the
  /// session user on the server.
  String signedInUserId;

  final Map<String, Collection> collections;

  /// Thrown by every fetch while set.
  Object? fetchError;

  /// Thrown by every save while set.
  Object? saveError;

  /// While set, a fetch reads the collection at once but returns only when
  /// this completes, so a test can change things while it is in flight.
  Completer<void>? fetchGate;

  int fetchCount = 0;

  @override
  Future<Collection> fetch(
    String userId, {
    required bool withTradeConditions,
  }) async {
    fetchCount++;
    final error = fetchError;
    final collection = collections[userId] ?? Collection();
    if (fetchGate case final gate?) await gate.future;
    if (error != null) throw error;
    if (withTradeConditions) return collection;
    return Collection(
      wishlist: collection.wishlist,
      listings: [
        for (final l in collection.listings)
          Listing(cardId: l.cardId, language: l.language),
      ],
    );
  }

  @override
  Future<void> save(Map<String, CardState> changes) async {
    if (saveError case final error?) throw error;
    collections[signedInUserId] =
        (collections[signedInUserId] ?? Collection()).withChanges(changes);
  }

  @override
  Future<void> deleteAll(String userId) async {
    collections.remove(userId);
  }
}
