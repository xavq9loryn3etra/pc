import 'dart:convert' show jsonDecode;
import 'dart:math' as math;
import 'dart:async' show TimeoutException, unawaited;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:dio/dio.dart';
import 'logo_brightness.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../models/movie.dart';
import 'saved_movies_service.dart';
import 'streaming_link_service.dart';
import 'tv_device.dart';

// ... imports

class _CacheEntry {
  final dynamic data;
  final DateTime timestamp;
  _CacheEntry(this.data) : timestamp = DateTime.now();
  bool isValid(int ttlMinutes) =>
      DateTime.now().difference(timestamp).inMinutes < ttlMinutes;
}

/// The in-memory cache: at most [maxEntries], the oldest written dropped
/// first.
class _BoundedCache {
  static const int maxEntries = 200;
  final Map<String, _CacheEntry> _entries = {};

  _CacheEntry? operator [](String key) => _entries[key];

  void operator []=(String key, _CacheEntry value) {
    _entries.remove(key);
    _entries[key] = value;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  bool containsKey(String key) => _entries.containsKey(key);

  void clear() => _entries.clear();
}

class TMDBService {
  static final TMDBService _instance = TMDBService._internal();
  factory TMDBService() => _instance;
  TMDBService._internal() {
    // One retry, after a pause, when TMDB says it's being asked too often.
    _dio.interceptors.add(InterceptorsWrapper(onError: (e, handler) async {
      final request = e.requestOptions;
      if (e.response?.statusCode != 429 ||
          request.extra['retried429'] == true) {
        return handler.next(e);
      }
      final seconds =
          int.tryParse(e.response?.headers.value('retry-after') ?? '') ?? 1;
      await Future.delayed(Duration(seconds: seconds.clamp(1, 5)));
      if (request.cancelToken?.isCancelled ?? false) return handler.next(e);
      request.extra['retried429'] = true;
      try {
        handler.resolve(await _dio.fetch(request));
      } on DioException catch (retryError) {
        handler.next(retryError);
      }
    }));
  }

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  final String _baseUrl = 'https://api.themoviedb.org/3';
  final String _imageBase = 'https://image.tmdb.org/t/p/w500';
  final String _backdropBase = 'https://image.tmdb.org/t/p/w1280';

  // Simple in-memory cache
  final _BoundedCache _cache = _BoundedCache();

  // Helper to get API Key
  String get _apiKey => dotenv.env['TMDB_API_KEY'] ?? '';

  void clearCache() => _cache.clear();

  /// Whether the TMDB title [m] is out: released (a movie) or first aired
  /// (a series) by today. Trending lists show only these — TMDB's had
  /// films and series not out yet, with nothing to play. One with no date
  /// at all isn't out either (not even announced).
  static bool isOut(Map m) {
    final date = DateTime.tryParse(
        '${m['release_date'] ?? m['first_air_date'] ?? ''}');
    return date != null && !date.isAfter(DateTime.now());
  }

  /// This week's trending movies ([type] 'movie') or series ('tv'), most
  /// trending first — the same filtering as [getTrending].
  Future<List<Movie>> getTrendingOf(String type) async {
    final key = 'trending_$type';
    if (_cache.containsKey(key) && _cache[key]!.isValid(10)) {
      return _cache[key]!.data as List<Movie>;
    }
    try {
      final pages = await Future.wait([
        for (final page in [1, 2])
          _dio.get(
            '$_baseUrl/trending/$type/week',
            queryParameters: {'api_key': _apiKey, 'page': page},
          ),
      ]);
      final movies = [
        for (final response in pages) ...(response.data['results'] as List),
      ]
          .where((m) => !isUnsuitable(m as Map) && isOut(m))
          .map((m) =>
              _formatMovie({...m as Map<String, dynamic>, 'media_type': type}))
          .whereType<Movie>()
          .toList();
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB trending $type error: $e');
      return [];
    }
  }

  /// Whether the movie [m] can be watched at home yet — the details page's
  /// rule (Movie.isCinemaOnly): out on digital, disc or TV somewhere by
  /// now, or, with no such date known, out in cinemas 120 days ago. False
  /// for one not out at all.
  Future<bool> isOutAtHome(Movie m) async {
    final now = DateTime.now();
    final release = DateTime.tryParse(m.releaseDateRaw ?? '');
    if (release == null || release.isAfter(now)) return false;
    final key = 'home_release_${m.id}';
    String? home;
    if (_cache.containsKey(key) && _cache[key]!.isValid(60)) {
      home = _cache[key]!.data as String?;
    } else {
      try {
        final response = await _dio.get(
          '$_baseUrl/movie/${m.id}/release_dates',
          queryParameters: {'api_key': _apiKey},
        );
        for (final country in response.data['results'] as List? ?? const []) {
          for (final d in country['release_dates'] as List? ?? const []) {
            final date = d['release_date']?.toString();
            if (const {4, 5, 6}.contains(d['type']) &&
                date != null &&
                (home == null || date.compareTo(home) < 0)) {
              home = date;
            }
          }
        }
        _cache[key] = _CacheEntry(home);
      } catch (_) {
        // Not known: by the cinema date alone, below.
      }
    }
    final homeDate = DateTime.tryParse(home ?? '');
    if (homeDate != null) return !homeDate.isAfter(now);
    return now.difference(release).inDays >= 120;
  }

  Future<List<Movie>> getTrending() async {
    const key = 'trending';
    if (_cache.containsKey(key) && _cache[key]!.isValid(10)) {
      return _cache[key]!.data as List<Movie>;
    }

    try {
      final response = await _dio.get(
        '$_baseUrl/trending/all/week',
        queryParameters: {'api_key': _apiKey},
      );
      final movies = (response.data['results'] as List)
          .where((m) => !isUnsuitable(m as Map) && isOut(m))
          .map((m) => _formatMovie(m))
          .whereType<Movie>()
          .toList();

      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB Trending Error: $e');
      return [];
    }
  }

  /// The best-rated films and series of all time, by enough people to
  /// count (with fewer, little-known ones came out on top), a film and a
  /// series in turn: Popcorn's Top Rated row. Empty if TMDB couldn't be
  /// asked.
  Future<List<Movie>> topRated() async {
    const key = 'top_rated';
    if (_cache.containsKey(key) && _cache[key]!.isValid(60)) {
      return _cache[key]!.data as List<Movie>;
    }
    try {
      final response = await _dio
          .get(_topRatedUrl)
          .timeout(const Duration(seconds: 6));
      final movies = topRatedByImdb(response.data);
      if (movies.length >= 20) {
        _cache[key] = _CacheEntry(movies);
        return movies;
      }
    } catch (e) {
      print('IMDb top rated error: $e');
    }
    // Not to be had: TMDB's own order.
    Future<List<Movie>> best(String type, int votes) async {
      final pages = await Future.wait([
        for (final page in [1, 2])
          _dio.get(
            '$_baseUrl/discover/$type',
            queryParameters: {
              'api_key': _apiKey,
              'page': page,
              'sort_by': 'vote_average.desc',
              'vote_count.gte': votes,
              'include_adult': false,
            },
          ),
      ]);
      return [
        for (final response in pages) ...(response.data['results'] as List),
      ]
          .where((m) => !isUnsuitable(m as Map) && isOut(m))
          .map((m) =>
              _formatMovie({...m as Map<String, dynamic>, 'media_type': type}))
          .whereType<Movie>()
          .toList();
    }

    try {
      final lists = await Future.wait([best('movie', 8000), best('tv', 2000)]);
      final movies = inTurn(lists[0], lists[1]);
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB top rated error: $e');
      return [];
    }
  }

  static const _topRatedUrl =
      'https://popcorn-organization.github.io/popcorn/top-rated.json';

  /// The Top Rated row from the website's list: its films and its series,
  /// each already in the order of their IMDb rating, in turn.
  @visibleForTesting
  List<Movie> topRatedByImdb(dynamic data) {
    if (data is String) data = jsonDecode(data);
    if (data is! Map) return const [];
    List<Movie> of(dynamic list) => [
          for (final m in list is List ? list.whereType<Map>() : const <Map>[])
            if (!isUnsuitable(m) && isOut(m))
              _formatMovie(Map<String, dynamic>.from(m)),
        ].whereType<Movie>().toList();
    return inTurn(of(data['movies']), of(data['series']));
  }

  /// One of [a], one of [b], and so on; once either runs out, the rest of
  /// the other. Each title once (a page can repeat one).
  static List<Movie> inTurn(List<Movie> a, List<Movie> b) {
    final seen = <String>{};
    return [
      for (var i = 0; i < a.length || i < b.length; i++) ...[
        if (i < a.length && seen.add(a[i].storageKey)) a[i],
        if (i < b.length && seen.add(b[i].storageKey)) b[i],
      ],
    ];
  }

  /// Anime ([isAnime]) series ([type] 'tv') or films ('movie') from
  /// TMDB's discover, sorted by [sort] (most popular right now unless
  /// said), [extra] narrowing it further. Ramen's lists: its home, search
  /// and start screen.
  Future<List<Movie>> discoverAnime(
    String type, {
    String sort = 'popularity.desc',
    Map<String, Object> extra = const {},
    int pages = 1,
  }) async {
    final key = 'anime_${type}_${sort}_$extra$pages';
    if (_cache.containsKey(key) && _cache[key]!.isValid(30)) {
      return _cache[key]!.data as List<Movie>;
    }
    final today = DateTime.now().toIso8601String().substring(0, 10);
    try {
      final responses = await Future.wait([
        for (var page = 1; page <= pages; page++)
          _dio.get(
            '$_baseUrl/discover/$type',
            queryParameters: {
              'api_key': _apiKey,
              'page': page,
              'sort_by': sort,
              'with_genres': '$animationGenre',
              'with_original_language': 'ja',
              'include_adult': false,
              // Not tagged ecchi or hentai (racy anime).
              'without_keywords': _racyKeywords,
              // Out already: not ones only announced.
              if (type == 'tv') 'first_air_date.lte': today,
              if (type == 'movie') 'primary_release_date.lte': today,
              ...extra,
            },
          ),
      ]);
      final seen = <String>{};
      final movies = [
        for (final response in responses) ...(response.data['results'] as List),
      ]
          .where((m) => !isUnsuitable(m as Map))
          .map((m) =>
              _formatMovie({...m as Map<String, dynamic>, 'media_type': type}))
          .whereType<Movie>()
          .where((m) => seen.add(m.id))
          .toList();
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB anime $type error: $e');
      return [];
    }
  }

