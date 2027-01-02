import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import '../services/tv_device.dart';

class Movie {
  final String id;
  final String title;
  final int year;
  final String? image;
  final String? backdrop;
  // Best-rated poster with no title text on it (TMDB's no-language
  // posters), for places that draw the logo over the art themselves.
  // Details only, not persisted.
  final String? textlessPoster;
  final String rating; // Keeping as String to match TS '9.5' or 'N/A'
  final int voteCount;
  final String description;
  final String type; // 'movie' or 'tv'
  final bool inCinemas;
  final String? releaseDateRaw; // Raw TMDB release_date/first_air_date
  // Movies only: the earliest digital, disc or TV release TMDB knows of,
  // anywhere (see isCinemaOnly). Details only, not persisted.
  final String? homeReleaseRaw;
  // TV only: the year its latest episode aired (TMDB's last_air_date).
  // Details only, not persisted.
  final int? lastAirYear;
  // ISO 639-1 code of the language it was made in ("en", "ta", "ja"),
  // from TMDB. Details only, not persisted.
  final String? originalLanguage;
  // Japanese animation (TMDB's Animation genre, made in Japanese): Ramen's,
  // and kept out of Popcorn where there's Ramen (AppModeService.belongsIn).
  // Persisted; entries saved before it was are taken as not anime.
  final bool isAnime;
  // IMDb's rating ("8.6"), from Cinemeta: shown instead of TMDB's
  // [rating] where there is one. Details only, not persisted.
  final String? imdbRating;

  // Extra Details
  final String? director;
  final List<String>? cast;
  // Billed cast with photos and character names, for the details screen's
  // cast row (details only, not persisted — `cast` keeps the plain names).
  final List<CastMember>? castMembers;
  final List<String>? genres;
  final String? logoUrl;
  // Width ÷ height of [logoUrl]'s image, from TMDB (details only), so
  // layouts can size a box to the logo before it has loaded.
  final double? logoAspectRatio;
  final String? runtime;
  final String? mpaa;
  final String? certification;
  final List<Season>? seasons;
  final String? trailerUrl;
  final String? imdbId;
  // Wikidata entity ID (e.g. "Q104082429") from TMDB external_ids —
  // used to resolve direct streaming-service links (see
  // StreamingLinkService).
  final String? wikidataId;
  // Subscription service streaming this title in the user's country (from
  // TMDB's watch providers). Details-only, not persisted.
  final StreamingProvider? streamingProvider;
  // Any other subscription services streaming it there too, in TMDB's
  // order (the details screen's "Also on"). Details-only, not persisted.
  final List<StreamingProvider> otherStreamingProviders;

  // History / Progress
  final int? currentSeason;
  final int? currentEpisode;
  final double? progress; // 0.0 to 1.0

  /// What history and favourites key this title by. TMDB numbers movies
  /// and shows separately, so the id alone isn't unique.
  String get storageKey => '${type}_$id';

  String? get posterUrl => image;
  String? get backdropUrl => backdrop;
  // `backdrop` is TMDB's w1280 tier — plenty for episode thumbnails, the
  // player overlay, etc., but visibly soft when stretched across a full-width
  // hero banner on desktop (see TMDBService._backdropBase). This swaps in
  // TMDB's actual source resolution for the few places that render a
  // backdrop that large: the home hero banners and the details-page hero.
  // On a TV with little memory (TvDevice.isLowMemory), or an HD one whose
  // screen w1280 already fills, the w1280 one stays: a 4K original there
  // only cost memory (a Panasonic with 1.5 GB switched itself off).
  String? get backdropHighRes =>
      TvDevice.isLowMemory || TvDevice.hdScreen
          ? backdrop
          : backdrop?.replaceFirst('/w1280/', '/original/');
  // Same for the textless poster (w500), for the details page's header on
  // phones, where it fills the screen's width. A weak TV: w780 instead of
  // the original (some 2000×3000).
  String? get textlessPosterHighRes =>
      textlessPoster == null ? null : posterHighRes(textlessPoster!);

  /// A w500 poster's address at the size [textlessPosterHighRes] uses.
  static String posterHighRes(String poster) => poster.replaceFirst(
      '/w500/', TvDevice.isLowMemory ? '/w780/' : '/original/');
  static const _logoWidths = [300, 500, 780, 1280, 1920];

  /// The title's logo to draw [width] wide: TMDB's smallest copy that's
  /// sharp at that on this screen. Not the original, often 3,000 to 5,000
  /// wide: shrinking a picture much more than by half, Flutter skips over
  /// most of it, and a logo with fine detail came out jagged (Avengers:
  /// Doomsday's, 13 times smaller on a PC's start screen; owner, 2 Jan
  /// 2027). It was also some 7 MB to download, against 0.2.
  String? logoForWidth(double width) {
    final views = PlatformDispatcher.instance.views;
    final pixels = width * (views.isEmpty ? 1 : views.first.devicePixelRatio);
    final size = logoSize(pixels,
        small: TvDevice.isLowMemory || TvDevice.hdScreen);
    return logoUrl?.replaceFirst('/w500/', '/w$size/');
  }

