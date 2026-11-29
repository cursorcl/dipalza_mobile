import 'package:shared_preferences/shared_preferences.dart';

class CachedListEntry<M> {
  final List<M> items;
  final DateTime savedAt;

  /// ETag con que el server entregó esta lista (para pedirla con If-None-Match).
  final String? etag;

  CachedListEntry({required this.items, required this.savedAt, this.etag});

  bool isStale(Duration ttl) => DateTime.now().difference(savedAt) > ttl;
}

class CachedListStore<M> {
  final String key;
  final String Function(List<M>) toJsonString;
  final List<M> Function(String) fromJsonString;

  CachedListStore({
    required this.key,
    required this.toJsonString,
    required this.fromJsonString,
  });

  String get _dataKey => '${key}_data';

  String get _savedAtKey => '${key}_savedAt';

  String get _etagKey => '${key}_etag';

  Future<CachedListEntry<M>?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_dataKey);
    final savedAtRaw = prefs.getString(_savedAtKey);
    if (raw == null || savedAtRaw == null) return null;

    final savedAt = DateTime.tryParse(savedAtRaw);
    if (savedAt == null) return null;

    try {
      final items = fromJsonString(raw);
      return CachedListEntry<M>(items: items, savedAt: savedAt, etag: prefs.getString(_etagKey));
    } catch (_) {
      return null;
    }
  }

  Future<void> write(List<M> items, {String? etag}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dataKey, toJsonString(items));
    await prefs.setString(_savedAtKey, DateTime.now().toIso8601String());
    if (etag == null) {
      await prefs.remove(_etagKey);
    } else {
      await prefs.setString(_etagKey, etag);
    }
  }

  /// El server confirmó (304) que lo guardado sigue vigente.
  Future<void> marcarRevisado() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_savedAtKey, DateTime.now().toIso8601String());
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_dataKey);
    await prefs.remove(_savedAtKey);
    await prefs.remove(_etagKey);
  }
}
