import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tmdb_service.dart';

/// Which of a series' posters a card shows (see [SeasonPosters]).
enum SeasonPoster {
  /// The series' main one.
  none,

  /// The season being watched's (Continue Watching).
  watching,

  /// A new season's for its first months, then the main one (Trending).
  newest,
}

/// One season's poster (a full address, or null) and when it began.
typedef SeasonArt = ({String? poster, String? airDate});

/// Series' posters by season, from TMDB: a new season usually has its own,
/// while TMDB's lists (and so the cards) only have the series' main one.
///
/// Looked up as cards ask ([request]), at most once a day per show, a few
/// at a time, and kept on the device, so after the first time a card opens
/// on the right one. Listeners hear when any arrive.
class SeasonPosters extends ChangeNotifier {
  static final SeasonPosters _instance = SeasonPosters._();
  factory SeasonPosters() => _instance;
  SeasonPosters._();

  static const String _key = 'season_posters_v1';

  /// How long a new season's poster stands in for the main one.
  static const Duration newFor = Duration(days: 90);

  static const Duration _freshFor = Duration(days: 1);
  static const Duration _retryAfter = Duration(minutes: 10);
  static const int _maxShows = 200;
  static const int _atOnce = 4;

  /// Show id → its seasons, and when they were looked up (ms).
  final Map<String, ({int at, Map<int, SeasonArt> seasons})> _shows = {};

  final List<String> _queue = [];
  final Set<String> _asking = {};
  final Map<String, DateTime> _failed = {};
  Timer? _tell;

  /// Asks TMDB (replaced in tests).
  @visibleForTesting
  Future<Map<int, SeasonArt>?> Function(String id) ask =
      (id) => TMDBService().seasonArt(id);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      for (final e in (jsonDecode(raw) as Map).entries) {
        _shows['${e.key}'] = (
          at: (e.value['at'] as num).toInt(),
          seasons: {
            for (final s in (e.value['s'] as Map).entries)
              int.parse('${s.key}'): (
                poster: s.value[0] as String?,
                airDate: s.value[1] as String?,
              ),
          },
        );
      }
    } catch (e) {
      debugPrint('Season posters unreadable, starting afresh: $e');
      _shows.clear();
    }
  }

  /// The poster [kind] asks for of show [id], [season] being watched — null
  /// for the main one: there's no other, or it isn't known yet.
  String? of(String id, SeasonPoster kind, {int? season, DateTime? now}) {
    final seasons = _shows[id]?.seasons;
    if (seasons == null) return null;
    return switch (kind) {
      SeasonPoster.none => null,
      SeasonPoster.watching => seasons[season]?.poster,
      SeasonPoster.newest => newest(seasons, now ?? DateTime.now()),
    };
  }

  /// The latest season out's poster, if it's a second or later one that
  /// began in the last [newFor].
  static String? newest(Map<int, SeasonArt> seasons, DateTime now) {
    int? latest;
    DateTime? began;
    for (final e in seasons.entries) {
      final date = DateTime.tryParse(e.value.airDate ?? '');
      if (e.key < 1 || date == null || date.isAfter(now)) continue;
      if (latest == null || e.key > latest) {
        latest = e.key;
        began = date;
      }
    }
    if (latest == null || latest < 2) return null;
    return now.difference(began!) > newFor ? null : seasons[latest]!.poster;
  }

  /// Looks show [id]'s seasons up, unless that's been done today.
  void request(String id) {
    final known = _shows[id];
    final now = DateTime.now();
    if (known != null &&
        now.millisecondsSinceEpoch - known.at < _freshFor.inMilliseconds) {
      return;
    }
    final failed = _failed[id];
    if (failed != null && now.difference(failed) < _retryAfter) return;
    if (_asking.contains(id) || _queue.contains(id)) return;
    _queue.add(id);
    _pump();
  }

  void _pump() {
    while (_asking.length < _atOnce && _queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      _asking.add(id);
      unawaited(_lookUp(id));
    }
  }

  Future<void> _lookUp(String id) async {
    Map<int, SeasonArt>? found;
    try {
      found = await ask(id);
    } catch (_) {}
    _asking.remove(id);
    if (found == null) {
      _failed[id] = DateTime.now();
    } else {
      _failed.remove(id);
      _shows[id] =
          (at: DateTime.now().millisecondsSinceEpoch, seasons: found);
      // Several arrive together: said (and stored) once.
      _tell ??= Timer(const Duration(milliseconds: 150), () {
        _tell = null;
        notifyListeners();
        unawaited(_save());
      });
    }
    _pump();
  }

  Future<void> _save() async {
    if (_shows.length > _maxShows) {
      final byAge = _shows.entries.toList()
        ..sort((a, b) => b.value.at.compareTo(a.value.at));
      for (final e in byAge.skip(_maxShows)) {
        _shows.remove(e.key);
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _key,
          jsonEncode({
            for (final e in _shows.entries)
              e.key: {
                'at': e.value.at,
                's': {
                  for (final s in e.value.seasons.entries)
                    '${s.key}': [s.value.poster, s.value.airDate],
                },
              },
          }));
    } catch (e) {
      debugPrint('Season posters not saved: $e');
    }
  }

  /// For tests: forget everything.
  @visibleForTesting
  void reset() {
    _tell?.cancel();
    _tell = null;
    _shows.clear();
    _queue.clear();
    _asking.clear();
    _failed.clear();
  }
}