  /// TMDB's size for a logo drawn [pixels] wide; [small]: a weak TV or an HD
  /// one, never over 780.
  static int logoSize(double pixels, {bool small = false}) =>
      _logoWidths.firstWhere(
        (w) => w >= pixels || (small && w >= 780),
        orElse: () => _logoWidths.last,
      );

  /// As [logoForWidth], for a logo drawn [height] tall (and no wider than
  /// [maxWidth]).
  String? logoForHeight(double height, {double maxWidth = double.infinity}) =>
      logoForWidth(math.min(height * (logoAspectRatio ?? 4), maxWidth));

  // Mappings for UI compatibility
  DateTime? get releaseDate => DateTime(year);
  double get voteAverage => double.tryParse(rating) ?? 0.0;
  String? get overview => description;

  /// Whether this movie/show's release date is in the future — used to
  /// block playback of content that hasn't come out yet (no real torrent
  /// stream can exist for it regardless of what an indexer might return).
  bool get isUnreleased {
    final raw = releaseDateRaw;
    if (raw == null || raw.isEmpty) return false;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return false;
    return parsed.isAfter(DateTime.now());
  }

  /// Whether this movie is most likely still only showing in cinemas: it's
  /// out, but TMDB knows of no digital, disc or TV release yet, nor a
  /// streaming service carrying it. Copies around then are usually camera
  /// recordings, so only ones whose names show they came from a home
  /// release are played (see StreamResolver.getAvailableStreams). TMDB
  /// often lacks those dates for films made outside the US, so with none
  /// known it's taken to be out after 120 days.
  bool get isCinemaOnly {
    if (type != 'movie') return false;
    final now = DateTime.now();
    final release = DateTime.tryParse(releaseDateRaw ?? '');
    if (release == null || release.isAfter(now)) return false;
    if (streamingProvider != null) return false;
    final home = DateTime.tryParse(homeReleaseRaw ?? '');
    if (home != null) return home.isAfter(now);
    return now.difference(release).inDays < 120;
  }

  Movie({
    required this.id,
    required this.title,
    required this.year,
    this.image,
    this.backdrop,
    this.textlessPoster,
    required this.rating,
    required this.voteCount,
    required this.description,
    required this.type,
    required this.inCinemas,
    this.releaseDateRaw,
    this.homeReleaseRaw,
    this.isAnime = false,
    this.imdbRating,
    this.lastAirYear,
    this.originalLanguage,
    this.director,
    this.cast,
    this.castMembers,
    this.genres,
    this.logoUrl,
    this.logoAspectRatio,
    this.runtime,
    this.mpaa,
    this.certification,
    this.seasons,
    this.trailerUrl,
    this.imdbId,
    this.wikidataId,
    this.streamingProvider,
    this.otherStreamingProviders = const [],
    this.currentSeason,
    this.currentEpisode,
    this.progress,
  });

  // Serialization for Local Storage (Favorites)
  Map<String, dynamic> toStorageJson() {
    return {
      'id': id,
      'title': title,
      'year': year,
      'image': image,
      'backdrop': backdrop,
      'rating': rating,
      'vote_count': voteCount,
      'description': description,
      'type': type,
      'in_cinemas': inCinemas,
      'release_date_raw': releaseDateRaw,
      'anime': isAnime,
      'trailer_url': trailerUrl,
      'imdb_id': imdbId,
      'current_season': currentSeason,
      'current_episode': currentEpisode,
      'progress': progress,
    };
  }

  // Tolerant of what older versions (or a hand-edited backup) stored: a
  // number where a string was expected, a missing field. Only the id is
  // required; without one this throws, and callers skip the entry.
  factory Movie.fromStorageJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id == null) throw const FormatException('Stored movie has no id');
    String? str(String key) {
      final v = json[key];
      return v == null ? null : '$v';
    }

    num? number(String key) {
      final v = json[key];
      return v is num ? v : (v is String ? num.tryParse(v) : null);
    }

    int? integer(String key) => number(key)?.toInt();

    return Movie(
      id: '$id',
      title: str('title') ?? '',
      year: integer('year') ?? 0,
      image: str('image'),
      backdrop: str('backdrop'),
      rating: str('rating') ?? 'N/A',
      voteCount: integer('vote_count') ?? 0,
      description: str('description') ?? '',
      // Every version so far stored a type; one without is taken as a
      // movie.
      type: str('type') ?? 'movie',
      inCinemas: json['in_cinemas'] == true,
      releaseDateRaw: str('release_date_raw'),
      isAnime: json['anime'] == true,
      trailerUrl: str('trailer_url'),
      imdbId: str('imdb_id'),
      currentSeason: integer('current_season'),
      currentEpisode: integer('current_episode'),
      progress: number('progress')?.toDouble(),
    );
  }
}

class Season {
  final int id;
  final int seasonNumber;
  final String? posterPath;
  final int? episodeCount;

