import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../enums/app_mode.dart';
import 'ai_service.dart';
import 'gemini_key_service.dart';
import 'sync/sync_ledger.dart';
import 'sync/sync_service.dart';

/// The four example requests under Ask's question, new each day (owner,
/// 2 Dec 2026): with a Gemini key, the first device opened that day asks
/// Gemini for four for Popcorn and four for Ramen, in the background at
/// start, and sync takes them to the user's other devices (one synced
/// setting, [prefsKey]). The Ask page reads them when it's opened, so one
/// already open keeps the day before's until it's opened again. Without a
/// key, Ask shows its own fixed four.
class AskSuggestions {
  static final AskSuggestions _instance = AskSuggestions._();
  factory AskSuggestions() => _instance;
  AskSuggestions._();

  /// Where they're kept: `{"day": "2026-12-02", "popcorn": [4], "ramen":
  /// [4]}`. Synced as a setting (SyncBridge.isSyncedSetting).
  static const prefsKey = 'ask_daily_suggestions';

  /// For tests: what's asked instead of Gemini, and what "today" is.
  @visibleForTesting
  Future<({List<String> popcorn, List<String> ramen})?> Function(
      List<String> yesterday)? debugGenerate;
  @visibleForTesting
  DateTime Function()? debugNow;

  SharedPreferences? _prefs;
  Future<void>? _refreshing;
  DateTime? _lastTry;

  /// A failed try is tried again at most this often (start, back to the
  /// screen, a key added).
  static const _retryAfter = Duration(minutes: 10);

  bool _listening = false;

  /// [listenForKey] false: tests, which add keys themselves.
  Future<void> init({bool listenForKey = true}) async {
    _prefs = await SharedPreferences.getInstance();
    if (_listening || !listenForKey) return;
    _listening = true;
    // A key added (here, or from another device): today's at once.
    GeminiKeyService().key.addListener(() {
      if (GeminiKeyService().hasKey) unawaited(refresh());
    });
  }

  /// For tests: forgets the last try.
  @visibleForTesting
  void debugReset() {
    _lastTry = null;
    _refreshing = null;
  }

  static String _day(DateTime t) => t.toIso8601String().substring(0, 10);

  DateTime _now() => debugNow?.call() ?? DateTime.now();

  Map<String, dynamic>? _stored() {
    final raw = _prefs?.getString(prefsKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  static List<String>? _four(Object? raw) {
    if (raw is! List) return null;
    final list = [
      for (final s in raw)
        if (s is String && s.isNotEmpty) s
    ];
    return list.length == 4 ? list : null;
  }

  /// The four for [mode] — today's, or the last day's until today's are
  /// in — or null for Ask's own fixed four (no key, or none made yet).
  List<String>? forMode(AppMode mode) {
    if (!GeminiKeyService().hasKey) return null;
    final stored = _stored();
    if (stored == null) return null;
    return _four(stored[mode == AppMode.anime ? 'ramen' : 'popcorn']);
  }

  /// Makes today's, unless they're in already (from this device or, once
  /// the sync running at start has finished, another). Quietly does
  /// nothing without a key, or if Gemini doesn't give them: tried again
  /// later.
  Future<void> refresh() {
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    if (!GeminiKeyService().hasKey) return;
    if (_stored()?['day'] == _day(_now())) return;
    // Another device may have made today's already: what the sync started
    // at launch brings in counts first.
    try {
      await SyncService().settled();
    } catch (_) {}
    final before = _stored();
    if (before?['day'] == _day(_now())) return;
    final last = _lastTry;
    if (last != null && _now().difference(last) < _retryAfter) return;
    _lastTry = _now();
    final yesterday = [
      ...?_four(before?['popcorn']),
      ...?_four(before?['ramen']),
    ];
    final made = await (debugGenerate ??
        (y) => AiService().dailyExamples(yesterday: y))(yesterday);
    if (made == null) return;
    // Another device's came in meanwhile: theirs stand.
    if (_stored()?['day'] == _day(_now())) return;
    await _prefs?.setString(
      prefsKey,
      jsonEncode({
        'day': _day(_now()),
        'popcorn': made.popcorn,
        'ramen': made.ramen,
      }),
    );
    // Out to the other devices.
    SyncLedger().touch('settings', prefsKey);
  }
}