  /// Whether the title [id] of [type] ('movie' or 'tv') is anime
  /// ([isAnime]); null if TMDB couldn't be asked. For marking titles saved
  /// before the mark existed (SavedMoviesService.markAnime).
  Future<bool?> isAnimeTitle(String id, String type) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/$type/$id',
        queryParameters: {'api_key': _apiKey},
      );
      return isAnime(response.data as Map);
    } on DioException catch (e) {
      // Gone from TMDB: not anime, so it isn't asked about again.
      return e.response?.statusCode == 404 ? false : null;
    } catch (_) {
      return null;
    }
  }

  // TMDB's keywords "ecchi", "etchi", "hentai" and "hentai adaptation",
  // any of them (| is or).
  static const _racyKeywords = '195669|285672|198385|384581';

  /// This week's trending anime of [type], most trending first: TMDB's
  /// trending list (all kinds) narrowed to anime, so a few pages of it.
  Future<List<Movie>> _trendingAnime(String type, {int pages = 5}) async {
    final key = 'trending_anime_$type';
    if (_cache.containsKey(key) && _cache[key]!.isValid(30)) {
      return _cache[key]!.data as List<Movie>;
    }
    try {
      final responses = await Future.wait([
        for (var page = 1; page <= pages; page++)
          _dio.get(
            '$_baseUrl/trending/$type/week',
            queryParameters: {'api_key': _apiKey, 'page': page},
          ),
      ]);
      final seen = <String>{};
      final movies = [
        for (final response in responses) ...(response.data['results'] as List),
      ]
          .where((m) => isAnime(m as Map) && !isUnsuitable(m) && isOut(m))
          .map((m) =>
              _formatMovie({...m as Map<String, dynamic>, 'media_type': type}))
          .whereType<Movie>()
          .where((m) => seen.add(m.id))
          .toList();
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB trending anime $type error: $e');
      return [];
    }
  }

  /// [first], then any of [more] not in it already.
  static List<Movie> _joined(List<Movie> first, List<Movie> more) {
    final ids = {for (final m in first) m.id};
    return [...first, ...more.where((m) => ids.add(m.id))];
  }

  /// The anime series people are watching right now: this week's
  /// trending, then well-known ones with an episode out this week.
  /// (TMDB's own popularity put years-old children's shows first.)
  Future<List<Movie>> popularAnimeSeries() async {
    final now = DateTime.now();
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    final lists = await Future.wait([
      _trendingAnime('tv'),
      discoverAnime('tv', extra: {
        'air_date.gte': day(now.subtract(const Duration(days: 7))),
        'air_date.lte': day(now),
        'vote_count.gte': 100,
      }),
    ]);
    return _joined(lists[0], lists[1]);
  }

  /// Anime films people are watching right now: this week's trending,
  /// then well-known ones.
  Future<List<Movie>> popularAnimeFilms() async {
    final lists = await Future.wait([
      _trendingAnime('movie', pages: 3),
      discoverAnime('movie', extra: const {'vote_count.gte': 200}),
    ]);
    return _joined(lists[0], lists[1]);
  }

  /// Anime series that began in the last four months: this season's,
  /// rated by at least a few people (which leaves out obscure ones).
  Future<List<Movie>> newAnimeSeries() => discoverAnime('tv', extra: {
        'first_air_date.gte': DateTime.now()
            .subtract(const Duration(days: 120))
            .toIso8601String()
            .substring(0, 10),
        'vote_count.gte': 5,
      });

  /// The best-loved anime series of all time (by enough people to count).
  Future<List<Movie>> topRatedAnimeSeries() => discoverAnime('tv',
      sort: 'vote_average.desc', extra: const {'vote_count.gte': 500});

  Future<List<Movie>> search(String query) async {
    final key = 'search_${query.toLowerCase()}';
    if (_cache.containsKey(key) && _cache[key]!.isValid(5)) {
      return _cache[key]!.data as List<Movie>;
    }
    try {
      final response = await _dio.get(
        '$_baseUrl/search/multi',
        queryParameters: {
          'api_key': _apiKey,
          'query': query,
          'include_adult': false,
        },
      );
      final results = (response.data['results'] as List)
          .where((r) =>
              (r['media_type'] == 'movie' || r['media_type'] == 'tv') &&
              !isUnsuitable(r as Map))
          .toList();
      final movies =
          results.map((m) => _formatMovie(m)).whereType<Movie>().toList();
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB Search Error: $e');
      return [];
    }
  }

  // For findTitle's comparisons: made once, not for every result of every
  // search of an answer's titles.
  static final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  /// The [type] ('movie' or 'tv') titled [title], from [year] where given —
  /// how AiService turns a suggested title into one the app can open. Its
  /// best match, or, with no match for that year, the best of any year.
  /// Null when nothing's really called that: TMDB's top result for a
  /// short title can be something else entirely — "Home" (2021) brought
  /// up Spider-Man: No Way Home, and four other films called Home, before
  /// the Malayalam film #Home. [language] (its original language, as
  /// ISO 639-1: "ml") picks between titles the same.
  /// The Wikidata entry (Q…) of the title with TMDB id [id], if it has
  /// one: how its Wikipedia articles are found (see WikipediaPlot).
  Future<String?> wikidataId(String id, {required bool isTv}) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/${isTv ? 'tv' : 'movie'}/$id/external_ids',
        queryParameters: {'api_key': _apiKey},
      );
      final q = response.data['wikidata_id'];
      return q is String && q.isNotEmpty ? q : null;
    } catch (e) {
      print('TMDB external ids error: $e');
      return null;
    }
  }

  /// The title Ask suggested — by [title], and its [year], [type],
  /// original [language] and [country] (ISO codes) — on TMDB. Among those
  /// with the name, the one from that country first (titles share names:
  /// the US, UK and Australian Ghosts — the last listed as "Ghosts
  /// Australia"), then that language, then the nearest year.
  Future<Movie?> findTitle(String title,
      {int? year, String? type, String? language, String? country}) async {
    final isTv = type == 'tv';
    String plain(Object? s) =>
        '${s ?? ''}'.toLowerCase().replaceAll(_notLetterOrDigit, '');
    final wanted = plain(title);
    // How well a result's title (or original title) matches: 2 the same,
    // 1 close (one holds the other, at a similar length), 0 not.
    int match(Map r) {
      var best = 0;
      for (final name in [
        r['title'],
        r['name'],
        r['original_title'],
        r['original_name']
      ]) {
        final got = plain(name);
        if (got.isEmpty) continue;
        if (got == wanted) return 2;
        final shorter = got.length < wanted.length ? got : wanted;
        final longer = got.length < wanted.length ? wanted : got;
        if (longer.contains(shorter) && shorter.length >= longer.length * 0.6) {
          best = 1;
        }
      }
      return best;
    }

    Future<Movie?> lookUp(int? inYear) async {
      try {
        final response = await _dio.get(
          '$_baseUrl/search/${isTv ? 'tv' : 'movie'}',
          queryParameters: {
            'api_key': _apiKey,
            'query': title,
            'include_adult': false,
            if (inYear != null)
              isTv ? 'first_air_date_year' : 'primary_release_year': inYear,
          },
        );
        // The closest match — by title, then language — TMDB's order
        // breaking ties.
        Movie? best;
        var bestMatch = 0;
        for (final r in response.data['results'] as List) {
          if (isUnsuitable(r as Map)) continue;
          var titleMatch = match(r);
          final countries = r['origin_country'];
          final fromCountry = country != null &&
              countries is List &&
              countries.contains(country);
          // From the country asked for, with the name in its own: the same
          // show, named for where it's made ("Ghosts Australia").
          if (titleMatch == 0 &&
              fromCountry &&
              plain(r['name'] ?? r['title']).contains(wanted)) {
            titleMatch = 1;
          }
          if (titleMatch == 0) continue;
          // Only partly the same: not unless it's in the language asked
          // for — "Neera" (Sinhala) isn't "Neeraja" (Malayalam).
          if (titleMatch == 1 &&
              language != null &&
              r['original_language'] != language) {
            continue;
          }
          final date = '${r['first_air_date'] ?? r['release_date'] ?? ''}';
          final found =
              date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null;
          final score = titleMatch * 2 +
              (fromCountry ? 3 : 0) +
              (language != null && r['original_language'] == language ? 1 : 0) +
              (year != null && found != null && (found - year).abs() <= 1
                  ? 1
                  : 0);
          if (score <= bestMatch) continue;
          final movie = _formatMovie({
            ...r as Map<String, dynamic>,
            'media_type': isTv ? 'tv' : 'movie'
          });
          if (movie == null) continue;
          best = movie;
          bestMatch = score;
          if (score == 9) break;
        }
        return best;
      } catch (e) {
        print('TMDB title lookup error: $e');
      }
      return null;
    }

    return await lookUp(year) ?? (year == null ? null : await lookUp(null));
  }

  Future<List<Movie>> searchMulti(String query) async {
    if (query.isEmpty) return [];
    // Short TTL — search results go stale quickly, but this still avoids
    // re-hitting the network for the same query while the user is typing
    // and pausing, or retyping something they already searched for.
    final key = 'searchMulti_${query.toLowerCase()}';
    if (_cache.containsKey(key) && _cache[key]!.isValid(5)) {
      return _cache[key]!.data as List<Movie>;
    }
    try {
      final response = await _dio.get(
        '$_baseUrl/search/multi',
        queryParameters: {
          'api_key': _apiKey,
          'query': query,
          'include_adult': false,
        },
      );

      // Filter out people, only Movies and TV (like Electron app does)
      final results = (response.data['results'] as List)
          .where((r) =>
              (r['media_type'] == 'movie' || r['media_type'] == 'tv') &&
              !isUnsuitable(r as Map))
          .toList();

      final movies =
          results.map((m) => _formatMovie(m)).whereType<Movie>().toList();
      _cache[key] = _CacheEntry(movies);
      return movies;
    } catch (e) {
      print('TMDB Search Error: $e');
      return [];
    }
  }

  // Original languages whose logos read fine alongside the app's English
  // UI: those written in the Latin alphabet (e.g. Lupin's French "LUPIN"),
  // and Indian ones, whose films' logos are nearly always in English
  // letters even when tagged with the film's language (Trance, KGF,
  // Kantara, Devara, Maharaja…). Sinhala too, for viewers in Sri Lanka:
  // Neera's only logo is tagged Sinhala.
  static const _readableLogoLanguages = {
    'fr',
    'es',
    'de',
    'it',
    'pt',
    'nl',
    'sv',
    'da',
    'no',
    'nb',
    'nn',
    'fi',
    'is',
    'pl',
    'cs',
    'sk',
    'sl',
    'hr',
    'bs',
    'sr',
    'hu',
    'ro',
    'tr',
    'et',
    'lv',
    'lt',
    'ga',
    'cy',
    'ca',
    'eu',
    'gl',
    'id',
    'ms',
    'tl',
    'vi',
    'sq',
    'af',
    'sw',
    'mt',
    'lb',
    'hi',
    'ml',
    'ta',
    'te',
    'kn',
    'bn',
    'mr',
    'pa',
    'gu',
    'or',
    'si',
  };

  /// Details are fetched with English / language-neutral images only, so a
  /// non-English production with no English-tagged logo (e.g. Lupin: 34
  /// logos, none English) fell back to a plain text title. When that
  /// happens and its original language is one of [_readableLogoLanguages],
  /// fetch the original-language logos and add them to [data]'s images.
  /// Other scripts (Japanese, Korean, …) keep the English text title.
  Future<void> _addOriginalLanguageLogos(
    dynamic data,
    String type,
    String id,
    CancelToken? cancelToken,
  ) async {
    if (data is! Map) return;
    final images = data['images'];
    final logos = images is Map ? images['logos'] : null;
    if (logos is List && logos.isNotEmpty) return;
    final language = data['original_language'];
    if (language is! String || !_readableLogoLanguages.contains(language)) {
      return;
    }
    try {
      final response = await _dio.get(
        '$_baseUrl/$type/$id/images',
        queryParameters: {
          'api_key': _apiKey,
          'include_image_language': language,
        },
        cancelToken: cancelToken,
      );
      final found = response.data is Map ? response.data['logos'] : null;
      if (found is List && found.isNotEmpty) {
        data['images'] = {
          ...(images is Map ? images : const {}),
          'logos': found,
        };
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      // No logo is fine — the text title is shown instead.
    }
  }

  /// Videos come English-only too, so a film whose trailers are all tagged
  /// with its own language (e.g. Trance's Malayalam one) had none. When
  /// [data] has no YouTube trailer, fetch its original-language videos and
  /// add them to [data]'s — in any language: it's the film's own trailer.
  Future<void> _addOriginalLanguageTrailers(
    dynamic data,
    String type,
    String id,
    CancelToken? cancelToken,
  ) async {
    if (data is! Map) return;
    final videos = data['videos'];
    final results = videos is Map ? videos['results'] : null;
    if (results is List &&
        results.any((v) =>
            v is Map && v['site'] == 'YouTube' && v['type'] == 'Trailer')) {
      return;
    }
    final language = data['original_language'];
    if (language is! String || language == 'en') return;
    try {
      final response = await _dio.get(
        '$_baseUrl/$type/$id/videos',
        queryParameters: {
          'api_key': _apiKey,
          'include_video_language': language,
        },
        cancelToken: cancelToken,
      );
      final found = response.data is Map ? response.data['results'] : null;
      if (found is List && found.isNotEmpty) {
        data['videos'] = {
          'results': [...?(results is List ? results : null), ...found],
        };
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      // No trailer is fine — the Trailer button is hidden.
    }
  }

  /// Adds the original-language logos and trailers [data] lacks (see
  /// above), fetched side by side.
  Future<void> _addOriginalLanguageExtras(
    dynamic data,
    String type,
    String id,
    CancelToken? cancelToken,
  ) =>
      Future.wait([
        _addOriginalLanguageLogos(data, type, id, cancelToken),
        _addOriginalLanguageTrailers(data, type, id, cancelToken),
      ]);

  // Details lookups started by prefetchDetails, by cache key: getDetails
  // joins one rather than fetching the same title again.
  final Map<String, Future<Movie?>> _prefetches = {};

  /// Starts loading [id]'s details ahead of its page — when a finger
  /// touches its poster, say — so the page usually opens filled in.
  /// Without a cancel token: a page that opens meanwhile joins this one
  /// (see getDetails), and mustn't be cancelled by anything else.
  Future<Movie?> prefetchDetails(String id, {String? type}) {
    final key = 'details_${id}_$type';
    final cached = _cache[key];
    if (cached != null && cached.isValid(30)) {
      return Future.value(cached.data as Movie);
    }
    return _prefetches[key] ??= getDetails(id, type: type).whenComplete(() {
      _prefetches.remove(key);
    });
  }

  Future<Movie?> getDetails(String id,
      {String? type, CancelToken? cancelToken}) async {
    final key = 'details_${id}_$type';
    if (_cache.containsKey(key) && _cache[key]!.isValid(30)) {
      return _cache[key]!.data as Movie;
    }
    // Already on its way (prefetchDetails): wait for that instead.
    final prefetch = _prefetches[key];
    if (prefetch != null) {
      try {
        final movie = await prefetch;
        if (movie != null) return movie;
      } catch (_) {
        // Fetch it ourselves below.
      }
    }
    // Only a movie or a show (or, with no type, either).
    if (type != null && type != 'movie' && type != 'tv') return null;
    // Resolved alongside the details request (cached after the first).
    final watchCountry = _watchCountry();

    // 1. Try Movie (unless explicitly TV)
    if (type != 'tv') {
      try {
        final response = await _dio.get(
          '$_baseUrl/movie/$id',
          queryParameters: {
            'api_key': _apiKey,
            'append_to_response':
                'credits,videos,images,release_dates,external_ids,watch/providers',
            'include_image_language': 'en,null',
          },
          cancelToken: cancelToken,
        );
        // The IMDb rating looked up while the rest is.
        final imdb = _imdbRatingFor(response.data, 'movie');
        await _addOriginalLanguageExtras(
            response.data, 'movie', id, cancelToken);
        // A black logo can come first (see LogoBrightness).
        await LogoBrightness().preferLight(response.data, _imageBase);
        response.data['_imdb_rating'] = await imdb;
        final movie = _formatMovieDetails(response.data,
            isTv: false, watchCountry: await watchCountry);
        _cache[key] = _CacheEntry(movie);
        return movie;
      } catch (e) {
        if (e is DioException && CancelToken.isCancel(e)) rethrow;
        // It may be a show with that id, but only if TMDB has no such
        // movie: any other failure (offline, a server error) is just a
        // failure, not a reason to look for a show.
        final notFound = e is DioException && e.response?.statusCode == 404;
        if (type == 'movie' || !notFound) return null;
      }
    }

    // 2. Try TV
    try {
      final response = await _dio.get(
        '$_baseUrl/tv/$id',
        queryParameters: {
          'api_key': _apiKey,
          'append_to_response':
              'credits,videos,images,content_ratings,external_ids,watch/providers',
          'include_image_language': 'en,null',
        },
        cancelToken: cancelToken,
      );
      final imdb = _imdbRatingFor(response.data, 'tv');
      await _addOriginalLanguageExtras(response.data, 'tv', id, cancelToken);
      await LogoBrightness().preferLight(response.data, _imageBase);
      final split = await _splitSeasons(id, response.data['seasons']);
      response.data['_imdb_rating'] = await imdb;
      if (split != null) {
        response.data['seasons'] = [
          ...(response.data['seasons'] as List)
              .where((s) => s['season_number'] == 0),
          for (final e in split.entries)
            {
              'id': -e.key,
              'season_number': e.key,
              'episode_count': e.value.length,
            },
        ];
      }
      final movie = _formatMovieDetails(response.data,
          isTv: true, watchCountry: await watchCountry);
      _cache[key] = _CacheEntry(movie);
      return movie;
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      print('TMDB Details Error: $e');
      return null;
    }
  }

  /// A person's photo: TMDB's h632 tier, sharp in the cast row's circles
  /// circles and the person sheet (w185 was soft at that size).
  static String? _profileUrl(Object? path) =>
      path is String ? 'https://image.tmdb.org/t/p/h632$path' : null;

  /// A person's page: their details and every movie and show they've been
  /// in or made: their best known (by TMDB's vote count — popularity also
  /// counts recent buzz, which put minor new things above their classics),
  /// newest first.
  /// Talk shows, award shows and the like are left out: TMDB lists those
  /// as credits too, for a "Self" appearance.
  Future<Person?> getPerson(int id) async {
    final key = 'person_$id';
    final cached = _cache[key];
    if (cached != null && cached.isValid(60)) return cached.data as Person;
    try {
      final response = await _dio.get(
        '$_baseUrl/person/$id',
        queryParameters: {
          'api_key': _apiKey,
          'append_to_response': 'combined_credits',
        },
      );
      final p = response.data as Map<String, dynamic>;
      final credits = p['combined_credits'] as Map? ?? const {};
      final seen = <String>{};
      final entries = <Map<String, dynamic>>[
        for (final c in [
          ...(credits['cast'] as List? ?? const []),
          ...(credits['crew'] as List? ?? const []),
        ])
          if (c is Map<String, dynamic> &&
              c['poster_path'] != null &&
              (c['media_type'] == 'movie' || c['media_type'] == 'tv') &&
              !isUnsuitable(c) &&
              // Not talk shows, news and the like (TMDB genre ids).
              !((c['genre_ids'] as List?)
                      ?.any((g) => g == 10767 || g == 10763 || g == 10764) ??
                  false) &&
              c['character'] != 'Self' &&
              c['character'] != 'Himself' &&
              c['character'] != 'Herself' &&
              seen.add('${c['media_type']}_${c['id']}'))
            c,
      ]..sort((a, b) => ((b['vote_count'] as num?) ?? 0)
          .compareTo((a['vote_count'] as num?) ?? 0));
      final bio = p['biography'];
      // Who they played ("as Tony Stark"), or their job ("Director").
      String? role(Map<String, dynamic> c) {
        final character = c['character']?.toString().trim() ?? '';
        if (character.isNotEmpty) return 'as $character';
        final job = c['job']?.toString().trim() ?? '';
        return job.isEmpty ? null : job;
      }

      final path = p['profile_path'];
      final person = Person(
        id: id,
        name: p['name']?.toString() ?? '',
        profileUrl: _profileUrl(path),
        // A weak TV: TMDB's 632-tall one rather than the original.
        photoUrl: path is String
            ? 'https://image.tmdb.org/t/p/'
                '${TvDevice.isLowMemory ? 'h632' : 'original'}$path'
            : null,
        movieCount: entries.where((c) => c['media_type'] == 'movie').length,
        showCount: entries.where((c) => c['media_type'] == 'tv').length,
        roles: {
          for (final c in entries)
            if (role(c) case final r?) '${c['media_type']}_${c['id']}': r,
        },
        biography: bio is String ? bio.trim() : '',
        knownFor: p['known_for_department'] as String?,
        birthday: p['birthday'] as String?,
        deathday: p['deathday'] as String?,
        placeOfBirth: p['place_of_birth'] as String?,
        credits: entries.take(60).map(_formatMovie).whereType<Movie>().toList()
          // Newest first; undated (unannounced) ones last.
          ..sort((a, b) =>
              (b.releaseDateRaw ?? '').compareTo(a.releaseDateRaw ?? '')),
      );
      _cache[key] = _CacheEntry(person);
      return person;
    } catch (e) {
      print('Error fetching person $id: $e');
      return null;
    }
  }

  // Words in a title that mark it as pornographic, whatever TMDB says.
  // Not "MILF": it also names real, mainstream titles (MILF of Norway, a
  // comedy-drama rated 12; the French comedy MILF), so those are left to
  // the other checks in [isUnsuitable]. "Busty" and "horny" stay: titles
  // with them are almost all unlabelled softcore.
  static final _explicitTitle = RegExp(
    r'(?<![A-Za-z])(porn|porno|pornographic|xxx|x\.x\.x|boob|boobs|tits|titty|titties|'
    r'hentai|nsfw|blowjob|gangbang|creampie|bukkake|busty|horny|'
    r'camgirl|onlyfans)(?![A-Za-z])',
    caseSensitive: false,
  );

  /// TMDB's genres for talk shows, news, reality TV and documentaries
  /// (Jimmy Kimmel Live!, The Daily Show, Survivor, "The Making of Dune"):
  /// not what the app is for.
  static const _notStories = {10767, 10763, 10764, 99};

  // Titles of behind-the-scenes extras ("Dune: Behind the Scenes",
  // "Oppenheimer Featurette", "Making-of"), which TMDB doesn't always mark
  // as documentaries. Not "The Making of a Lady" (a drama).
  static final _extrasTitle = RegExp(
    r'(?<![A-Za-z])(behind[- ]the[- ]scenes|featurettes?|making[- ]of(?![- ]+(a|an)(?![A-Za-z]))|'
    r'deleted scenes|gag reel|bloopers)(?![A-Za-z])',
    caseSensitive: false,
  );

  /// TMDB's Music, Comedy and TV Movie genres.
  static const _music = 10402, _comedy = 35, _tvMovie = 10770;

  /// The genre ids of the TMDB title [m]: a list result names them by
  /// number (genre_ids), a details one in full (genres).
  static List<Object?> _genreIds(Map m) {
    final genres = m['genre_ids'] ?? m['genres'];
    return genres is List
        ? [for (final g in genres) g is Map ? g['id'] : g]
        : const [];
  }

  /// TMDB's keywords for stand-up comedy: "stand-up comedy", "stand-up",
  /// "stand up", "stand-up specials", "comedy special", and the Mexican,
  /// Danish (two) and British ones. Not "stand-up comedian": that's also
  /// films about one (Joker).
  static const _standUpKeywords =
      '9716|388444|388445|356038|362573|369300|357799|359845|371153';

  /// Stand-up specials ("movie_823754", "tv_819"), from TMDB's stand-up
  /// keywords: TMDB files them as plain Comedy, the same as Superbad, so
  /// only the keyword tells them apart. Saved, and fetched again weekly
  /// (see [loadTaggedLists]).
  @visibleForTesting
  static Set<String> standUpSpecials = {};

  // Its saved time is under '<key>_at' (see _due), as before.
  static const _standUpPrefsKey = 'standup_specials';

  /// Whether a title tagged stand-up is a special itself — Comedy (or a
  /// TV movie) only. A sitcom about a comedian also has Drama (Louie),
  /// and stays.
  static bool _isOnlyComedy(Map m) =>
      _genreIds(m).every((g) => g == _comedy || g == _tvMovie);

  /// TMDB's keywords for softcore: "pink film", "softcore", "erotic
  /// movie", "roman porno", "pinku eiga", "gay pinku", "erotic" and
  /// "sexploitation".
  static const _eroticKeywords =
      '159551|155477|190370|348517|381597|374679|256466|10053';

  /// Softcore films ("movie_1225795"), from TMDB's keywords for it, with
  /// under 100 votes: TMDB doesn't mark them adult — Japan's "pink films"
  /// (Kimono Madam, A Kimono Chaste Wife) came up in search. The few
  /// well-known films tagged so (Nymphomaniac, Antichrist) aren't in it.
  /// Not series: their tags take in mainstream anime. Saved, and fetched
  /// again weekly (see [loadTaggedLists]).
  @visibleForTesting
  static Set<String> eroticFilms = {};

  static const _eroticPrefsKey = 'erotic_films';

  /// Loads the lists of titles kept out by TMDB's keywords — stand-up
  /// specials, softcore films — saved last time; one a week old, or not
  /// there yet, is fetched again in the background.
  Future<void> loadTaggedLists() async {
    final prefs = await SharedPreferences.getInstance();
    standUpSpecials = _savedList(prefs, _standUpPrefsKey);
    eroticFilms = _savedList(prefs, _eroticPrefsKey);
    if (_due(prefs, _standUpPrefsKey, standUpSpecials)) {
      unawaited(_refreshTagged(
        prefs,
        _standUpPrefsKey,
        keywords: _standUpKeywords,
        types: const ['movie', 'tv'],
        keep: _isOnlyComedy,
        found: (ids) => standUpSpecials = ids,
      ));
    }
    if (_due(prefs, _eroticPrefsKey, eroticFilms)) {
      // Some 290 pages: the low-voted ones are most of them.
      unawaited(_refreshTagged(
        prefs,
        _eroticPrefsKey,
        keywords: _eroticKeywords,
        types: const ['movie'],
        query: const {'vote_count.lte': '99'},
        keep: (_) => true,
        found: (ids) => eroticFilms = ids,
      ));
    }
  }

  static Set<String> _savedList(SharedPreferences prefs, String key) =>
      (prefs.getStringList(key) ?? const []).toSet();

  static bool _due(SharedPreferences prefs, String key, Set<String> list) {
    final at =
        DateTime.fromMillisecondsSinceEpoch(prefs.getInt('${key}_at') ?? 0);
    return list.isEmpty ||
        DateTime.now().difference(at) >= const Duration(days: 7);
  }

  /// Every title of [types] TMDB tags with any of [keywords] (and
  /// [query]) that [keep] takes, as "movie_123": saved under [key] and
  /// handed to [found].
  Future<void> _refreshTagged(
    SharedPreferences prefs,
    String key, {
    required String keywords,
    required List<String> types,
    Map<String, String> query = const {},
    required bool Function(Map) keep,
    required void Function(Set<String>) found,
  }) async {
    try {
      final ids = <String>{};
      for (final type in types) {
        Future<Map> page(int n) async => (await _dio.get(
              '$_baseUrl/discover/$type',
              queryParameters: {
                'api_key': _apiKey,
                'with_keywords': keywords,
                ...query,
                'page': n,
              },
            ))
                .data as Map;
        final first = await page(1);
        final total =
            math.min((first['total_pages'] as num?)?.toInt() ?? 1, 500);
        final pages = [first];
        // Ten at a time, not all at once.
        for (var from = 2; from <= total; from += 10) {
          pages.addAll(await Future.wait([
            for (var n = from; n < from + 10 && n <= total; n++) page(n),
          ]));
        }
        for (final p in pages) {
          for (final r in p['results'] as List? ?? const []) {
            if (r is Map && keep(r)) ids.add('${type}_${r['id']}');
          }
        }
      }
      if (ids.isEmpty) return;
      found(ids);
      _cache.clear(); // Lists fetched before now may hold some.
      await prefs.setStringList(key, ids.toList());
      await prefs.setInt('${key}_at', DateTime.now().millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('$key not fetched: $e');
    }
  }

  // Explicit words in Japanese, Chinese and Korean titles, which have no
  // spaces between words: 巨乳 (big breasts), 淫 (lewd), 痴漢 (groper),
  // 痴女, 熟女 (mature woman), 人妻 (married woman), 変態 (pervert), 官能
  // (sensual), 色情 (erotic), 悶絶, 凌辱/陵辱/強姦 (rape), 調教, 緊縛
  // (bondage), ポルノ (porno), エロ (ero), 에로 (ero), 야동 (porn clip),
  // 三級/三级 (Category III). Kimono Madam is 和服巨乳妻 不倫・淫乱・悶絶.
  static final _explicitCjk = RegExp(
      '巨乳|淫|痴漢|痴女|熟女|人妻|変態|官能|色情|悶絶|凌辱|陵辱|強姦|調教|緊縛'
      '|ポルノ|エロ|에로|야동|三級|三级');

  // The same in English (and Japanese romanised: chikan, groper).
  static final _explicitEnglish = RegExp(
      r'(?<![A-Za-z])(grop(e|es|ed|ing|er|ers)|chikan|softcore|erotica?'
      r'|erotomaniac|lewd)(?![A-Za-z])',
      caseSensitive: false);

  /// The languages whose unlabelled films, with no genre and next to no
  /// votes, are mostly softcore (Wet Kimono): Japanese, Korean, Chinese.
  static const _softcoreLanguages = {'ja', 'ko', 'zh', 'cn'};

  /// A TMDB result never to show: one marked adult, one with an explicit
  /// word in its title, a talk, news or reality show, a documentary or
  /// behind-the-scenes extra, a concert film or stand-up special, or an
  /// upload with no genre, no
  /// release date and no ratings at all — "Super Boobs: Volume 1" and its
  /// sequels aren't marked adult, so `include_adult: false` let them into
  /// search. Real titles, however small (Neera), have at least one of
  /// those.
  static bool isUnsuitable(Map m) {
    if (m['adult'] == true) return true;
    final titles = [
      m['title'],
      m['name'],
      m['original_title'],
      m['original_name'],
    ].whereType<String>().join(' ');
    if (_explicitTitle.hasMatch(titles)) return true;
    if (_explicitCjk.hasMatch(titles) || _explicitEnglish.hasMatch(titles)) {
      return true;
    }
    if (_extrasTitle.hasMatch(titles)) return true;
    final genres = m['genre_ids'] ?? m['genres'];
    final ids = _genreIds(m);
    if (ids.any(_notStories.contains)) return true;
    // Concert films (Taylor Swift: The Eras Tour, Coldplay: Live 2012)
    // are Music alone; musicals (The Greatest Showman) have other genres.
    if (ids.contains(_music) &&
        ids.every((g) => g == _music || g == _tvMovie)) {
      return true;
    }
    final type = m['media_type'] ?? (m.containsKey('title') ? 'movie' : 'tv');
    if (standUpSpecials.contains('${type}_${m['id']}') && _isOnlyComedy(m)) {
      return true;
    }
    if (type == 'movie' && eroticFilms.contains('movie_${m['id']}')) {
      return true;
    }
    final date = (m['release_date'] ?? m['first_air_date'] ?? '').toString();
    final votes = (m['vote_count'] as num?) ?? 0;
    final noGenre = genres is! List || genres.isEmpty;
    // A Japanese, Korean or Chinese film with no genre and next to no
    // votes: mostly unlabelled softcore (Wet Kimono). Not other
    // languages': a small Sinhala film can be just as bare (Neera).
    if (noGenre &&
        votes < 10 &&
        _softcoreLanguages.contains(m['original_language'])) {
      return true;
    }
    return noGenre && date.isEmpty && votes == 0;
  }

  Movie? _formatMovie(Map<String, dynamic> m) {
    // Only filter out if BOTH images are missing (need at least one)
    if (m['poster_path'] == null && m['backdrop_path'] == null) return null;

    bool inCinemas = false;
    final isTv = m['media_type'] == 'tv' || m['first_air_date'] != null;

    if (!isTv) {
      final releaseDate = m['release_date'];
      if (releaseDate != null && releaseDate.toString().isNotEmpty) {
        try {
          final release = DateTime.parse(releaseDate);
          final now = DateTime.now();
          final diff = now.difference(release).inDays;
          if (release.isAfter(now) || (diff >= 0 && diff < 45)) {
            inCinemas = true;
          }
        } catch (_) {}
      }
    }

    var dateStr =
        (m['release_date'] ?? m['first_air_date'] ?? '0000').toString();
    if (dateStr.isEmpty) dateStr = '0000';
    final yearStr = dateStr.length >= 4 ? dateStr.substring(0, 4) : '0000';

    return Movie(
      id: m['id'].toString(),
      title: m['title'] ?? m['name'] ?? 'Unknown',
      year: int.tryParse(yearStr) ?? 0,
      image: m['poster_path'] != null ? '$_imageBase${m['poster_path']}' : null,
      backdrop: m['backdrop_path'] != null
          ? '$_backdropBase${m['backdrop_path']}'
          : null,
      rating: (m['vote_average'] ?? 0).toStringAsFixed(1),
      voteCount: m['vote_count'] ?? 0,
      description: m['overview'] ?? '',
      type: m['media_type'] ?? (isTv ? 'tv' : 'movie'),
      inCinemas: inCinemas,
      releaseDateRaw: (m['release_date'] ?? m['first_air_date'])?.toString(),
      isAnime: isAnime(m),
    );
  }

  // Each movie's namesakes, by TMDB id (see [namesakesOf]).
  final Map<String, List<String>> _namesakes = {};

  /// The IMDb ids of other films with [movie]'s name, out within a year
  /// of it — The Asylum's The Odyssey (2026, 86 minutes) beside Nolan's —
  /// whose copies the finders sometimes file under it. At most three;
  /// none for a series, or when TMDB doesn't answer.
  Future<List<String>> namesakesOf(Movie movie) async {
    if (movie.type != 'movie' || movie.year <= 0) return const [];
    final cached = _namesakes[movie.id];
    if (cached != null) return cached;
    String plain(Object? s) =>
        '$s'.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
    try {
      final response = await _dio.get(
        '$_baseUrl/search/movie',
        queryParameters: {'api_key': _apiKey, 'query': movie.title},
      );
      final name = plain(movie.title);
      final others = [
        for (final r in response.data['results'] as List? ?? const [])
          if (r is Map &&
              '${r['id']}' != movie.id &&
              plain(r['title']) == name &&
              ((int.tryParse('${r['release_date']}'.split('-').first) ?? 0) -
                          movie.year)
                      .abs() <=
                  1)
            r['id'],
      ].take(3);
      final ids = await Future.wait(others.map((id) => _dio
          .get('$_baseUrl/movie/$id/external_ids',
              queryParameters: {'api_key': _apiKey})
          .then<String?>((r) => r.data['imdb_id'] as String?)
          .catchError((Object _) => null)));
      final found = [
        for (final id in ids)
          if (id != null && id.startsWith('tt')) id,
      ];
      _namesakes[movie.id] = found;
      return found;
    } catch (_) {
      return const [];
    }
  }

  // Each film's other titles, by TMDB id (see [otherTitlesOf]).
  final Map<String, List<String>> _otherTitles = {};

  /// The titles the film [movie] goes by besides [Movie.title]: its own
  /// language's, each country's, and what else it's known as — what its
  /// copies may be named. Null when TMDB doesn't answer (or for a series).
  Future<List<String>?> otherTitlesOf(Movie movie) async {
    if (movie.type != 'movie') return null;
    final cached = _otherTitles[movie.id];
    if (cached != null) return cached;
    try {
      final response = await _dio.get(
        '$_baseUrl/movie/${movie.id}',
        queryParameters: {
          'api_key': _apiKey,
          'append_to_response': 'alternative_titles,translations',
        },
      );
      return _otherTitles[movie.id] = otherTitlesIn(response.data as Map);
    } catch (_) {
      return null;
    }
  }

  /// The titles in a TMDB film's details [m], with its alternative titles
  /// and translations.
  @visibleForTesting
  static List<String> otherTitlesIn(Map m) {
    final alternative = (m['alternative_titles'] as Map?)?['titles'];
    final translations = (m['translations'] as Map?)?['translations'];
    return {
      m['title'],
      m['original_title'],
      if (alternative is List)
        for (final t in alternative)
          if (t is Map) t['title'],
      if (translations is List)
        for (final t in translations)
          if (t is Map) (t['data'] as Map?)?['title'],
    }.whereType<String>().where((t) => t.trim().isNotEmpty).toList();
  }

  /// IMDb ratings from Cinemeta (Stremio's own catalogue, free and
  /// keyless), by IMDb id: kept for the session.
  static final Map<String, String?> _imdbRatings = {};

  /// The IMDb rating ("8.6") of the title in the TMDB details [m] of
  /// [type] ('movie' or 'tv'), from Cinemeta; null when it has none, or
  /// it's slow to answer (the page doesn't wait on it long: TMDB's score
  /// shows instead, until the page's details are next fetched).
  Future<String?> _imdbRatingFor(Map m, String type) async {
    final id = m['imdb_id'] ?? (m['external_ids'] as Map?)?['imdb_id'];
    if (id is! String || !id.startsWith('tt')) return null;
    if (_imdbRatings.containsKey(id)) return _imdbRatings[id];
    final lookup = _dio
        .get(
          'https://v3-cinemeta.strem.io/meta/'
          '${type == 'tv' ? 'series' : 'movie'}/$id.json',
          options: Options(receiveTimeout: const Duration(seconds: 8)),
        )
        .then<String?>((response) {
      final rating = (response.data['meta'] as Map?)?['imdbRating'];
      final value = double.tryParse('$rating');
      // "0" or nothing: no rating to show.
      final found = value != null && value > 0 ? value.toStringAsFixed(1) : null;
      _imdbRatings[id] = found;
      return found;
    }).catchError((Object _) => null);
    try {
      return await lookup.timeout(const Duration(milliseconds: 1500));
    } on TimeoutException {
      return null;
    }
  }

  /// Of TMDB [images] (posters or backdrops), the largest of the best
  /// rated: they're often tied (One Piece's top text-free posters all at
  /// 3.33), and the first of them was 853px wide where another was 1000 —
  /// soft on a phone's whole screen or a big monitor. Null if none.
  static Map? _sharpestOfBest(List<Map> images) {
    if (images.isEmpty) return null;
    double vote(Map i) => (i['vote_average'] as num?)?.toDouble() ?? 0;
    int width(Map i) => (i['width'] as num?)?.toInt() ?? 0;
    final top = images.map(vote).reduce(math.max);
    return images
        .where((i) => vote(i) >= top - 0.05)
        .reduce((a, b) => width(b) > width(a) ? b : a);
  }

  /// TMDB's Animation genre.
  static const animationGenre = 16;

  /// Whether the TMDB title [m] is anime: animation made in Japanese. A
  /// list result names its genres by number (genre_ids), a details one in
  /// full (genres).
  static bool isAnime(Map m) {
    if (m['original_language'] != 'ja') return false;
    final ids = m['genre_ids'];
    if (ids is List && ids.contains(animationGenre)) return true;
    final genres = m['genres'];
    return genres is List &&
        genres.any((g) => g is Map && g['id'] == animationGenre);
  }

  Movie _formatMovieDetails(Map<String, dynamic> m,
      {required bool isTv, required String watchCountry}) {
    // Basic formatting
    final base = _formatMovie(m);
    if (base == null) throw Exception('Failed to format base movie');

    // Extract Certification
    // Only a real rating: no made-up default (it said "PG-13" for titles
    // TMDB has no US rating for).
    String? certification;
    if (!isTv) {
      final releaseDates = m['release_dates']?['results'] as List?;
      final usRelease = releaseDates?.firstWhere(
        (r) => r['iso_3166_1'] == 'US',
        orElse: () => null,
      );
      if (usRelease != null) {
        final certCallback = (usRelease['release_dates'] as List?)?.firstWhere(
          (d) => d['certification'] != '',
          orElse: () => null,
        );
        if (certCallback != null) certification = certCallback['certification'];
      }
    } else {
      final ratings = m['content_ratings']?['results'] as List?;
      final usRating = ratings?.firstWhere(
        (r) => r['iso_3166_1'] == 'US',
        orElse: () => null,
      );
      if (usRating != null) certification = usRating['rating'];
    }

    // The earliest digital (4), disc (5) or TV (6) release in any country —
    // see Movie.isCinemaOnly.
    String? homeReleaseRaw;
    if (!isTv) {
      final releases = m['release_dates']?['results'] as List? ?? const [];
      for (final country in releases) {
        for (final d in country['release_dates'] as List? ?? const []) {
          final date = d['release_date']?.toString();
          if (const {4, 5, 6}.contains(d['type']) &&
              date != null &&
              (homeReleaseRaw == null || date.compareTo(homeReleaseRaw) < 0)) {
            homeReleaseRaw = date;
          }
        }
      }
    }

    // Credits
    final credits = m['credits'];
    String? director;
    List<String> cast = [];
    List<CastMember> castMembers = [];
    if (credits != null) {
      director = (credits['crew'] as List?)?.firstWhere(
        (c) => c['job'] == 'Director',
        orElse: () => null,
      )?['name'];
      cast = (credits['cast'] as List?)
              ?.take(5)
              .map((c) => c['name'].toString())
              .toList() ??
          [];
      castMembers = (credits['cast'] as List? ?? const [])
          .whereType<Map>()
          .where((c) => c['name'] is String)
          .take(15)
          .map((c) {
        final character = c['character'];
        return CastMember(
          id: c['id'] is int ? c['id'] as int : null,
          name: c['name'] as String,
          character:
              character is String && character.isNotEmpty ? character : null,
          profileUrl: _profileUrl(c['profile_path']),
        );
      }).toList();
    }

    // Cast & Crew leads with who made it: a movie's directors, a series'
    // creators.
    final crew = <CastMember>[];
    final seen = <Object?>{};
    final List<dynamic> makers = isTv
        ? (m['created_by'] as List? ?? const [])
        : [
            for (final c in (credits?['crew'] as List? ?? const []))
              if (c is Map && c['job'] == 'Director') c,
          ];
    for (final c in makers.whereType<Map>()) {
      if (c['name'] is! String || !seen.add(c['id'] ?? c['name'])) continue;
      crew.add(CastMember(
        id: c['id'] is int ? c['id'] as int : null,
        name: c['name'] as String,
        character: isTv ? 'Creator' : 'Director',
        profileUrl: _profileUrl(c['profile_path']),
        isCrew: true,
      ));
    }
    castMembers = [...crew.take(3), ...castMembers];

    // Genres
    final genres =
        (m['genres'] as List?)?.map((g) => g['name'].toString()).toList();

    // Logo
    String? logoUrl;
    double? logoAspectRatio;
    final images = m['images'];
    if (images != null &&
        images['logos'] != null &&
        (images['logos'] as List).isNotEmpty) {
      final logos = images['logos'] as List;
      // Its full size is what's shown large (Movie.logoHighRes): one a few
      // thousand pixels wide is plenty. A giant one (Spider-Man: Brand New
      // Day's top logo is 14,481 wide, 12.6 MB) took so long to download
      // and decode that the slideshow showed a gap where the logo goes —
      // and decoding it takes some 200 MB, enough to end the app on a
      // phone. The next best English one instead; a giant one only if
      // there's nothing else.
      bool fits(dynamic l) {
        final w = l['width'];
        return w is! num || w <= 4000;
      }

      final english = [for (final l in logos) if (l['iso_639_1'] == 'en') l];
      final candidates = english.isNotEmpty ? english : logos;
      final enLogo = candidates.firstWhere(fits, orElse: () => candidates.first);
      if (enLogo != null) {
        // TMDB also serves every SVG logo as a rasterized PNG (same path,
        // .png extension) — use that. flutter_svg ignores <style> CSS, which
        // Illustrator-exported SVGs often use for fills (e.g. Stranger
        // Things' `.st0{fill:#EA2A2D}`), so those logos rendered solid
        // black. PNG also goes through the image cache and the details
        // screen's header preload, which SvgPicture doesn't.
        String path = enLogo['file_path'];
        if (path.toLowerCase().endsWith('.svg')) {
          path = '${path.substring(0, path.length - 4)}.png';
        }
        logoUrl = '$_imageBase$path';
        final ratio = enLogo['aspect_ratio'];
        if (ratio is num && ratio > 0) logoAspectRatio = ratio.toDouble();
      }
    }

    // Backdrop — prefer the best-rated entry from images.backdrops (already
    // filtered to en/null language by include_image_language, and
    // pre-sorted by vote_average) over the bare backdrop_path field, which
    // is just TMDB's own arbitrary "primary" pick and isn't language-aware —
    // foreign titles in particular can default to a backdrop with
    // non-English text baked in. Among those, textless ones (no language)
    // come first: an `en` backdrop usually has the title printed on it,
    // which doubled up with the logo drawn over the hero (e.g. Parasite).
    String? backdrop = base.backdrop;
    final backdrops = images is Map ? images['backdrops'] : null;
    if (backdrops is List && backdrops.isNotEmpty) {
      final candidates = backdrops.whereType<Map>().toList();
      final textless =
          candidates.where((b) => b['iso_639_1'] == null).toList();
      final best = _sharpestOfBest(textless.isNotEmpty ? textless : candidates);
      if (best?['file_path'] != null) {
        backdrop = '$_backdropBase${best!['file_path']}';
      }
    }

    // Textless poster — same idea, for the mode selector's portrait slides,
    // which draw the logo over the poster. No fallback to a poster with
    // text: callers use `image` for that.
    String? textlessPoster;
    final posters = images is Map ? images['posters'] : null;
    if (posters is List) {
      final best = _sharpestOfBest([
        for (final p in posters.whereType<Map>())
          if (p['iso_639_1'] == null && p['file_path'] is String) p,
      ]);
      if (best != null) textlessPoster = '$_imageBase${best['file_path']}';
    }

    // Runtime
    String? runtime;
    if (isTv) {
      final runtimes = m['episode_run_time'] as List?;
      if (runtimes != null && runtimes.isNotEmpty) runtime = '${runtimes[0]}m';
    } else {
      final rt = m['runtime'] as int?;
      if (rt != null) runtime = '${rt ~/ 60}h ${rt % 60}m';
    }

    // Seasons
    List<Season>? seasons;
    if (isTv && m['seasons'] != null) {
      seasons = (m['seasons'] as List).map((s) => Season.fromJson(s)).toList();
      // Without seasons only announced so far — no episodes listed yet
      // (e.g. All of Us Are Dead's season 2): picking one showed nothing.
      // Unless that's all there is.
      final listed = seasons.where((s) => s.episodeCount != 0).toList();
      if (listed.isNotEmpty) seasons = listed;
    }

    // Trailer
    String? trailerUrl;
    final videos = m['videos'];
    if (videos != null && videos['results'] != null) {
      final results = videos['results'] as List;
      // The latest official trailer: TMDB lists them in no useful order,
      // and the first was often an old teaser-era one, or a fan upload.
      // Unofficial ones only when there's nothing else.
      final trailers = results
          .where((v) => v['site'] == 'YouTube' && v['type'] == 'Trailer')
          .toList()
        ..sort((a, b) {
          final officialA = a['official'] == true,
              officialB = b['official'] == true;
          if (officialA != officialB) return officialA ? -1 : 1;
          // ISO timestamps: compared as text, later sorts first.
          return '${b['published_at'] ?? ''}'
              .compareTo('${a['published_at'] ?? ''}');
        });
      final trailer = trailers.isEmpty ? null : trailers.first;
      if (trailer != null) {
        trailerUrl = 'https://www.youtube.com/watch?v=${trailer['key']}';
      }
    }

    // IMDB ID
    String? imdbId;
    if (m['imdb_id'] != null && m['imdb_id'].toString().isNotEmpty) {
      imdbId = m['imdb_id'];
    } else if (m['external_ids'] != null) {
      imdbId = m['external_ids']['imdb_id'];
    }

    // Wikidata ID — the key for looking up the Netflix title ID.
    final externalIds = m['external_ids'];
    final wikidata = externalIds is Map ? externalIds['wikidata_id'] : null;
    final String? wikidataId =
        wikidata is String && wikidata.isNotEmpty ? wikidata : null;

    final streamingProviders =
        _pickStreamingProviders(m['watch/providers'], watchCountry);

    return Movie(
      id: base.id,
      title: base.title,
      year: base.year,
      image: base.image,
      backdrop: backdrop,
      textlessPoster: textlessPoster,
      rating: base.rating,
      voteCount: base.voteCount,
      description: base.description,
      type: isTv ? 'tv' : 'movie',
      inCinemas: base.inCinemas,
      releaseDateRaw: base.releaseDateRaw,
      isAnime: base.isAnime,
      imdbRating: m['_imdb_rating'] as String?,
      homeReleaseRaw: homeReleaseRaw,
      originalLanguage: m['original_language'] as String?,
      lastAirYear: isTv
          ? int.tryParse('${m['last_air_date'] ?? ''}'.split('-').first)
          : null,
      director: director,
      cast: cast,
      castMembers: castMembers,
      genres: genres,
      logoUrl: logoUrl,
      logoAspectRatio: logoAspectRatio,
      runtime: runtime,
      certification: certification != null && certification.isNotEmpty
          ? certification
          : null,
      mpaa: isTv ? certification : (m['adult'] == true ? 'R' : certification),
      seasons: seasons,
      trailerUrl: trailerUrl,
      imdbId: imdbId,
      wikidataId: wikidataId,
      streamingProvider: streamingProviders.firstOrNull,
      otherStreamingProviders: streamingProviders.skip(1).toList(),
    );
  }

  // TMDB provider IDs → the service's public search URL, which Android App
  // Links / iOS Universal Links open in the service's app when installed.
  // Only services whose search URL format is known; others fall back to
  // TMDB's own watch page for the title.
  static const _netflixIds = {8, 1796}; // Netflix, Netflix Standard with Ads

  /// The subscription ("flatrate") services streaming a title in [country]
  /// (see _watchCountry), the main one first — Netflix when it's one of
  /// them, otherwise TMDB's top-ranked one — then the rest in TMDB's
  /// order. Only services StreamingLinkService can open directly in their
  /// app are considered: the buttons never fall back to TMDB, a search
  /// page or any other website. One entry per service: plan variants
  /// ("… with Ads", other regions' listings) collapse into the first.
  List<StreamingProvider> _pickStreamingProviders(
      dynamic watchProviders, String country) {
    if (watchProviders is! Map) return const [];
    final results = watchProviders['results'];
    if (results is! Map) return const [];
    final regional = results[country];
    if (regional is! Map) return const [];
    final flatrate = regional['flatrate'];
    if (flatrate is! List || flatrate.isEmpty) return const [];

    // Already sorted by TMDB's display_priority.
    final providers = <StreamingProvider>[];
    for (final p in flatrate.whereType<Map>()) {
      final id = p['provider_id'];
      final name = p['provider_name'];
      if (id is! int ||
          name is! String ||
          !StreamingLinkService().supports(id)) {
        continue;
      }
      // "Netflix Standard with Ads" → "Netflix", "… with Ads" → "…".
      final label = _netflixIds.contains(id)
          ? 'Netflix'
          : name.replaceFirst(
              RegExp(r'\s+(Standard\s+)?with\s+Ads$', caseSensitive: false),
              '');
      if (providers.any((existing) => existing.name == label)) continue;
      final logo = p['logo_path'];
      providers.add(StreamingProvider(
        id: id,
        name: label,
        logoUrl: logo is String ? 'https://image.tmdb.org/t/p/w92$logo' : null,
      ));
    }

    final netflix = providers.indexWhere((p) => _netflixIds.contains(p.id));
    if (netflix > 0) providers.insert(0, providers.removeAt(netflix));
    return providers;
  }

  /// The streaming services [movie] is on where the user is: the ones its
  /// details page has a button for (see _pickStreamingProviders). For
  /// AiService, keeping to the service a request names. Empty if the
  /// lookup fails.
  Future<List<StreamingProvider>> streamingProvidersFor(Movie movie) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/${movie.type == 'tv' ? 'tv' : 'movie'}/${movie.id}/watch/providers',
        queryParameters: {'api_key': _apiKey},
      );
      return _pickStreamingProviders(response.data, await _watchCountry());
    } catch (e) {
      print('TMDB watch providers error: $e');
      return const [];
    }
  }

  // Countries TMDB has watch-provider data for (JustWatch's coverage),
  // fetched once per session.
  Future<Set<String>?>? _watchRegions;

  Future<Set<String>?> _loadWatchRegions() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/watch/providers/regions',
        queryParameters: {'api_key': _apiKey},
      );
      final results = response.data is Map ? response.data['results'] : null;
      if (results is! List) return null;
      return {
        for (final r in results.whereType<Map>())
          if (r['iso_3166_1'] is String) r['iso_3166_1'] as String,
      };
    } catch (e) {
      print('TMDB Watch Regions Error: $e');
      return null;
    }
  }

  /// The country whose streaming catalogue the provider button uses: the
  /// first of the SIM's country (Android), the device's Region setting and
  /// the language preferences' countries that TMDB covers — directly or
  /// through a stand-in (see _catalogueStandIns) — else US.
  ///
  /// TMDB has no data at all for some countries (e.g. Sri Lanka), so iOS —
  /// which reports the real Region setting — found no provider for any
  /// title there, while Android, whose region follows the language
  /// ("English (US)" → US), did.
  Future<String> _watchCountry() async {
    final sim = await _simCountry();
    final candidates = [
      if (sim != null) sim,
      ..._countryCandidates().where((c) => c != sim),
    ];
    final regions = await (_watchRegions ??= _loadWatchRegions());
    if (regions == null) {
      _watchRegions = null; // retry on the next details fetch
      return _standInFor(candidates.first);
    }
    for (final country in candidates) {
      if (regions.contains(country)) return country;
      // A country TMDB doesn't cover but that has a close neighbour it does.
      final standIn = _catalogueStandIns[country];
      if (standIn != null && regions.contains(standIn)) return standIn;
    }
    return candidates.first;
  }

  /// Countries TMDB (JustWatch) has no streaming data for → the covered
  /// country whose catalogues are the closest match. Sri Lanka's Netflix and
  /// Prime Video libraries track India's far more closely than the US
  /// fallback (rights for the region are usually sold together), so
  /// "Also on" there was mostly wrong — e.g. Disney+, which isn't offered
  /// in Sri Lanka, for a film that's on Netflix.
  static const _catalogueStandIns = {
    'LK': 'IN',
    'NP': 'IN',
    'BD': 'IN',
    'BT': 'IN',
    'MV': 'IN',
  };

  static String _standInFor(String country) =>
      _catalogueStandIns[country] ?? country;

  static const _deviceChannel = MethodChannel('popcorn/device');
  String? _simCountryCache;
  bool _simCountryLooked = false;

  /// The SIM's (else the mobile network's) country on Android — where the
  /// phone actually is, unlike the language setting's country, which is
  /// "US" for anyone using US English. Null elsewhere or without a SIM.
  Future<String?> _simCountry() async {
    if (_simCountryLooked) return _simCountryCache;
    _simCountryLooked = true;
    if (!Platform.isAndroid) return null;
    try {
      final code = await _deviceChannel.invokeMethod<String>('networkCountry');
      if (code != null && RegExp(r'^[A-Z]{2}$').hasMatch(code)) {
        _simCountryCache = code;
      }
    } catch (_) {}
    return _simCountryCache;
  }

  /// The device's countries, most specific first: the Region setting, then
  /// the language preferences' countries, then US.
  ///
  /// PlatformDispatcher's locales are the *language* preferences: on iOS
  /// their region follows the language variant ("English (US)" → US) or is
  /// missing, not where the user is. Platform.localeName is the current
  /// locale (NSLocale.current on iOS), which carries the Region setting —
  /// e.g. "en_LK", or "en_US@rg=lkzzzz" when language and region differ.
  static List<String> _countryCandidates() {
    final candidates = <String>{};
    final name = Platform.localeName;
    final rg = RegExp(r'rg=([a-zA-Z]{2})').firstMatch(name);
    if (rg != null) candidates.add(rg.group(1)!.toUpperCase());
    // "en_LK", "zh_Hans_CN", "en_US.UTF-8": the 2-letter subtag after the
    // language.
    final subtags = name.split('@').first.split(RegExp(r'[-_.]'));
    for (final subtag in subtags.skip(1)) {
      if (RegExp(r'^[a-zA-Z]{2}$').hasMatch(subtag)) {
        candidates.add(subtag.toUpperCase());
        break;
      }
    }
    for (final locale in PlatformDispatcher.instance.locales) {
      final code = locale.countryCode;
      if (code != null && code.isNotEmpty) candidates.add(code.toUpperCase());
    }
    candidates.add('US');
    return candidates.toList();
  }

  /// A season's episodes — with, for any already played, the length of the
  /// copy actually played in place of TMDB's runtime (see
  /// SavedMoviesService.saveEpisodeLength).
  Future<List<Episode>> getSeasonDetails(String tvId, int seasonNumber) async {
    final history = SavedMoviesService();
    return [
      for (final e in await _seasonEpisodes(tvId, seasonNumber))
        switch (
            history.getEpisodeMinutes(tvId, seasonNumber, e.episodeNumber)) {
          final minutes? => e.withRuntime(minutes),
          null => e,
        },
    ];
  }

  /// A show's seasons by number (not the specials, season 0) as the player
  /// numbers them — TMDB's "Seasons" split where it has one (see
  /// [_splitSeasons]) — and whether TMDB says it has ended or was
  /// cancelled. A light look-up (no credits, pictures or ratings), for
  /// NewEpisodeWatch. Null when TMDB couldn't be asked.
  Future<({List<int> seasons, bool ended})?> showSeasons(String tvId) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/tv/$tvId',
        queryParameters: {'api_key': _apiKey},
      );
      final data = response.data as Map;
      final raw = data['seasons'] as List? ?? const [];
      final split = await _splitSeasons(tvId, raw);
      final seasons = split != null
          ? (split.keys.toList()..sort())
          : ([
              for (final s in raw)
                if (s is Map &&
                    s['season_number'] is int &&
                    (s['season_number'] as int) > 0)
                  s['season_number'] as int,
            ]..sort());
      final status = '${data['status'] ?? ''}'.toLowerCase();
      return (
        seasons: seasons,
        ended: status == 'ended' || status == 'canceled' || status == 'cancelled',
      );
    } catch (e) {
      print('TMDB show seasons error: $e');
      return null;
    }
  }

  /// Show [tvId]'s seasons' posters and when each began, by TMDB's own
  /// season numbers, for SeasonPosters. Null when TMDB couldn't be asked.
  Future<Map<int, ({String? poster, String? airDate})>?> seasonArt(
      String tvId) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/tv/$tvId',
        queryParameters: {'api_key': _apiKey},
      );
      return {
        for (final s in response.data['seasons'] as List? ?? const [])
          if (s is Map && s['season_number'] is int)
            s['season_number'] as int: (
              poster: s['poster_path'] == null
                  ? null
                  : '$_imageBase${s['poster_path']}',
              airDate: s['air_date']?.toString(),
            ),
      };
    } catch (e) {
      print('TMDB season posters error: $e');
      return null;
    }
  }

  // Show and season → its picture (see seasonPicture), asked once a run.
  final Map<String, Future<String?>> _seasonPictures = {};

  /// Season [season] of show [tvId]'s best poster without words on it, for
  /// the top of the title page (TMDB has no wide pictures of seasons).
  /// Null when it has none sharp enough, or TMDB couldn't be asked (then
  /// it's asked again next time).
  Future<String?> seasonPicture(String tvId, int season) {
    final key = '${tvId}_$season';
    return _seasonPictures[key] ??= () async {
      try {
        final response = await _dio.get(
          '$_baseUrl/tv/$tvId/season/$season/images',
          queryParameters: {
            'api_key': _apiKey,
            'include_image_language': 'null',
          },
        );
        final best = bestSeasonPicture(response.data['posters']);
        return best == null ? null : '$_imageBase$best';
      } catch (e) {
        // TMDB doesn't have this season (an anime split into seasons by
        // _splitSeasons): that won't change.
        if (e is! DioException || e.response?.statusCode != 404) {
          _seasonPictures.remove(key);
        }
        return null;
      }
    }();
  }

  /// The path of the best of a season's [posters] (TMDB's list) without
  /// words, at least 1000 wide: it fills a phone's width.
  @visibleForTesting
  static String? bestSeasonPicture(dynamic posters) => _sharpestOfBest([
        for (final p in posters is List ? posters.whereType<Map>() : const <Map>[])
          if (p['iso_639_1'] == null &&
              p['file_path'] is String &&
              ((p['width'] as num?) ?? 0) >= 1000)
            p,
      ])?['file_path'] as String?;

  Future<List<Episode>> _seasonEpisodes(String tvId, int seasonNumber) async {
    final key = 'season_${tvId}_$seasonNumber';
    if (_cache.containsKey(key) && _cache[key]!.isValid(30)) {
      return _cache[key]!.data as List<Episode>;
    }
    try {
      if (seasonNumber > 0) {
        final split = await _splitSeasons(tvId);
        if (split != null) {
          final episodes = split[seasonNumber] ?? const <Episode>[];
          _cache[key] = _CacheEntry(episodes);
          return episodes;
        }
      }
      final response = await _dio.get(
        '$_baseUrl/tv/$tvId/season/$seasonNumber',
        queryParameters: {'api_key': _apiKey},
      );
      final episodes = (response.data['episodes'] as List)
          .map((e) => _episodeFromJson(e, e['episode_number']))
          .toList();
      _cache[key] = _CacheEntry(episodes);
      return episodes;
    } catch (e) {
      print('TMDB Season Details Error: $e');
      return [];
    }
  }

  Episode _episodeFromJson(Map<String, dynamic> e, int episodeNumber) =>
      Episode(
        id: e['id'],
        episodeNumber: episodeNumber,
        name: e['name'] as String? ?? 'Episode $episodeNumber',
        overview: e['overview'] as String? ?? '',
        stillPath:
            e['still_path'] != null ? '$_imageBase${e['still_path']}' : null,
        airDate: e['air_date'],
        voteAverage: (e['vote_average'] ?? 0).toDouble(),
        runtime: e['runtime'] is int ? e['runtime'] as int : null,
      );

  // Per show: its seasons from TMDB's "Seasons" episode group, or null when
  // TMDB's own seasons are used. See _loadSplitSeasons.
  final Map<String, Future<Map<int, List<Episode>>?>> _splitSeasonsByShow = {};

  /// Some shows — mostly anime — are one long "Season 1" on TMDB (absolute
  /// numbering), while Torrentio, like IMDb, splits them into real seasons:
  /// TMDB's S1E25 is Torrentio's S2E1, so nothing past the first season
  /// could be found. For those, TMDB usually also has a "Seasons" episode
  /// group with the real split; this returns it as season number →
  /// episodes, renumbered from 1 within each season. [tmdbSeasons] is the
  /// show's TMDB season list when the caller already has it.
  Future<Map<int, List<Episode>>?> _splitSeasons(String tvId,
      [List? tmdbSeasons]) {
    return _splitSeasonsByShow[tvId] ??=
        _loadSplitSeasons(tvId, tmdbSeasons).catchError((Object e) {
      // Falls back to TMDB's own seasons; retried next time instead of
      // being remembered.
      print('TMDB Episode Group Error: $e');
      _splitSeasonsByShow.remove(tvId);
      return null;
    });
  }

  Future<Map<int, List<Episode>>?> _loadSplitSeasons(
      String tvId, List? tmdbSeasons) async {
    tmdbSeasons ??= (await _dio.get(
      '$_baseUrl/tv/$tvId',
      queryParameters: {'api_key': _apiKey},
    ))
        .data['seasons'] as List?;
    final regular =
        (tmdbSeasons ?? const []).where((s) => (s['season_number'] ?? 0) > 0);
    if (regular.length != 1) return null;

    final groups = (await _dio.get(
      '$_baseUrl/tv/$tvId/episode_groups',
      queryParameters: {'api_key': _apiKey},
    ))
        .data['results'] as List?;
    // Type 6 is TMDB's "production" grouping, which is where these splits
    // live.
    final seasonsGroup = groups?.firstWhere(
      (g) => g['type'] == 6 && g['name'] == 'Seasons',
      orElse: () => null,
    );
    if (seasonsGroup == null) return null;

    final detail = (await _dio.get(
      '$_baseUrl/tv/episode_group/${seasonsGroup['id']}',
      queryParameters: {'api_key': _apiKey},
    ))
        .data['groups'] as List?;
    final parts = (detail ?? const [])
        .where((g) =>
            (g['episodes'] as List?)?.isNotEmpty == true &&
            // Specials stay TMDB's own season 0.
            (g['episodes'] as List).every((e) => e['season_number'] != 0))
        .toList()
      ..sort((a, b) => (a['order'] as int).compareTo(b['order'] as int));
    if (parts.length < 2) return null;

    return {
      for (var i = 0; i < parts.length; i++)
        i + 1: [
          for (final (j, e) in (parts[i]['episodes'] as List).indexed)
            _episodeFromJson(e, j + 1),
        ],
    };
  }

  Future<String?> getTrailer(String id, {bool isTv = false}) async {
    // Logic to fetch videos similar to TS
    // ...
    return null; // Stub for now
  }
}