  Season({
    required this.id,
    required this.seasonNumber,
    this.posterPath,
    this.episodeCount,
  });

  factory Season.fromJson(Map<String, dynamic> json) {
    return Season(
      id: json['id'],
      seasonNumber: json['season_number'],
      posterPath: json['poster_path'],
      episodeCount: json['episode_count'],
    );
  }
}

class Episode {
  final int id;
  final int episodeNumber;
  final String name;
  final String overview;
  final String? stillPath;
  final String? airDate;
  final double voteAverage;
  // Length in minutes, from TMDB; null when unknown.
  final int? runtime;
  final double? progress;

  /// A copy of this episode with [progress] (watch history) attached.
  Episode withProgress(double? progress) => Episode(
        id: id,
        episodeNumber: episodeNumber,
        name: name,
        overview: overview,
        stillPath: stillPath,
        airDate: airDate,
        voteAverage: voteAverage,
        runtime: runtime,
        progress: progress,
      );

  /// A copy of this episode with [runtime] (in minutes) replaced.
  Episode withRuntime(int? runtime) => Episode(
        id: id,
        episodeNumber: episodeNumber,
        name: name,
        overview: overview,
        stillPath: stillPath,
        airDate: airDate,
        voteAverage: voteAverage,
        runtime: runtime,
        progress: progress,
      );

  /// Whether this episode's air date is in the future — see
  /// Movie.isUnreleased for why this matters for playback.
  bool get isUnreleased {
    final raw = airDate;
    if (raw == null || raw.isEmpty) return false;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return false;
    return parsed.isAfter(DateTime.now());
  }

  Episode({
    required this.id,
    required this.episodeNumber,
    required this.name,
    required this.overview,
    this.stillPath,
    this.airDate,
    required this.voteAverage,
    this.runtime,
    this.progress,
  });
}

/// A subscription streaming service that carries a title, as reported by
/// TMDB's watch providers (data from JustWatch).
///
/// Deliberately has no web URL: tapping it opens the title only in the
/// service's own app, via StreamingLinkService — never TMDB, a search page
/// or any other website.
class StreamingProvider {
  final int id;
  final String name;
  final String? logoUrl;

  const StreamingProvider({
    required this.id,
    required this.name,
    this.logoUrl,
  });

  // Logos bundled in assets/providers/ (TMDB's own logo images) so the
  // major services' icons show instantly instead of loading from the
  // network on first view. Keyed by TMDB provider ID.
  static const _bundledLogoIds = {
    8, // Netflix
    9, // Amazon Prime Video
    337, // Disney Plus
    350, // Apple TV
    15, // Hulu
    1899, // HBO Max
    531, // Paramount Plus
    2336, // JioHotstar
    232, // Zee5
    237, // Sony Liv
    283, // Crunchyroll
  };
  // Other IDs TMDB uses for the same services and logos.
  static const _logoAliases = {
    1796: 8, // Netflix Standard with Ads
    119: 9, // Amazon Prime Video (other regions)
    2100: 9, // Amazon Prime Video with Ads
  };

  /// Bundled logo asset for this service, or null to load [logoUrl].
  String? get bundledLogoAsset {
    final logoId = _logoAliases[id] ?? id;
    return _bundledLogoIds.contains(logoId)
        ? 'assets/providers/$logoId.png'
        : null;
  }
}

/// One billed cast member, from TMDB credits.
/// Someone in a title's Cast & Crew row: an actor with the [character] they
/// play, or — [isCrew] — a director or creator, with that job in
/// [character]'s place.
class CastMember {
  /// TMDB's person id, for their page (see PersonSheet).
  final int? id;
  final String name;
  final String? character;
  final String? profileUrl;
  final bool isCrew;

  const CastMember({
    this.id,
    required this.name,
    this.character,
    this.profileUrl,
    this.isCrew = false,
  });
}

/// A person's page: who they are and what they've been in (see
/// TMDBService.getPerson).
class Person {
  final int id;
  final String name;
  final String? profileUrl;
  final String biography;
  final String? knownFor; // "Acting", "Directing", …
  final String? birthday; // "1976-01-30"
  final String? deathday;
  final String? placeOfBirth;

  /// Their best known movies and shows, newest first.
  final List<Movie> credits;

  /// Who they played in each of [credits] ("Tony Stark"), or their job on
  /// it ("Director"), by type and id (see [roleIn]).
  final Map<String, String> roles;

  /// How many movies and shows they've been in, all told — more than
  /// [credits] holds.
  final int movieCount;
  final int showCount;

  /// [profileUrl] at TMDB's original size, for seeing the photo full
  /// screen.
  final String? photoUrl;

  const Person({
    required this.id,
    required this.name,
    this.profileUrl,
    this.biography = '',
    this.knownFor,
    this.birthday,
    this.deathday,
    this.placeOfBirth,
    this.credits = const [],
    this.roles = const {},
    this.movieCount = 0,
    this.showCount = 0,
    this.photoUrl,
  });

  String? roleIn(Movie movie) => roles['${movie.type}_${movie.id}'];
}
