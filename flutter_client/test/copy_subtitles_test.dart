import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_client/services/torrent/copy_subtitles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libtorrent_flutter/libtorrent_flutter.dart';

FileInfo file(int index, String path, [int size = 110000]) => FileInfo(
      index: index,
      name: path.split('/').last,
      path: path,
      size: size,
      isStreamable: path.endsWith('.mp4') || path.endsWith('.mkv'),
    );

Map<String, String?> langs(List<FileInfo> files, int video) => {
      for (final s in CopySubtitles.of(files, video))
        s.file.path.split('/').skip(1).join('/'): s.lang,
    };

void main() {
  test("The Man with the Bag's YTS copy", () {
    const top = 'The Man with the Bag (2026) [1080p] [YTS]';
    const name = 'The.Man.With.The.Bag.2026.1080p.WEBRip.x264.AAC5.1-[YTS.GG - YTS.BZ]';
    final files = [
      file(0, '$top/$name.mp4', 2200000000),
      file(1, '$top/$name.srt'),
      file(2, '$top/YTSProxies.com.txt', 848),
      for (final (i, n) in const [
        'English', 'SDH.eng.HI', 'por', 'Brazilian.por', 'Latin American.spa',
        'Simplified.chi', 'Traditional.chi', 'may', 'mal', 'Forced.eng',
      ].indexed)
        file(10 + i, '$top/Subs/$n.srt'),
    ];
    expect(langs(files, 0), {
      '$name.srt': null,
      'Subs/English.srt': 'eng',
      'Subs/SDH.eng.HI.srt': 'eng',
      'Subs/por.srt': 'por',
      'Subs/Brazilian.por.srt': 'pob',
      'Subs/Latin American.spa.srt': 'spn',
      'Subs/Simplified.chi.srt': 'chi',
      'Subs/Traditional.chi.srt': 'zht',
      'Subs/may.srt': 'may',
      'Subs/mal.srt': 'mal',
    });
    expect([
      for (final s in CopySubtitles.of(files, 0))
        if (s.sdh) s.file.name
    ], ['SDH.eng.HI.srt']);
  });

  test("a season pack: only the episode's own", () {
    final files = [
      file(0, 'Show/Show.S01E01.720p.mkv', 900000000),
      file(1, 'Show/Show.S01E02.720p.mkv', 900000000),
      file(2, 'Show/Subs/Show.S01E01.720p/2_English.srt'),
      file(3, 'Show/Subs/Show.S01E02.720p/2_English.srt'),
      file(4, 'Show/Show.S01E02.720p.fr.srt'),
      file(5, 'Show/Subs/Show 1x02 German.srt'),
      file(6, 'Show/Subs/English.srt'),
    ];
    expect(langs(files, 1), {
      'Subs/Show.S01E02.720p/2_English.srt': 'eng',
      'Show.S01E02.720p.fr.srt': 'fre',
      'Subs/Show 1x02 German.srt': 'ger',
    });
  });

  test("the film's own words aren't its subtitles' language", () {
    final files = [
      file(0, 'F/The.English.Patient.1996.mkv', 900000000),
      file(1, 'F/The.English.Patient.1996.srt'),
      file(2, 'F/The.English.Patient.1996.it.srt'),
    ];
    expect(langs(files, 0), {
      'The.English.Patient.1996.srt': null,
      'The.English.Patient.1996.it.srt': 'ita',
    });
  });

  test('text: UTF-8, UTF-16, old Western files; never a half-written one', () {
    Uint8List b(List<int> l) => Uint8List.fromList(l);
    expect(CopySubtitles.textOf(b([0xEF, 0xBB, 0xBF, ...utf8.encode('සිංහල')]), 'sin'), 'සිංහල');
    expect(CopySubtitles.textOf(b([0xFF, 0xFE, 0x41, 0, 0x42, 0]), 'eng'), 'AB');
    expect(CopySubtitles.textOf(b([0x63, 0x61, 0x66, 0xE9]), 'fre'), 'café');
    expect(CopySubtitles.textOf(b([0x63, 0x61, 0x66, 0xE9]), 'ara'), isNull);
    expect(CopySubtitles.textOf(b([0x41, 0, 0, 0]), 'eng'), isNull);
  });

  test('English is told from another language', () {
    expect(CopySubtitles.readsAsEnglish('What is that? You and the man have to go. ' * 10), isTrue);
    expect(CopySubtitles.readsAsEnglish('Was ist das? Du und der Mann müsst jetzt gehen. ' * 10), isFalse);
  });
}
