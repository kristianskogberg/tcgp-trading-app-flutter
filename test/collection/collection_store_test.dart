import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/collection/collection_draft.dart';
import 'package:tcgp_trading_app/collection/collection_store.dart';

import '../support/in_memory_collection_source.dart';

const _me = 'user-1';
const _other = 'user-2';

final _saved = Collection(
  wishlist: [
    WishlistEntry(cardId: 'A1-001', languages: {'ANY'}),
  ],
  listings: [
    Listing(
      cardId: 'A1-002',
      language: 'JPN',
      tradeConditions: [
        TradeCondition(cardId: 'A1-003', languages: {'ANY'}),
      ],
    ),
  ],
);

final _onServerNow = _saved.withChanges({'A1-010': Wishlisted({'FRA'})});

late InMemoryCollectionSource _source;
String? _userId;
String? _preferredLanguage;

/// A new store over the same device cache, like the app after a restart.
CollectionStore _newStore() => CollectionStore.withDependencies(
      source: _source,
      currentUserId: () => _userId,
      preferredLanguage: () async => _preferredLanguage,
    );

/// Leaves [collection] in the device cache for [userId], as a previous
/// session would have.
Future<void> _cacheFromEarlierSession(
  String userId,
  Collection collection,
) async {
  final userBefore = _userId;
  final before = _source.collections[userId];
  _userId = userId;
  _source.collections[userId] = collection;
  await _newStore().ensureLoaded();
  await _settle();
  _userId = userBefore;
  if (before == null) {
    _source.collections.remove(userId);
  } else {
    _source.collections[userId] = before;
  }
  _source.fetchCount = 0;
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Counts [store]'s notifications from now on.
int Function() _countNotifications(CollectionStore store) {
  var count = 0;
  store.addListener(() => count++);
  return () => count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _source = InMemoryCollectionSource(signedInUserId: _me);
    _userId = _me;
    _preferredLanguage = null;
  });

  group('ensureLoaded', () {
    test('fetches an empty collection once, even when a listener calls it',
        () async {
      final store = _newStore();
      store.addListener(() => store.ensureLoaded());

      await store.ensureLoaded();
      await store.ensureLoaded();
      await _settle();

      expect(_source.fetchCount, 1);
      expect(store.collection, Collection());
    });

    test('fetches a collection once, even when a listener calls it', () async {
      _source.collections[_me] = _saved;
      final store = _newStore();
      final notifications = _countNotifications(store);
      store.addListener(() => store.ensureLoaded());

      await store.ensureLoaded();
      await _settle();

      expect(_source.fetchCount, 1);
      expect(store.collection, _saved);
      expect(notifications(), 1);
    });

    test('throws when there is no cache and the fetch fails', () async {
      _source.fetchError = Exception('offline');

      await expectLater(_newStore().ensureLoaded(), throwsException);
    });

    test('tries the fetch again after a failure', () async {
      _source.collections[_me] = _saved;
      _source.fetchError = Exception('offline');
      final store = _newStore();
      await expectLater(store.ensureLoaded(), throwsException);

      _source.fetchError = null;
      await store.ensureLoaded();

      expect(store.collection, _saved);
    });
  });

  group('with a cached collection', () {
    setUp(() => _cacheFromEarlierSession(_me, _saved));

    test('shows it at once, then re-reads the server in the background',
        () async {
      _source.collections[_me] = _onServerNow;
      _source.fetchGate = Completer();
      final store = _newStore();

      await store.ensureLoaded();
      expect(store.collection, _saved);

      _source.fetchGate!.complete();
      await _settle();
      expect(_source.fetchCount, 1);
      expect(store.collection, _onServerNow);
    });

    test('notifies for the re-read only when the server differs', () async {
      _source.collections[_me] = _saved;
      final unchanged = _newStore();
      final unchangedNotifications = _countNotifications(unchanged);
      await unchanged.ensureLoaded();
      await _settle();

      _source.collections[_me] = _onServerNow;
      final changed = _newStore();
      final changedNotifications = _countNotifications(changed);
      await changed.ensureLoaded();
      await _settle();

      // One notification for the cached collection itself.
      expect(unchangedNotifications(), 1);
      expect(changedNotifications(), 2);
    });

    test('does not throw when the fetch fails, and keeps the cache', () async {
      _source.fetchError = Exception('offline');
      final store = _newStore();

      await store.ensureLoaded();
      await _settle();

      expect(store.collection, _saved);
    });
  });

  group('refresh', () {
    test('keeps the collection and its cache when the re-read fails',
        () async {
      _source.collections[_me] = _saved;
      final store = _newStore();
      await store.ensureLoaded();

      _source.collections[_me] = _onServerNow;
      _source.fetchError = Exception('trade conditions unavailable');
      await store.refresh();
      expect(store.collection, _saved);

      final restarted = _newStore();
      await restarted.ensureLoaded();
      expect(restarted.collection, _saved);
    });

    test('discards a re-read that started before a commit', () async {
      _source.collections[_me] = _saved;
      final store = _newStore();
      await store.ensureLoaded();

      _source.fetchGate = Completer();
      final reRead = store.refresh();
      await _settle();
      final change = {'A1-020': Wishlisted({'ANY'})};
      await store.commit(change);
      _source.fetchGate!.complete();
      await reRead;

      expect(store.collection, _saved.withChanges(change));
    });

    test('shares one fetch between concurrent calls', () async {
      final store = _newStore();
      await store.ensureLoaded();
      _source.fetchCount = 0;

      _source.fetchGate = Completer();
      final first = store.refresh();
      final second = store.refresh();
      _source.fetchGate!.complete();
      await Future.wait([first, second]);

      expect(_source.fetchCount, 1);
    });
  });

  group('switching users', () {
    test("never shows the other user's cached collection", () async {
      await _cacheFromEarlierSession(_other, _saved);
      _source.fetchGate = Completer();
      final store = _newStore();

      final loading = store.ensureLoaded();
      await _settle();
      expect(store.collection, Collection());

      _source.fetchGate!.complete();
      await loading;
      expect(store.collection, Collection());
    });

    test('loads the new user after a switch in the same session', () async {
      _source.collections[_me] = _saved;
      _source.collections[_other] = _onServerNow;
      final store = _newStore();
      await store.ensureLoaded();

      _userId = _other;
      await store.ensureLoaded();

      expect(store.collection, _onServerNow);
    });
  });

  group('commit', () {
    test('applies the changes, caches them and notifies', () async {
      final store = _newStore();
      await store.ensureLoaded();
      final notifications = _countNotifications(store);
      final change = {'A1-001': Listed('ENG')};

      await store.commit(change);

      expect(store.collection, Collection().withChanges(change));
      expect(notifications(), 1);
      _source.fetchError = Exception('offline');
      final restarted = _newStore();
      await restarted.ensureLoaded();
      expect(restarted.collection, Collection().withChanges(change));
    });

    test('changes nothing when the save fails', () async {
      _source.collections[_me] = _saved;
      final store = _newStore();
      await store.ensureLoaded();
      final notifications = _countNotifications(store);
      _source.saveError = Exception('rule violated');

      await expectLater(
        store.commit({'A1-001': Listed('ENG')}),
        throwsException,
      );

      expect(store.collection, _saved);
      expect(notifications(), 0);
    });
  });

  group('draft', () {
    test('starts from the collection in the preferred language', () async {
      _source.collections[_me] = _saved;
      _preferredLanguage = 'JPN';
      final store = _newStore();
      await store.ensureLoaded();

      final draft = await store.draft();

      expect(draft.saved, _saved);
      expect(draft.preferredLanguage, 'JPN');
    });

    test('falls back when there is no preferred language', () async {
      final draft = await _newStore().draft();

      expect(draft.preferredLanguage, fallbackPreferredLanguage);
    });
  });

  test("fetchCollectionOf returns another user's collection without trade "
      'conditions', () async {
    _source.collections[_other] = _saved;

    final collection = await _newStore().fetchCollectionOf(_other);

    expect(collection.isListed('A1-002'), isTrue);
    expect(collection.tradeConditionsOf('A1-002'), isEmpty);
    expect(collection.isWishlisted('A1-001'), isTrue);
  });
}
