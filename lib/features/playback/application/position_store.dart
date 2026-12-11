import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/app.dart';

/// Локальное сохранение позиции воспроизведения (раздел 3 плана):
/// медиа не должно перезапускаться с нуля при обычном изменении экрана.
class PlaybackPositionStore {
  PlaybackPositionStore(this._ref);

  final Ref _ref;
  static const String _prefsKey = 'playback.positions';

  /// Фидбек 2026-12-11 (исправление): карта позиций ограничена — при
  /// превышении вытесняются самые старые вставки; прежде запись росла
  /// неограниченно (в т.ч. сироты после переименования файлов).
  static const int maxEntries = 100;

  SharedPreferences get _prefs => _ref.read(sharedPreferencesProvider);

  Future<int> load(String key) async {
    final map = _map();
    return map[key] ?? 0;
  }

  Future<void> save(String key, int positionMs) async {
    final map = _map();
    map[key] = positionMs;
    while (map.length > maxEntries) {
      map.remove(map.keys.first); // LinkedHashMap: первая вставка
    }
    await _prefs.setString(_prefsKey, jsonEncode(map));
  }

  Future<void> clear(String key) async {
    final map = _map();
    map.remove(key);
    await _prefs.setString(_prefsKey, jsonEncode(map));
  }

  Map<String, int> _map() {
    final raw = _prefs.getString(_prefsKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded.map((k, v) => MapEntry(k, v is int ? v : 0));
      }
    } on FormatException {
      // Повреждённые данные позиции игнорируем.
    }
    return {};
  }
}

final playbackPositionStoreProvider = Provider<PlaybackPositionStore>(
  (ref) => PlaybackPositionStore(ref),
);
