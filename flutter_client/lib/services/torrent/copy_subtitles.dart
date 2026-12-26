import 'dart:convert';
import 'dart:typed_data';

import 'package:libtorrent_flutter/libtorrent_flutter.dart' show FileInfo;

import 'torrent_engine_service.dart';

/// A subtitle file that comes with a copy, next to its video: [index] in
/// the torrent, its language as the player's subtitle lists have it ("eng",
/// "pob"; null when its name doesn't say), and whether it's captions for
/// the deaf ([sdh]).
typedef CopySubtitle = ({FileInfo file, String? lang, bool sdh});

/// The subtitle files a copy carries beside its video ("Subs/English.srt",
/// "Movie.2026.en.srt"): which belong to the video playing, their language,
/// and their text. The online library may have nothing for a new film yet
/// (The Man with the Bag, Dec 2026) while its copies bring two dozen.
class CopySubtitles {
  static const _types = {'srt', 'vtt', 'ass', 'ssa'};

  // A subtitle file bigger than this isn't one (or is full of drawings).
  static const _maxBytes = 3 * 1024 * 1024;
  static const _atMost = 60;

  // Not the dialogue: foreign lines only, signs, songs, commentary, and
  // the subtitles of samples and extras.
  static const _notDialogue = {
    'forced', 'foreign', 'signs', 'songs', 'commentary', 'sample', 'trailer',
    'extras', 'featurette', 'featurettes', 'lyrics', 'karaoke',
  };

  /// The subtitle files in [files] for the video at [videoIndex].
  static List<CopySubtitle> of(List<FileInfo> files, int videoIndex) {
    final video = files.where((f) => f.index == videoIndex).firstOrNull;
    if (video == null) return const [];
    final videoBase = _base(video.name);
    final episode = _episodeOf(video.name);
    // Several videos (a season pack, a collection): only what's named for
    // this one.
    final alone = files
            .where((f) =>
                f.isStreamable &&
                !_types.contains(_type(f.name)) &&
                f.size > video.size * 0.25)
            .length <=
        1;
    final found = <CopySubtitle>[];
    for (final f in files) {
      if (!_types.contains(_type(f.name))) continue;
      if (f.size < 200 || f.size > _maxBytes) continue;
      final folders = _folders(f);
      final base = _base(f.name);
      if (!alone) {
        final named = base.toLowerCase().startsWith(videoBase.toLowerCase()) ||
            folders.any((d) => d.toLowerCase() == videoBase.toLowerCase());
        final own = _episodeOf(f.name) ??
            folders.reversed.map(_episodeOf).whereType<String>().firstOrNull;
        if (!named && (episode == null || own != episode)) continue;
      }
      final words = _ownWords(base, videoBase);
      if (words.any(_notDialogue.contains) ||
          folders.any((d) => _tokens(d).any(_notDialogue.contains))) {
        continue;
      }
      final lang = languageIn(words);
      found.add((
        file: f,
        lang: lang,
        sdh: words.contains('sdh') ||
            words.contains('cc') ||
            // "eng.HI": for the hard of hearing — not Hindi, next to a
            // language.
            (words.contains('hi') && lang != null && lang != 'hin'),
      ));
      if (found.length >= _atMost) break;
    }
    return found;
  }

  /// The main video of [files], when the finder didn't say; null if none.
  static int? videoIn(List<FileInfo> files) {
    try {
      return TorrentEngineService.chooseVideoFile(files);
    } catch (_) {
      return null;
    }
  }

  static String _type(String name) =>
      name.substring(name.lastIndexOf('.') + 1).toLowerCase();

