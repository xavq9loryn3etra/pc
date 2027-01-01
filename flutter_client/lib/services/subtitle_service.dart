import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'subtitle_test.dart';

class SubtitleTrackData {
  final String id;
  final String url;
  final String lang;
  final String? label;
  final bool isEmbedded;

  /// The video release it was made for ("Ghosts.2021.S01E07.1080p.WEB.H264-
  /// CAKES"), and that release's group ("CAKES") — see
  /// [SubtitleService.rank].
  final String? releaseName;
  final String? releaseGroup;

  /// Found by the video's fingerprint (see [SubtitleService.videoFingerprint]):
  /// made for this very file, so in time with it.
  final bool matchesFile;

  /// For Sinhala made from English subtitles (SubtitleTranslator): the
  /// English track it's translated from. Its [url] is only a name then.
  final SubtitleTrackData? translatedFrom;

  SubtitleTrackData({
    required this.id,
    required this.url,
    required this.lang,
    this.label,
    this.isEmbedded = false,
    this.releaseName,
    this.releaseGroup,
    this.matchesFile = false,
    this.translatedFrom,
  });

  factory SubtitleTrackData.fromJson(Map<String, dynamic> json) {
    String? text(String key) {
      final v = json[key]?.toString().trim();
      return v == null || v.isEmpty ? null : v;
    }

    return SubtitleTrackData(
      id: json['id']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      lang: json['lang']?.toString() ?? '',
      releaseName: text('movieReleaseName') ?? text('subtitleFileName'),
      releaseGroup: text('releaseGroup'),
      // How OpenSubtitles matched it: "h", by the file's hash; "i", only by
      // the title's IMDb id.
      matchesFile: json['m'] == 'h',
    );
  }

  @override
  String toString() =>
      'SubtitleTrackData(id: $id, lang: $lang, embedded: $isEmbedded, url: $url)';
}

/// What a subtitle track was written for, as its name or title says.
enum SubtitleKind {
  /// The dialogue, as said in the original language (a translation of it).
  dialogue,

  /// Captions of what's said, or made for a dubbed version: "CC", "SDH",
  /// "Dubbed", "Dubtitles". What they follow depends on their language:
  /// English ones, for a title not made in English, its English dub (the
  /// usual subtitles, a translation of the original voices, say other
  /// words at other times); ones in the original language, its voices.
  forDub,

  /// Only signs, songs and on-screen text ("Signs & Songs", "Forced"):
  /// never the subtitles picked to follow the dialogue.
  signsOnly,
}

class SubtitleService {
  static final SubtitleService _instance = SubtitleService._internal();
  factory SubtitleService() => _instance;
  SubtitleService._internal();

  final Dio _dio = Dio();

