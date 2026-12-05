import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tcgp_trading_app/auth/profile_service.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/collection/collection_draft.dart';
import 'package:tcgp_trading_app/collection/collection_rows.dart';
import 'package:tcgp_trading_app/collection/collection_source.dart';
import 'package:tcgp_trading_app/collection/supabase_collection_source.dart';

/// Holds the signed-in user's [Collection]. It loads it once per signed-in
/// user, shows the device cache first and keeps it fresh, saves changes and
/// hands out Collection drafts. It is the only way the app reads or writes
/// collections.
///
/// Listeners are notified only when [collection] changes value, so a listener
/// may call any method here without looping.
class CollectionStore extends ChangeNotifier {
  static final CollectionStore _instance = CollectionStore.withDependencies(
    source: SupabaseCollectionSource(),
    currentUserId: () => Supabase.instance.client.auth.currentUser?.id,
    preferredLanguage: () => ProfileService().getPreferredLanguage(),
  );

  /// The app's store, backed by Supabase.
  factory CollectionStore() => _instance;

  CollectionStore.withDependencies({
    required CollectionSource source,
    required String? Function() currentUserId,
    required Future<String?> Function() preferredLanguage,
    Future<SharedPreferences> Function() preferences =
        SharedPreferences.getInstance,
  })  : _source = source,
        _currentUserId = currentUserId,
        _preferredLanguage = preferredLanguage,
        _preferences = preferences;

  final CollectionSource _source;
  final String? Function() _currentUserId;
  final Future<String?> Function() _preferredLanguage;
  final Future<SharedPreferences> Function() _preferences;

  static const _cacheKey = 'cached_collection_v1';
  static const _cacheUserKey = 'cached_collection_user_id';
  static const _legacyCacheKeys = [
    'cached_user_cards_v2',
    'cached_user_cards_v3',
    'cached_user_cards_user_id',
    'cached_trade_conditions_v2',
  ];

  Collection _collection = Collection();

  /// The collection listeners were last notified of.
  Collection _published = Collection();

  /// Whose collection [_collection] is, or null before the first load.
  String? _userId;

  Future<void>? _firstLoad;
  Future<void>? _fetching;
  String? _fetchingFor;

  /// Bumped whenever [_collection] changes other than by a fetch, so that a
  /// fetch that started earlier is discarded instead of undoing the change.
  int _generation = 0;

  /// The signed-in user's collection as last loaded or saved.
  Collection get collection => _collection;

  /// Loads the signed-in user's collection, once per signed-in user: repeat
  /// calls cost nothing. Completes when a collection is available, from the
  /// device cache or the server. With a cache, the server is re-read in the
  /// background. Throws only if there is no cache and the server read fails.
  /// A later call then tries again.
  Future<void> ensureLoaded() {
    final userId = _currentUserId();
    if (userId == null) return Future.value();
    if (userId != _userId) _startOver(userId);
    return _firstLoad ??= _loadFirst(userId);
  }

  /// Re-reads the signed-in user's collection from the server. Concurrent
  /// calls share one read. Never throws: a failed read is logged and the
  /// collection stays as it was.
  Future<void> refresh() async {
    final userId = _currentUserId();
    if (userId == null) return;
    try {
      if (userId != _userId || _firstLoad == null) {
        await ensureLoaded();
      } else {
        await _fetch(userId);
      }
    } catch (e) {
      debugPrint('Failed to refresh the collection: $e');
    }
  }

  /// A Collection draft of [collection] in the user's Preferred language, or
  /// [fallbackPreferredLanguage] if they have none.
  Future<CollectionDraft> draft() async {
    String? language;
    try {
      language = await _preferredLanguage();
    } catch (e) {
      debugPrint('Failed to read the preferred language: $e');
    }
    return CollectionDraft(_collection, preferredLanguage: language);
  }

