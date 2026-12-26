import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../models/movie.dart';
import 'tmdb_service.dart';

/// One of a show's episodes as IMDb numbers it (and so Torrentio, which
/// goes by IMDb), with the day it first aired and its title.
@visibleForTesting
typedef ImdbEpisode = ({
  int season,
  int episode,
  DateTime? aired,
  String? name,
});

/// A TMDB episode's title and air day, to find its show on IMDb.
@visibleForTesting
typedef TitledEpisode = ({String name, DateTime? aired});

/// Where an episode is on IMDb: the show's IMDb id, season and episode.
typedef ImdbPlace = ({String imdbId, int season, int episode});

/// Turns TMDB's season and episode numbers — what the app's episode lists
/// show — into IMDb's, which the stream finders go by.
///
/// They're the same for most shows, but not all: long anime are split into
/// seasons differently. One Piece's Amazon Lily arc is TMDB's season 12,
/// its first episode numbered 408 (TMDB counts One Piece's episodes from
/// the very first); IMDb has that episode as season 13, episode 27. Asked
/// for season 12 episode 408, Torrentio had nothing: it couldn't be played.
///
/// IMDb's numbering comes from Cinemeta (Stremio's own catalogue, free and
/// keyless), which lists every episode with its season, number and air
/// date. An episode is matched by where it falls in the whole run, checked
/// against its air date.
class EpisodeNumbering {
  static final EpisodeNumbering _instance = EpisodeNumbering._();
  factory EpisodeNumbering() => _instance;
  EpisodeNumbering._();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 12),
  ));

  // Each show's IMDb episodes, in order, looked up once a session.
  final Map<String, Future<List<ImdbEpisode>?>> _shows = {};

  // Each IMDb show's name and first year, from Cinemeta with its episodes.
  final Map<String, ({String name, int year})> _showNames = {};

  /// IMDb's name and first year for the show [imdbId] (Goosebumps, 2023),
  /// which its copies are named by; null if unknown.
  Future<({String name, int year})?> imdbShowInfo(String imdbId) async {
    await _episodesOf(imdbId);
    return _showNames[imdbId];
  }

  // The IMDb show found for shows TMDB gives no IMDb id (by TMDB id),
  // looked up once a session; null: none matches.
  final Map<String, Future<String?>> _foundShows = {};

  /// Where TMDB's [season] and [episode] of the show [tmdbId] are on IMDb,
  /// which the stream and subtitle finders go by. [imdbId] is TMDB's IMDb
  /// id for the show; without one (anything not "tt…": the TMDB id), the
  /// show is looked for on IMDb by name (see imdbShowFor). Nothing found:
  /// [imdbId] (or [tmdbId]) and the numbers as given, as before.
  Future<ImdbPlace> locate({
    String? imdbId,
    required String tmdbId,
    required int season,
    required int episode,
  }) async {
    final known = imdbId != null && imdbId.startsWith('tt') ? imdbId : null;
    final id = known ?? await imdbShowFor(tmdbId);
    if (id == null) {
      return (imdbId: imdbId ?? tmdbId, season: season, episode: episode);
    }
    final (s, e) = await toImdb(
        imdbId: id, tmdbId: tmdbId, season: season, episode: episode);
    return (imdbId: id, season: s, episode: e);
  }

  /// The IMDb show holding the episodes of TMDB's show [tmdbId], for one
  /// TMDB lists with no IMDb id. TMDB sometimes lists a season as a show
  /// of its own that IMDb has as a season of the main show: Goosebumps:
  /// The Vanishing is TMDB's own show, with no IMDb id, and IMDb's
  /// Goosebumps (2023) season 2. Asked by the TMDB id, Torrentio had
  /// nothing: it couldn't be played. Found by searching Cinemeta for the
  /// show's name (and the part before a colon), then checking which
  /// show's episodes have the same titles on the same days (see
  /// matchingEpisodes). Null when none clearly does.
  Future<String?> imdbShowFor(String tmdbId) =>
      _foundShows[tmdbId] ??= _findShow(tmdbId).catchError((Object e) {
        // A failed lookup is tried again next time.
        debugPrint('[episodes] IMDb show lookup failed: $e');
        _foundShows.remove(tmdbId);
        return null;
      });

  Future<String?> _findShow(String tmdbId) async {
    final tmdb = TMDBService();
    final details = await tmdb.getDetails(tmdbId, type: 'tv');
    if (details == null) return null;
    final own = details.imdbId;
    if (own != null && own.startsWith('tt')) return own;

    final seasons = [
      for (final s in details.seasons ?? const <Season>[])
        if (s.seasonNumber > 0) s.seasonNumber,
    ]..sort();
    final episodes = <TitledEpisode>[
      for (final list in await Future.wait(
          seasons.take(5).map((n) => tmdb.getSeasonDetails(tmdbId, n))))
        for (final e in list)
          (name: e.name, aired: DateTime.tryParse(e.airDate ?? '')),
    ];
    if (episodes.isEmpty) return null;

    final names = <String>{
      details.title.trim(),
      for (final cut in [':', ' - ', ' – ', ' — '])
        if (details.title.contains(cut)) details.title.split(cut).first.trim(),
    }..removeWhere((n) => n.isEmpty);
    final candidates = <String>{};
    for (final list in await Future.wait(names.map(_searchShows))) {
      candidates.addAll(list);
    }

    String? best;
    var bestCount = 0;
    for (final id in candidates) {
      final imdb = await _episodesOf(id);
      if (imdb == null) continue;
      final count = matchingEpisodes(episodes, imdb);
      if (count > bestCount) {
        best = id;
        bestCount = count;
      }
    }
    print('[episodes] "${details.title}" has no IMDb id; '
        '${best == null ? 'no IMDb show matches' : 'IMDb\'s $best has '
            '$bestCount of its ${episodes.length} episodes'}');
    return best;
  }

  /// The first few series Cinemeta finds for [name].
  Future<List<String>> _searchShows(String name) async {
    final response = await _dio.get('https://v3-cinemeta.strem.io/catalog/'
        'series/top/search=${Uri.encodeComponent(name)}.json');
    final metas = (response.data as Map?)?['metas'] as List?;
    return [
      for (final m in (metas ?? const []).take(5))
        if (m is Map && '${m['id']}'.startsWith('tt')) '${m['id']}',
    ];
  }

  /// How many of TMDB's [episodes] IMDb's show [imdb] has, by title (one
  /// of its own: not "Episode 3") aired the same day. 0 unless at least two
  /// and half of them match, so a show sharing a title or two isn't taken.
  @visibleForTesting
  static int matchingEpisodes(
      List<TitledEpisode> episodes, List<ImdbEpisode> imdb) {
    var count = 0;
    for (final e in episodes) {
      if (_byTitle(imdb, e.name, e.aired) != null) count++;
    }
    return count >= 2 && count * 2 >= episodes.length ? count : 0;
  }

  /// The episode in [imdb] titled [name] (one of its own) aired the same
  /// day as [aired] (within two days; either unknown: by title alone).
  static ImdbEpisode? _byTitle(
      List<ImdbEpisode> imdb, String? name, DateTime? aired) {
    final title = _titleKey(name);
    if (title == null) return null;
    for (final e in imdb) {
      if (_titleKey(e.name) != title) continue;
      if (aired == null ||
          e.aired == null ||
          e.aired!.difference(aired).inDays.abs() <= 2) {
        return e;
      }
    }
    return null;
  }

  static final _generic = RegExp(r'^(episode|chapter|part|ep)\d*$');

  /// [name] in lowercase letters and digits only; null when nothing's left
  /// or it's no title of its own ("Episode 3").
  static String? _titleKey(String? name) {
    final key = (name ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.isEmpty || _generic.hasMatch(key)) return null;
    return key;
  }

  /// IMDb's season and episode for TMDB's [season] and [episode] of the
  /// show [tmdbId] ([imdbId] on IMDb). The numbers as given when they're
  /// IMDb's already, specials (season 0), or nothing better is known.
  Future<(int, int)> toImdb({
    required String imdbId,
    required String tmdbId,
    required int season,
    required int episode,
  }) async {
    if (season < 1) return (season, episode);
    try {
      final imdb = await _episodesOf(imdbId);
      if (imdb == null || imdb.isEmpty) return (season, episode);
      final tmdb = TMDBService();
      final details = await tmdb.getDetails(tmdbId, type: 'tv');
      final inSeason = await tmdb.getSeasonDetails(tmdbId, season);
      final index = inSeason.indexWhere((e) => e.episodeNumber == episode);
      if (details == null || index < 0) return (season, episode);
      final before = <int>[
        for (final s in details.seasons ?? const <Season>[])
          if (s.seasonNumber > 0 && s.seasonNumber < season)
            s.episodeCount ?? 0,
      ].fold<int>(0, (a, b) => a + b);
      final match = matchEpisode(
        imdb,
        season: season,
        episode: episode,
        position: before + index,
        aired: DateTime.tryParse(inSeason[index].airDate ?? ''),
        name: inSeason[index].name,
      );
      return match ?? (season, episode);
    } catch (e) {
      debugPrint('[episodes] numbering lookup failed: $e');
      return (season, episode);
    }
  }

  /// [season] and [episode], TMDB's, in IMDb's numbering [imdb] (the
  /// show's regular episodes in order): the same numbers when IMDb has
  /// them airing then (or no date to go by); otherwise the episode at
  /// [position] (0-based, counted over the whole run) in IMDb's list, or
  /// the one with its title [name] aired then (Goosebumps: The Vanishing,
  /// TMDB's own show, is IMDb's Goosebumps season 2, all aired one day),
  /// or failing that the one aired the same day nearest it. Within two days
  /// counts as the same day: Japan's evening is still the day before in
  /// some listings. Null when nothing matches.
  @visibleForTesting
  static (int, int)? matchEpisode(
    List<ImdbEpisode> imdb, {
    required int season,
    required int episode,
    required int position,
    DateTime? aired,
    String? name,
  }) {
    bool sameDay(DateTime? a) =>
        aired == null || a == null || a.difference(aired).inDays.abs() <= 2;

    final same = imdb
        .where((e) => e.season == season && e.episode == episode)
        .firstOrNull;
    if (same != null && sameDay(same.aired)) return (season, episode);

    if (position >= 0 && position < imdb.length) {
      final at = imdb[position];
      if (sameDay(at.aired)) return (at.season, at.episode);
    }
    final titled = _byTitle(imdb, name, aired);
    if (titled != null) return (titled.season, titled.episode);
    if (aired == null) return null;
    ImdbEpisode? best;
    for (var i = 0; i < imdb.length; i++) {
      final e = imdb[i];
      if (e.aired == null || !sameDay(e.aired)) continue;
      if (best == null ||
          (i - position).abs() < (imdb.indexOf(best) - position).abs()) {
        best = e;
      }
    }
    return best == null ? null : (best.season, best.episode);
  }

  Future<List<ImdbEpisode>?> _episodesOf(String imdbId) =>
      _shows[imdbId] ??= _load(imdbId).catchError((Object e) {
        // Asked again next time rather than remembered.
        _shows.remove(imdbId);
        return null;
      });

  Future<List<ImdbEpisode>?> _load(String imdbId) async {
    final response = await _dio
        .get('https://v3-cinemeta.strem.io/meta/series/$imdbId.json');
    final meta = response.data['meta'] as Map?;
    final name = meta?['name'];
    final year = int.tryParse(RegExp(r'(?:19|20)\d\d')
            .firstMatch('${meta?['year'] ?? meta?['releaseInfo'] ?? ''}')?[0] ??
        '');
    if (name is String && name.isNotEmpty && year != null) {
      _showNames[imdbId] = (name: name, year: year);
    }
    final videos = meta?['videos'] as List?;
    if (videos == null) return null;
    final episodes = <ImdbEpisode>[
      for (final v in videos)
        if (v is Map &&
            v['season'] is num &&
            v['episode'] is num &&
            (v['season'] as num) > 0)
          (
            season: (v['season'] as num).toInt(),
            episode: (v['episode'] as num).toInt(),
            aired: DateTime.tryParse('${v['released'] ?? v['firstAired']}'),
            name: v['name'] is String
                ? v['name'] as String
                : v['title'] is String
                    ? v['title'] as String
                    : null,
          ),
    ]..sort((a, b) => a.season != b.season
        ? a.season.compareTo(b.season)
        : a.episode.compareTo(b.episode));
    return episodes;
  }
}