  static String _base(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static List<String> _folders(FileInfo f) {
    final parts = f.path.split(RegExp(r'[/\\]'));
    // Not the torrent's own folder, nor the file's name.
    return parts.length <= 2 ? const [] : parts.sublist(1, parts.length - 1);
  }

  static final _episodePattern = RegExp(
      r'(?<![a-z0-9])(?:s(\d{1,2})[ ._-]?e(\d{1,4})|(\d{1,2})x(\d{2,3}))(?!\d)',
      caseSensitive: false);

  /// "1x5" for "…S01E05…" or "…1x05…", or null.
  static String? _episodeOf(String name) {
    final m = _episodePattern.firstMatch(name);
    if (m == null) return null;
    return '${int.parse(m[1] ?? m[3]!)}x${int.parse(m[2] ?? m[4]!)}';
  }

  static List<String> _tokens(String s) => [
        for (final w in s.toLowerCase().split(RegExp(r'[^a-z]+')))
          if (w.isNotEmpty) w,
      ];

  /// The words of a subtitle's name that aren't the video's own: what's
  /// left after the words both start with ("The.English.Patient.1996.fr"
  /// says "fr"). All of them for a name of one word ("English").
  static List<String> _ownWords(String base, String videoBase) {
    final words = _tokens(base), video = _tokens(videoBase);
    if (words.length < 2) {
      return words.length == 1 && video.length == 1 && words[0] == video[0]
          ? const []
          : words;
    }
    var same = 0;
    while (same < words.length &&
        same < video.length &&
        words[same] == video[same]) {
      same++;
    }
    return words.sublist(same);
  }

  /// The language [words] name: a full name or three-letter code first,
  /// then a two-letter one (only when there's little else, as "it" and "no"
  /// are words too). Null if none.
  static String? languageIn(List<String> words) {
    String? found;
    for (final w in words) {
      found = _names[w];
      if (found != null) break;
    }
    if (found == null && words.length <= 3) {
      for (final w in words) {
        found = _short[w];
        if (found != null) break;
      }
    }
    if (found == 'por' &&
        words.any(const {'brazilian', 'brazil', 'br'}.contains)) {
      return 'pob';
    }
    if (found == 'spa' &&
        words.any(const {'latin', 'latino', 'latinoamerica', 'lat'}.contains)) {
      return 'spn';
    }
    if (found == 'chi' &&
        words.any(const {'traditional', 'cht', 'hant'}.contains)) {
      return 'zht';
    }
    return found;
  }

  static final Map<String, String> _names = {
    for (final e in _languages.entries)
      for (final w in e.value.split(' '))
        if (w.length > 2) w: e.key,
  };
  static final Map<String, String> _short = {
    for (final e in _languages.entries)
      for (final w in e.value.split(' '))
        if (w.length == 2) w: e.key,
  };

  // The player's code for each language, and what files call it.
  static const _languages = {
    'eng': 'english eng en',
    'sin': 'sinhala sinhalese sin si',
    'spa': 'spanish espanol castellano spa esp es',
    'spn': 'latino',
    'fre': 'french francais fre fra fr',
    'ger': 'german deutsch ger deu de',
    'ita': 'italian italiano ita it',
    'por': 'portuguese portugues por pt',
    'pob': 'brazilian pob br',
    'rus': 'russian rus ru',
    'chi': 'chinese chi zho chs simplified zh',
    'zht': 'cht zht',
    'jpn': 'japanese jpn jap ja',
    'kor': 'korean kor ko',
    'ara': 'arabic ara ar',
    'tur': 'turkish tur tr',
    'dut': 'dutch nederlands dut nld nl',
    'swe': 'swedish swe sv',
    'nor': 'norwegian nor nob no nb',
    'dan': 'danish dan da',
    'fin': 'finnish fin fi',
    'pol': 'polish polski pol pl',
    'ind': 'indonesian ind id',
    'vie': 'vietnamese vie vi',
    'hin': 'hindi hin hi',
    'tam': 'tamil tam ta',
    'tel': 'telugu tel te',
    'mal': 'malayalam mal ml',
    'kan': 'kannada kan kn',
    'ben': 'bengali ben bn',
    'mar': 'marathi mar mr',
    'urd': 'urdu urd ur',
    'may': 'malay may msa ms',
    'tha': 'thai tha th',
    'per': 'persian farsi per fas fa',
    'heb': 'hebrew heb he iw',
    'gre': 'greek gre ell el',
    'hrv': 'croatian hrv hr',
    'srp': 'serbian srp sr',
    'bos': 'bosnian bos bs',
    'slv': 'slovenian slv sl',
    'mac': 'macedonian mac mkd mk',
    'alb': 'albanian alb sqi sq',
    'bul': 'bulgarian bul bg',
    'rum': 'romanian rum ron ro',
    'hun': 'hungarian magyar hun hu',
    'cze': 'czech cze ces cs cz',
    'slo': 'slovak slo slk sk',
    'ukr': 'ukrainian ukr uk ua',
    'est': 'estonian est et',
    'lav': 'latvian lav lv',
    'lit': 'lithuanian lit lt',
    'ice': 'icelandic ice isl is',
    'cat': 'catalan cat ca',
    'baq': 'basque baq eus eu',
    'glg': 'galician glg gl',
    'fil': 'filipino tagalog fil tgl tl',
  };

  // Languages whose old files are in the Western European character set.
  static const _western = {
    'eng', 'spa', 'spn', 'fre', 'ger', 'ita', 'por', 'pob', 'dut', 'swe',
    'nor', 'dan', 'fin', 'ice', 'cat', 'baq', 'glg', 'ind', 'may', 'fil',
  };

  /// The text in a subtitle file's [bytes], in [lang] if known. Null when
  /// it can't be read for sure: not all downloaded (stretches of zeros), or
  /// in an old character set that isn't Western Europe's.
  static String? textOf(Uint8List bytes, String? lang) {
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
            (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      final little = bytes[0] == 0xFF;
      final data = ByteData.sublistView(bytes);
      final units = [
        for (var i = 2; i + 1 < bytes.length; i += 2)
          data.getUint16(i, little ? Endian.little : Endian.big),
      ];
      return units.contains(0) ? null : String.fromCharCodes(units);
    }
    if (bytes.contains(0)) return null;
    final start = bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? 3
        : 0;
    final body = Uint8List.sublistView(bytes, start);
    try {
      return utf8.decode(body);
    } on FormatException {
      return lang == null || _western.contains(lang)
          ? latin1.decode(body)
          : null;
    }
  }

  static final _englishWords =
      RegExp(r"(?<![a-z'])(the|you|and|what|that|is|of|to)(?![a-z'])",
          caseSensitive: false);
  static final _anyWord = RegExp(r"[\p{L}']+", unicode: true);

  /// Whether [text] reads as English: for a file whose name doesn't say
  /// its language (one named just as the video is).
  static bool readsAsEnglish(String text) {
    final words = _anyWord.allMatches(text).length;
    return words >= 50 && _englishWords.allMatches(text).length > words * 0.1;
  }
}