  /// Saves the [changes] of a Collection draft in one atomic call and, on
  /// success, applies them to [collection] and the device cache without
  /// reloading. Throws if the save fails; nothing is changed then.
  Future<void> commit(Map<String, CardState> changes) async {
    if (changes.isEmpty) return;
    final userId = _currentUserId();
    if (userId == null) throw Exception('No authenticated user');

    await _source.save(changes);
    _generation++;
    // Not loaded yet: the first load reads the saved collection.
    if (userId != _userId) return;
    _collection = _collection.withChanges(changes);
    _publish();
    await _writeCache(userId, _collection);
  }

  /// Another user's collection, read from the server. Trade conditions are
  /// not included.
  Future<Collection> fetchCollectionOf(String userId) =>
      _source.fetch(userId, withTradeConditions: false);

  /// Removes every wishlist entry and listing of the signed-in user.
  Future<void> deleteAll() async {
    final userId = _currentUserId();
    if (userId == null) return;
    await _source.deleteAll(userId);
    _generation++;
    if (userId != _userId) return;
    _collection = Collection();
    _publish();
    await _writeCache(userId, _collection);
  }

  /// Forgets the collection and its device cache, as on sign-out.
  Future<void> clearCache() async {
    _generation++;
    _userId = null;
    _firstLoad = null;
    _fetching = null;
    _collection = Collection();
    final prefs = await _preferences();
    await prefs.remove(_cacheKey);
    await prefs.remove(_cacheUserKey);
    for (final key in _legacyCacheKeys) {
      await prefs.remove(key);
    }
    _publish();
  }

  // ---------------------------------------------------------------------------

  /// Drops the previous user's collection without notifying: the first load
  /// notifies once it knows what to show.
  void _startOver(String userId) {
    _generation++;
    _userId = userId;
    _firstLoad = null;
    // A fetch still in flight will be discarded, so don't share it.
    _fetching = null;
    _collection = Collection();
  }

  Future<void> _loadFirst(String userId) async {
    try {
      final cached = await _readCache(userId);
      if (userId != _userId) return;
      if (cached != null) {
        _collection = cached;
        _publish();
        unawaited(refresh());
        return;
      }
      _publish();
      await _fetch(userId);
    } catch (_) {
      if (userId == _userId) _firstLoad = null;
      rethrow;
    }
  }

  Future<void> _fetch(String userId) {
    if (_fetching case final fetching? when _fetchingFor == userId) {
      return fetching;
    }
    late final Future<void> fetching;
    fetching = _fetchOnce(userId).whenComplete(() {
      if (identical(_fetching, fetching)) _fetching = null;
    });
    _fetching = fetching;
    _fetchingFor = userId;
    return fetching;
  }

  Future<void> _fetchOnce(String userId) async {
    final generation = _generation;
    final fetched = await _source.fetch(userId, withTradeConditions: true);
    if (generation != _generation || userId != _userId) return;
    _collection = fetched;
    _publish();
    await _writeCache(userId, fetched);
  }

  void _publish() {
    if (_collection == _published) return;
    _published = _collection;
    notifyListeners();
  }

  /// [userId]'s cached collection, or null if the device has none for them.
  Future<Collection?> _readCache(String userId) async {
    try {
      final prefs = await _preferences();
      for (final key in _legacyCacheKeys) {
        await prefs.remove(key);
      }
      if (prefs.getString(_cacheUserKey) != userId) {
        await prefs.remove(_cacheKey);
        await prefs.remove(_cacheUserKey);
        return null;
      }
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return null;
      return collectionFromCache(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Failed to read the cached collection: $e');
      return null;
    }
  }

  Future<void> _writeCache(String userId, Collection collection) async {
    try {
      final prefs = await _preferences();
      await prefs.setString(_cacheKey, jsonEncode(collectionToCache(collection)));
      await prefs.setString(_cacheUserKey, userId);
    } catch (e) {
      debugPrint('Failed to cache the collection: $e');
    }
  }
}