  /// Fetch subtitles from Stremio OpenSubtitles v3 addon
  /// For Movies: https://opensubtitles-v3.strem.io/subtitles/movie/{imdbId}.json
  /// For Series: https://opensubtitles-v3.strem.io/subtitles/series/{imdbId}:{season}:{episode}.json
  ///
  /// With [videoHash] (see [videoFingerprint]), subtitles made for this
  /// very file are found too ([SubtitleTrackData.matchesFile]).
  ///
  /// The library not answering gives an empty list, as if it had none; with
  /// [orThrow], it throws, for it to be asked again.
  Future<List<SubtitleTrackData>> fetchSubtitles(
    String imdbId, {
    int? season,
    int? episode,
    int? videoSizeBytes,
    String? filename,
    String? videoHash,
    bool orThrow = false,
  }) async {
    try {
      final extraParts = <String>[
        if (videoHash != null) 'videoHash=$videoHash',
        if (videoSizeBytes != null && videoSizeBytes > 0)
          'videoSize=$videoSizeBytes',
        if (filename != null && filename.isNotEmpty)
          'filename=${Uri.encodeComponent(filename)}',
      ];
      final extraPath = extraParts.isEmpty ? '' : '/${extraParts.join('&')}';
      final String url;
      if (season != null && episode != null) {
        url =
            'https://opensubtitles-v3.strem.io/subtitles/series/$imdbId:$season:$episode$extraPath.json';
      } else {
        url =
            'https://opensubtitles-v3.strem.io/subtitles/movie/$imdbId$extraPath.json';
      }

      SubtitleTest.failIfLate(list: true);
      // (Dio waits for ever by itself: on a connection the film was filling,
      // the list never came, and nothing said so.)
      final response =
          await _dio.get(url).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200 && response.data != null) {
        final subtitlesJson = response.data['subtitles'] as List?;
        if (subtitlesJson != null) {
          final found = subtitlesJson
              .map((s) => SubtitleTrackData.fromJson(s as Map<String, dynamic>))
              .toList();
          return SubtitleTest.bad ? await _misTimed(found) : found;
        }
      }
      return [];
    } catch (e) {
      print('SubtitleService Error: $e');
      if (orThrow) rethrow;
      return [];
    }
  }

  /// [SubtitleTest.bad]: every English copy downloaded now, moved by its
  /// own amount and kept on the device, the file shown and listened to in
  /// its place; none counts as made for the file.
  Future<List<SubtitleTrackData>> _misTimed(
      List<SubtitleTrackData> found) async {
    final temp = await getTemporaryDirectory();
    return Future.wait([
      for (final s in found)
        () async {
          if (s.lang != 'eng' && s.lang != 'en') return s;
          if (!s.url.startsWith('http')) return s;
          try {
            final r = await _dio.get<String>(s.url,
                options: Options(responseType: ResponseType.plain));
            final shift = SubtitleTest.shiftFor(s.id);
            final file = File('${temp.path}${Platform.pathSeparator}'
                'popcorn_test_${s.id}.srt');
            await file.writeAsString(SubtitleTest.moved(r.data ?? '', shift));
            print('[test] subtitle ${s.id} moved ${shift.toStringAsFixed(2)} s');
            return SubtitleTrackData(
              id: s.id,
              url: file.path,
              lang: s.lang,
              label: s.label,
              releaseName: s.releaseName,
              releaseGroup: s.releaseGroup,
            );
          } catch (e) {
            print('[test] subtitle ${s.id} not moved: $e');
            return s;
          }
        }(),
    ]);
  }

  /// The video at [streamUrl]'s fingerprint, as OpenSubtitles knows files
  /// by — from its size and first and last 64 KB — and its size. Null if
  /// it couldn't be read within [timeout]. Reading a torrent stream's end
  /// has the engine fetch it first: wanted only once the video plays (see
  /// PlayerScreen._fingerprintSubtitles), and given up on properly — the
  /// reads cancelled, not left fetching.
  Future<({String hash, int size})?> videoFingerprint(
    String streamUrl, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final cancel = CancelToken();
    final timer = Timer(timeout, () => cancel.cancel('too slow'));
    Future<Response<List<int>>> read(String range) => _dio.get<List<int>>(
          streamUrl,
          cancelToken: cancel,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {'Range': 'bytes=$range'},
          ),
        );
    try {
      final head = await read('0-65535');
      // "bytes 0-65535/<size>"
      final size = int.tryParse(
          head.headers.value('content-range')?.split('/').last ?? '');
      if (size == null || size < 2 * 65536) return null;
      final tail = await read('${size - 65536}-${size - 1}');
      return (
        hash: openSubtitlesHash(size, Uint8List.fromList(head.data!),
            Uint8List.fromList(tail.data!)),
        size: size,
      );
    } catch (_) {
      return null;
    } finally {
      timer.cancel();
    }
  }

  /// OpenSubtitles' hash: the file's [size] plus every 8 bytes of its
  /// first and last 64 KB ([head], [tail]) read as numbers, wrapping at 64
  /// bits — as 16 hex digits.
  static String openSubtitlesHash(int size, Uint8List head, Uint8List tail) {
    var hash = size;
    for (final chunk in [head, tail]) {
      final data = ByteData.sublistView(chunk);
      for (var i = 0; i + 8 <= chunk.length; i += 8) {
        hash += data.getInt64(i, Endian.little); // Wraps, as it should.
      }
    }
    return BigInt.from(hash).toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }

  /// [subs] best first for the video [videoName] (its torrent's name and
  /// file name): made for this very file; then for the same release — its
  /// group's, from the same kind of source (Blu-ray, web, TV), the same
  /// streaming service — as those are timed alike. Otherwise as they came.
  static List<SubtitleTrackData> rank(
    List<SubtitleTrackData> subs,
    String videoName,
  ) {
    final scored = [
      for (var i = 0; i < subs.length; i++)
        (i: i, s: subs[i], score: likeness(subs[i], videoName)),
    ]..sort((a, b) =>
        a.score != b.score ? b.score - a.score : a.i - b.i);
    return [for (final e in scored) e.s];
  }

  /// How alike [s]'s release and the video [videoName]'s are, for timing:
  /// 100 made for this very file; +4 the same release group, +2 the same
  /// kind of source (Blu-ray, web, TV), +1 the same streaming service.
  /// Negative when a digital video is paired with a cinema release subtitle.
  static int likeness(SubtitleTrackData s, String videoName) {
    final video = _tokens(videoName);
    final videoSource = _source(video);
    final release = _tokens(s.releaseName ?? '');
    if (videoSource != null && release.any(_cinemaSources.contains)) return -1;
    if (s.matchesFile) return 100;
    var score = 0;
    final group = s.releaseGroup?.toLowerCase();
    if (group != null && video.contains(group)) score += 4;
    if (videoSource != null && _source(release) == videoSource) score += 2;
    for (final service in _services) {
      if (video.contains(service) && release.contains(service)) score += 1;
    }
    return score;
  }

  /// What [s] was written for, by the words in its name and title.
  static SubtitleKind kindOf(SubtitleTrackData s) {
    final words = _tokens('${s.releaseName ?? ''} ${s.label ?? ''}');
    final full = words.contains('full') || words.contains('dialogue');
    if (!full &&
        (words.contains('signs') ||
            words.contains('songs') ||
            // Also glued to the group's name: Kraven the Hunter's
            // "…WEB.h264-ETHELforced", its few lines of Russian.
            words.any((w) => w.endsWith('forced')))) {
      return SubtitleKind.signsOnly;
    }
    if (words.contains('cc') ||
        words.contains('sdh') ||
        words.contains('dub') ||
        words.contains('dubbed') ||
        words.contains('dubtitle') ||
        words.contains('dubtitles') ||
        words.contains('closedcaptions') ||
        (words.contains('closed') && words.contains('captions'))) {
      return SubtitleKind.forDub;
    }
    return SubtitleKind.dialogue;
  }

  /// Whether [s]'s file name says it's for another episode of the same
  /// season — "S01E05" when the one wanted is S01E07 (any of [wanted]: the
  /// episode in IMDb's numbering and in TMDB's, which differ for long
  /// anime). People upload subtitles under the wrong episode now and then.
  /// A name that numbers another season, or episodes some other way
  /// (absolute numbers), says nothing either way: kept.
  static bool namesAnotherEpisode(
      SubtitleTrackData s, List<(int, int)> wanted) {
    final name = '${s.releaseName ?? ''} ${s.label ?? ''}'.toLowerCase();
    final named = <(int, int)>{};
    for (final m in RegExp(r'(?<![a-z0-9])s(\d{1,2})[ ._-]?((?:e\d{1,4}[ ._-]?)+)')
        .allMatches(name)) {
      final season = int.parse(m[1]!);
      for (final e in RegExp(r'e(\d{1,4})').allMatches(m[2]!)) {
        named.add((season, int.parse(e[1]!)));
      }
    }
    for (final m in RegExp(r'(?<![a-z0-9])(\d{1,2})x(\d{2,3})(?![a-z0-9])')
        .allMatches(name)) {
      named.add((int.parse(m[1]!), int.parse(m[2]!)));
    }
    if (named.isEmpty) return false;
    if (named.any(wanted.contains)) return false;
    final seasons = {for (final w in wanted) w.$1};
    return named.any((n) => seasons.contains(n.$1));
  }

  /// The kind of source [name] (a release's) says it's from: "bluray",
  /// "web", "hdtv", "dvd" — or null.
  static String? sourceOf(String name) => _source(_tokens(name));

  /// Whether [s] was made from another kind of video than [videoName] (its
  /// torrent's name and file name): both known, and not the same (a TV
  /// broadcast's for a web copy, a DVD's for a Blu-ray). Never for one made
  /// for this very file.
  static bool fromOtherSource(SubtitleTrackData s, String videoName) {
    if (s.matchesFile) return false;
    final video = sourceOf(videoName);
    final release = sourceOf(s.releaseName ?? '');
    return video != null && release != null && video != release;
  }

  /// Whether [s] was made for an early or hard-coded recording: subtitles
  /// burnt into the picture ("HC", "HCSub", "HardSub", "KORSUB") or filmed
  /// in a cinema (CAM, HDTS, TELESYNC). Such subtitles are usually typed up
  /// from the burnt-in ones, a translation, rather than what's said:
  /// Kraven the Hunter's for "…1080p.WEBRip.HC…-xCLuMsYx" had "Mom never
  /// did anything like this" for "Mom never made us do shit like this".
  /// Also one made for this very file (in time, but the words still
  /// re-told): that one was, for the GalaxyRG copy of the same recording.
  static bool madeForEarlyRecording(SubtitleTrackData s) =>
      !s.isEmbedded && namesEarlyRecording(s.releaseName ?? '');

  /// Whether the release name [name] is an early or hard-coded recording's
  /// (see [madeForEarlyRecording]).
  static bool namesEarlyRecording(String name) {
    final t = _tokens(name);
    return t.any(_cinemaSources.contains) ||
        t.any(_hardCodedWords.contains) ||
        (t.contains('hard') &&
            (t.contains('coded') || t.contains('sub') || t.contains('subs')));
  }

  /// Whether the release name [name] says its subtitles are burnt into the
  /// picture ("HC", "HCSub", "HardSub", "KORSUB").
  static bool namesHardCoded(String name) {
    final t = _tokens(name);
    return t.any((w) => w != 'tsrip' && _hardCodedWords.contains(w)) ||
        (t.contains('hard') &&
            (t.contains('coded') || t.contains('sub') || t.contains('subs')));
  }

  static const _hardCodedWords = {
    'hc', 'hcsub', 'hcsubs', 'hardsub', 'hardsubs', 'hardsubbed',
    'hardcoded', 'korsub', 'korsubs', 'tsrip',
  };

  /// Whether [s] and the video [videoName] are one a TV broadcast and the
  /// other not: cut differently at the ad breaks, so [s] can be off by
  /// different amounts in different parts (see
  /// SubtitleTimingEvidence.minApart).
  static bool broadcastMismatch(SubtitleTrackData s, String videoName) =>
      fromOtherSource(s, videoName) &&
      (sourceOf(videoName) == 'hdtv' || sourceOf(s.releaseName ?? '') == 'hdtv');

  /// Whether [s] was made for the release of the video [videoName] (its
  /// torrent's name and file name), as someone downloading a torrent picks
  /// subtitles by its name: the same release group, from the same kind of
  /// source (Blu-ray, web, TV) — "…720p.BluRay.x264-SPARKS" for a SPARKS
  /// Blu-ray copy, "…WEBRip.x264-[YTS.AM]" for a YTS web one. Never a
  /// cinema recording's. (Made for this very file: yes, of course.)
  static bool madeForRelease(SubtitleTrackData s, String videoName) {
    if (s.matchesFile) return true;
    final video = _tokens(videoName);
    final source = _source(video);
    final release = _tokens(s.releaseName ?? '');
    if (source == null || release.any(_cinemaSources.contains)) return false;
    if (_source(release) != source) return false;
    final name = s.releaseName ?? '';
    final dash = name.lastIndexOf('-');
    final groups = [
      _groupWord(s.releaseGroup),
      // The release name's end: "x264-SPARKS", "x264-[YTS.AM]".
      if (dash >= 0) _groupWord(name.substring(dash + 1)),
    ];
    return groups.any((g) => g != null && video.contains(g));
  }

  /// A release group's word, lowercase ("SPARKS", "[YTS.AM]" → "yts"),
  /// or null when [text] isn't one: a codec, a resolution, a size.
  static String? _groupWord(String? text) {
    final word = (text ?? '')
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    if (word.length < 2 ||
        RegExp(r'^(\d+[a-z]*|[xh]26[45]|hevc|avc|aac\d*|ac3|dts|ddp?\d*|'
                r'atmos|truehd|web|webrip|webdl|bluray|bdrip|brrip|hdtv|'
                r'hdrip|dvdrip|remux|mkv|mp4|srt|eng|english|'
                // The end of "WEB-DL", "WEB-DLRip", "Blu-ray", "Web-Rip":
                // "…AMZN WEB-DL x265 RZeroX)_Track03" isn't group "DL".
                r'dl|dlrip|ray|rip)$')
            .hasMatch(word)) {
      return null;
    }
    return word;
  }

  static const _cinemaSources = {
    'cam', 'camrip', 'hdcam', 'hdts', 'telesync', 'telecine', 'predvdrip',
  };

  static const _services = {'amzn', 'nf', 'dsnp', 'hmax', 'max', 'atvp', 'pcok', 'hulu', 'pmtp', 'cbs'};

  static Set<String> _tokens(String name) => name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((t) => t.isNotEmpty)
      .toSet();

  static String? _source(Set<String> t) {
    if (t.contains('bluray') ||
        t.contains('bdrip') ||
        t.contains('brrip') ||
        t.contains('bdremux') ||
        t.contains('remux')) {
      return 'bluray';
    }
    if (t.contains('web') || t.contains('webrip') || t.contains('webdl')) {
      return 'web';
    }
    if (t.contains('hdtv')) return 'hdtv';
    if (t.contains('dvdrip') || t.contains('dvd')) return 'dvd';
    return null;
  }
}
