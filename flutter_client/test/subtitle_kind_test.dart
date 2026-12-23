import 'package:flutter_client/services/subtitle_service.dart';
import 'package:flutter_test/flutter_test.dart';

SubtitleTrackData track({String? release, String? label}) => SubtitleTrackData(
    id: '${release ?? ''}|${label ?? ''}',
    url: 'u',
    lang: 'eng',
    releaseName: release,
    label: label);

/// What a subtitle was written for, read from its name or title
/// (SubtitleService.kindOf): an English dub wants the dub's captions, the
/// original voices the usual translation, and signs-only tracks neither.
void main() {
  SubtitleKind kind({String? release, String? label}) =>
      SubtitleService.kindOf(track(release: release, label: label));

  test('signs and songs, and forced tracks', () {
    expect(kind(label: 'Signs & Songs'), SubtitleKind.signsOnly);
    expect(kind(label: 'English [Signs/Songs]'), SubtitleKind.signsOnly);
    expect(kind(label: 'Forced'), SubtitleKind.signsOnly);
    // Glued to the release group: Kraven the Hunter's.
    expect(kind(release: 'Kraven.The.Hunter.2024.1080p.WEB.h264-ETHELforced'),
        SubtitleKind.signsOnly);
  });

  group('made for an early or hard-coded recording (re-told, last)', () {
    bool early(String release) =>
        SubtitleService.madeForEarlyRecording(track(release: release));

    test('hard-coded and cinema recordings', () {
      expect(early('Kraven.The.Hunter.2024.1080p.WEBRip.HC.DD2.0.x264-xCLuMsYx'),
          isTrue);
      expect(early('Kraven.The.Hunter.2024.1080p.HC.WebRip.X264.COLLECTiVE-bul'),
          isTrue);
      expect(early('Movie.2024.1080p.WEBRip.HCSub-GRP'), isTrue);
      expect(early('Movie 2024 Hard Coded Subs 720p'), isTrue);
      expect(early('Movie.2024.KORSUB.HDRip'), isTrue);
      expect(early('Kraven.The.Hunter.2024.720p.HDCAM.x264'), isTrue);
    });

    test('the official and other ordinary releases', () {
      expect(early('Kraven.the.Hunter.2024.1080p.AMZN.WEB-DL.DDP5.1.H.264'),
          isFalse);
      expect(early('Kraven.The.Hunter.2024.720p.BluRay.x264.AAC-[YTS.MX]'),
          isFalse);
      expect(early('Kraven.Il.Cacciatore.2024.1080p.WEB-DL.DDP5.1.H.264-FHC'),
          isFalse);
      expect(early('Kraven.The.Hunter.2024.1080p.WEBRip.1400MB.DD5.1.x264-GalaxyRG'),
          isFalse);
    });

    test('only burnt-in subtitles count as hard-coded', () {
      expect(SubtitleService.namesHardCoded('Movie.2024.1080p.HC.WebRip'), isTrue);
      expect(SubtitleService.namesHardCoded('Movie.2024.720p.HDCAM.x264'),
          isFalse);
    });
  });

  test('full subtitles that include signs follow the dialogue', () {
    expect(kind(label: 'Full Subs (Signs included)'), SubtitleKind.dialogue);
  });

  test("the dub's captions", () {
    expect(kind(label: 'English CC'), SubtitleKind.forDub);
    expect(kind(label: 'English (SDH)'), SubtitleKind.forDub);
    expect(kind(release: 'Attack.on.Titan.S02E02.Dubtitles.1080p'),
        SubtitleKind.forDub);
    expect(kind(release: 'Show.S01E01.DUBBED.1080p.WEB'), SubtitleKind.forDub);
    expect(kind(label: 'Closed Captions'), SubtitleKind.forDub);
  });

  test('the usual translation, and a Dual Audio release name', () {
    expect(kind(label: 'English [Full]'), SubtitleKind.dialogue);
    expect(
        kind(
            release: '[AniDL] Shingeki no Kyojin S2 - E02 [27] [BD][720p]'
                '[10bit][Dual Audio][x265][Ranger]'),
        SubtitleKind.dialogue);
    expect(kind(), SubtitleKind.dialogue);
  });
}
