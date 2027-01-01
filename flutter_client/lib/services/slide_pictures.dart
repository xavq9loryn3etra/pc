import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../enums/app_mode.dart';
import '../models/movie.dart';

/// Whether a slide's pictures are on the device, and getting them there,
/// for the two slideshows (the start screen's and the home's): a slide is
/// only shown once they are (owner, 1 Jan 2027).
class SlidePictures {
  const SlidePictures();

  /// Replaced in tests.
  static SlidePictures instance = const SlidePictures();

  static bool _isSvg(String url) => url.toLowerCase().endsWith('.svg');

  // SVGs loaded in this run: they're only kept in memory.
  static final Set<String> _svgs = {};

  /// Whether all of [urls] are on the device.
  Future<bool> onDevice(Iterable<String> urls) async {
    try {
      for (final url in urls) {
        if (_isSvg(url)) {
          if (!_svgs.contains(url)) return false;
        } else if (await DefaultCacheManager().getFileFromCache(url) == null) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads whichever of [urls] aren't on the device, to where
  /// CachedNetworkImage looks for them. False if any failed.
  Future<bool> download(Iterable<String> urls) async {
    try {
      await Future.wait([
        for (final url in urls)
          _isSvg(url)
              // Into flutter_svg's own store, for this run.
              ? SvgNetworkLoader(url)
                  .loadBytes(null)
                  .then<void>((_) => _svgs.add(url))
              : DefaultCacheManager().getSingleFile(url),
      ]);
      return true;
    } catch (e) {
      debugPrint('Slide pictures not downloaded: $e');
      return false;
    }
  }
}

/// A slideshow's places: each one's own title ([targets]) once its
/// pictures are on the device; until then a title downloaded earlier, never
/// one that's in the slideshow already; or nothing, and the place is passed
/// over.
class SlideSlots<T extends Object> {
  final List<T> targets;

  /// What tells titles apart.
  final Object Function(T) keyOf;

  final List<T?> _showing;
  final List<bool> _own;

  SlideSlots(this.targets, this.keyOf)
      : _showing = List.filled(targets.length, null),
        _own = List.filled(targets.length, false);

  int get length => targets.length;
  T? operator [](int slot) => _showing[slot];

  /// Whether [slot] shows its own title, as it's to be.
  bool hasOwn(int slot) => _own[slot];

  /// The places with something to show, in order.
  List<int> get filled => [
        for (var i = 0; i < length; i++)
          if (_showing[i] != null) i,
      ];

  /// [slot]'s own title is on the device.
  void arrive(int slot, T item) {
    _showing[slot] = item;
    _own[slot] = true;
  }

  /// Something else to show in [slot] until then.
  void standIn(int slot, T item) => _showing[slot] = item;

  /// Fills the empty places from [downloaded] (latest first): a place's own
  /// title as it was kept, else one that's nowhere in the slideshow.
  void fill(Iterable<T> downloaded) {
    final kept = <Object, T>{};
    for (final item in downloaded) {
      kept.putIfAbsent(keyOf(item), () => item);
    }
    final taken = {
      for (final t in targets) keyOf(t),
      for (final s in _showing)
        if (s != null) keyOf(s),
    };
    final spare = [
      for (final item in kept.values)
        if (!taken.contains(keyOf(item))) item,
    ].iterator;
    for (var i = 0; i < length; i++) {
      if (_showing[i] != null) continue;
      _showing[i] = kept[keyOf(targets[i])];
      if (_showing[i] == null && spare.moveNext()) {
        _showing[i] = spare.current;
      }
    }
  }

  /// The next place after [slot] (-1: from the first) with something to
  /// show that isn't [current], round again after the last; null if there's
  /// none.
  int? next(int slot, {T? current}) {
    for (var k = 1; k <= length; k++) {
      final i = (slot + k) % length;
      final item = _showing[i];
      if (item != null && (current == null || keyOf(item) != keyOf(current))) {
        return i;
      }
    }
    return null;
  }
}

/// The titles whose slides the home's slideshow has had on the device,
/// with what a slide draws: what fills in for a new title until its
/// pictures are downloaded.
class HeroStandIns {
  HeroStandIns._();

  // Twice a slideshow's ten: enough for a whole new list.
  static const _kept = 20;
  static String _key(AppMode mode) => 'hero_downloaded_v1_${mode.name}';

  // One change at a time: two slides can arrive together.
  static Future<void> _writes = Future.value();

  /// Latest first. Their pictures may have been cleared since: see
  /// SlidePictures.onDevice.
  static Future<List<Movie>> load(AppMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(mode));
      if (raw == null) return const [];
      return [
        for (final e in jsonDecode(raw) as List)
          _fromJson(e as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> add(AppMode mode, Movie movie) =>
      _writes = _writes.then((_) async {
        try {
          final list = [
            movie,
            for (final m in await load(mode))
              if (m.storageKey != movie.storageKey) m,
          ].take(_kept);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
              _key(mode), jsonEncode([for (final m in list) _toJson(m)]));
        } catch (_) {}
      });

  static Map<String, dynamic> _toJson(Movie m) => {
        'id': m.id,
        'type': m.type,
        'title': m.title,
        'year': m.year,
        'image': m.image,
        'backdrop': m.backdrop,
        'textless_poster': m.textlessPoster,
        'logo': m.logoUrl,
        'logo_aspect': m.logoAspectRatio,
        'rating': m.rating,
        'vote_count': m.voteCount,
        'description': m.description,
        'in_cinemas': m.inCinemas,
        'release_date_raw': m.releaseDateRaw,
        'anime': m.isAnime,
        'genres': m.genres,
        'certification': m.certification,
        'trailer_url': m.trailerUrl,
        'imdb_id': m.imdbId,
      };

  static Movie _fromJson(Map<String, dynamic> j) => Movie(
        id: j['id'] as String,
        type: j['type'] as String,
        title: j['title'] as String,
        year: j['year'] as int,
        image: j['image'] as String?,
        backdrop: j['backdrop'] as String?,
        textlessPoster: j['textless_poster'] as String?,
        logoUrl: j['logo'] as String?,
        logoAspectRatio: (j['logo_aspect'] as num?)?.toDouble(),
        rating: j['rating'] as String,
        voteCount: j['vote_count'] as int,
        description: j['description'] as String,
        inCinemas: j['in_cinemas'] == true,
        releaseDateRaw: j['release_date_raw'] as String?,
        isAnime: j['anime'] == true,
        genres: (j['genres'] as List?)?.cast<String>(),
        certification: j['certification'] as String?,
        trailerUrl: j['trailer_url'] as String?,
        imdbId: j['imdb_id'] as String?,
      );
}
