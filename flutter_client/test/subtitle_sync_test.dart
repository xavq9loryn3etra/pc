import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_client/services/subtitle_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// [seconds] of made-up sound: a quiet hum and hiss, with a "voice" (a
/// buzzing 140 Hz tone with harmonics, swelling four times a second, as
/// syllables do) wherever [talk] has someone talking.
Int16List _sound(double seconds, List<SubtitleCue> talk, {int seed = 1}) {
  final rnd = math.Random(seed);
  const rate = SubtitleSync.sampleRate;
  final pcm = Int16List((seconds * rate).round());
  var c = 0;
  for (var i = 0; i < pcm.length; i++) {
    final t = i / rate;
    var v = 300 * math.sin(2 * math.pi * 60 * t) + 200 * (rnd.nextDouble() - .5);
    while (c < talk.length && talk[c].end < t) {
      c++;
    }
    if (c < talk.length && talk[c].start <= t) {
      final syllable = 0.5 + 0.5 * math.sin(2 * math.pi * 4 * t);
      var voice = 0.0;
      for (var h = 1; h <= 12; h++) {
        voice += math.sin(2 * math.pi * 140 * h * t) / h;
      }
      v += 4000 * syllable * voice;
    }
    pcm[i] = v.round().clamp(-32768, 32767);
  }
  return pcm;
}

/// Lines of talk, 1–4 s each with 0.5–4 s between, from 2 s to [until].
List<SubtitleCue> _talk(double until, {int seed = 7}) {
  final rnd = math.Random(seed);
  final cues = <SubtitleCue>[];
  var t = 2.0;
  while (true) {
    final length = 1 + rnd.nextDouble() * 3;
    if (t + length > until) break;
    cues.add(SubtitleCue(t, t + length));
    t += length + 0.5 + rnd.nextDouble() * 3.5;
  }
  return cues;
}

void main() {
  group('timing evidence', () {
    test('a shift requires two separate stretches that agree', () {
      const strong = SubtitleSyncResult(delay: 2, speed: 1, score: .4, margin: .1, sure: true);
      const noise = SubtitleSyncResult(delay: 2, speed: 1, score: .4, margin: .005);
      final evidence = SubtitleTimingEvidence();
      expect(evidence.confirms(strong, 0, 160), isFalse);
      expect(evidence.confirms(strong, 15, 175), isFalse); // overlaps
      expect(evidence.confirms(noise, 180, 340), isFalse); // no real peak
      expect(evidence.confirms(strong, 180, 340), isTrue);
      expect(evidence.confirms(strong, 400, 560), isFalse); // starts afresh
    });

    test('two answers that are each "not sure" confirm when they agree', () {
      // Street Fighter (tt27419420) on the S10: the copy that fits.
      const a = SubtitleSyncResult(delay: -0.07, speed: 1, score: .207, margin: .073);
      const b = SubtitleSyncResult(delay: 0.33, speed: 1, score: .202, margin: .063);
      final evidence = SubtitleTimingEvidence();
      expect(evidence.confirms(a, 3017, 3137), isFalse);
      expect(evidence.confirms(b, 3137, 3257), isTrue);
    });

    test('a weak answer in a fight scene confirms nothing', () {
      // Street Fighter on the S10: a copy that fits nowhere agreed with
      // itself by chance (-10.95 s, then -10.56 s in a fight).
      const a = SubtitleSyncResult(delay: -10.95, speed: 1, score: .182, margin: .033);
      const b = SubtitleSyncResult(delay: -10.56, speed: 1, score: .141, margin: .019);
      final evidence = SubtitleTimingEvidence();
      expect(evidence.confirms(a, 3018, 3138), isFalse);
      expect(evidence.confirms(b, 3348, 3468), isFalse);
    });

    test("a series' earlier episode's timing: one listen agreeing confirms", () {
      // Attack on Titan S2E5 and E6, same releases: both +50 s.
      final evidence = SubtitleTimingEvidence()..seed(50.0, 1);
      const near = SubtitleSyncResult(delay: 50.2, speed: 1, score: .2, margin: .05);
      const far = SubtitleSyncResult(delay: 12.0, speed: 1, score: .2, margin: .05);
      expect(evidence.confirms(far, 0, 120), isFalse);
      expect(evidence.confirms(near, 200, 320), isTrue);
    });

    test("a TV broadcast's copy: two stretches ten minutes apart", () {
      // The Mentalist S3E8, a web copy, its broadcast (2HD) subtitles,
      // measured against the sound: +2.05 s from minute 4 to 9, then 0.
      SubtitleSyncResult at(double d) =>
          SubtitleSyncResult(delay: d, speed: 1, score: .3, margin: .08);
      final evidence = SubtitleTimingEvidence(minApart: 600);
      expect(evidence.confirms(at(2.05), 240, 390), isFalse);
      // Separate, but in the same few minutes: not enough.
      expect(evidence.confirms(at(2.05), 390, 540), isFalse);
      expect(evidence.confirms(at(0.0), 840, 990), isFalse);
      expect(evidence.confirms(at(-0.05), 1080, 1230), isFalse);
      // Ten minutes after the first 0: it holds.
      expect(evidence.confirms(at(-0.1), 1590, 1740), isTrue);
      // The same two first stretches, any copy else: confirmed.
      final other = SubtitleTimingEvidence();
      expect(other.confirms(at(2.05), 240, 390), isFalse);
      expect(other.confirms(at(2.05), 390, 540), isTrue);
    });

    test('answers that disagree never confirm', () {
      final evidence = SubtitleTimingEvidence();
      for (final (i, d) in [4.8, 15.9, -7.2, 9.1].indexed) {
        expect(
            evidence.confirms(
                SubtitleSyncResult(delay: d, speed: 1, score: .2, margin: .05),
                i * 200.0,
                i * 200.0 + 120),
            isFalse);
      }
    });
  });

  group('bestStretch', () {
    final cues = [
      // Little said in the first 4 minutes, a lot from 300 s to 420 s.
      for (var t = 10.0; t < 240; t += 30) SubtitleCue(t, t + 1),
      for (var t = 300.0; t < 420; t += 3) SubtitleCue(t, t + 2.5),
    ];

    test('picks the most talking inside what is downloaded', () {
      final s = SubtitleSync.bestStretch(
        cues: cues,
        available: [(start: 0, end: 500)],
        length: 120,
      )!;
      expect(s.start, greaterThanOrEqualTo(290));
      expect(s.end, lessThanOrEqualTo(430));
    });

    test('never past what is downloaded, nor over what was heard', () {
      final s = SubtitleSync.bestStretch(
        cues: cues,
        available: [(start: 0, end: 500)],
        length: 120,
        heard: [(start: 280, end: 400)],
      )!;
      expect(s.start >= 400 || s.end <= 280, isTrue);
      expect(s.end, lessThanOrEqualTo(500));
    });

    test('nothing when no free stretch is long enough', () {
      expect(
        SubtitleSync.bestStretch(
          cues: cues,
          available: [(start: 0, end: 100), (start: 200, end: 250)],
          length: 120,
        ),
        isNull,
      );
    });
  });

  group('parseCues', () {
    test('SRT, leaving out sounds and songs', () {
      const srt = '1\r\n00:00:23,000 --> 00:00:24,500\r\nYou\'re a jerk, Thom.\r\n\r\n'
          '2\n00:00:25,000 --> 00:00:27,000\n[DOOR SLAMS]\n\n'
          '3\n00:00:28,000 --> 00:00:29,000\n♪ La la la ♪\n\n'
          '4\n01:02:03,4 --> 01:02:05,000\n<i>(whispering)</i> Over here.\n';
      final cues = SubtitleSync.parseCues(srt);
      expect(cues.length, 2);
      expect(cues[0].start, 23);
      expect(cues[0].end, 24.5);
      expect(cues[1].start, closeTo(3723.4, 1e-9));
    });

    test('WebVTT', () {
      const vtt = 'WEBVTT\n\n00:01.500 --> 00:03.000\nHi.\n\n'
          '1:00:00.000 --> 1:00:01.000 align:start\nBye.\n';
      final cues = SubtitleSync.parseCues(vtt);
      expect(cues.map((c) => c.start), [1.5, 3600]);
    });

    test('ASS, its text after the ninth comma', () {
      const ass = '[Events]\n'
          'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
          'Dialogue: 0,0:00:05.50,0:00:07.25,Default,,0,0,0,,{\\i1}Well, hello\\Nthere{\\i0}\n'
          'Dialogue: 0,0:00:09.00,0:00:10.00,Default,,0,0,0,,{\\an8}(sighs)\n';
      final cues = SubtitleSync.parseCues(ass);
      expect(cues.length, 1);
      expect(cues.single.start, 5.5);
      expect(cues.single.end, 7.25);
    });
  });

  group('find', () {
    const seconds = 240.0;
    final talk = _talk(seconds);
    final pcm = _sound(seconds, talk);

    test('subtitles 2.75 s early: shown 2.75 s later', () {
      final early = [
        for (final c in talk) SubtitleCue(c.start - 2.75, c.end - 2.75),
      ];
      final r = SubtitleSync.find(pcm, windowStart: 0, cues: early)!;
      expect(r.sure, isTrue);
      expect(r.speed, 1.0);
      expect(r.delay, closeTo(2.75, 0.1));
    });

    test('the sound from partway in, subtitles 12 s late', () {
      const from = 60.0;
      final part = pcm.sublist((from * SubtitleSync.sampleRate).round());
      final late = [for (final c in talk) SubtitleCue(c.start + 12, c.end + 12)];
      final r = SubtitleSync.find(part, windowStart: from, cues: late)!;
      expect(r.sure, isTrue);
      expect(r.delay, closeTo(-12, 0.1));
    });

    test('made for a 25 fps copy: sped up to fit', () {
      const speed = 25 / 23.976;
      final fast = [
        for (final c in talk) SubtitleCue(c.start / speed, c.end / speed),
      ];
      final r = SubtitleSync.find(pcm, windowStart: 0, cues: fast)!;
      expect(r.sure, isTrue);
      expect(r.speed, closeTo(speed, 1e-9));
      expect(r.delay, closeTo(0, 0.1));
    });

    test('subtitles for something else: not sure', () {
      final other = _talk(seconds, seed: 99);
      final r = SubtitleSync.find(pcm, windowStart: 0, cues: other);
      expect(r == null || !r.sure, isTrue);
    });

    test('every copy at once: each gets its own answer', () {
      final early = [
        for (final c in talk) SubtitleCue(c.start - 2.75, c.end - 2.75),
      ];
      final late = [for (final c in talk) SubtitleCue(c.start + 12, c.end + 12)];
      final other = _talk(seconds, seed: 99);
      final r = SubtitleSync.findAll(pcm,
          windowStart: 0, cueSets: [early, other, late]);
      expect(r[0]!.delay, closeTo(2.75, 0.1));
      expect(r[0]!.sure, isTrue);
      expect(r[1] == null || !r[1]!.sure, isTrue);
      expect(r[2]!.delay, closeTo(-12, 0.1));
    });

    test('a copy for something else rarely confirms over many stretches', () {
      // Six 120 s listens of a long talky video, against a dozen unrelated
      // subtitle files: two stretches agreeing by chance must stay rare.
      const long = 720.0;
      final longTalk = _talk(long, seed: 3);
      final longPcm = _sound(long, longTalk, seed: 4);
      var confirmed = 0;
      for (var seed = 100; seed < 112; seed++) {
        final wrong = _talk(long, seed: seed);
        final evidence = SubtitleTimingEvidence();
        for (var s = 0.0; s + 120 <= long; s += 120) {
          final part = longPcm.sublist((s * SubtitleSync.sampleRate).round(),
              ((s + 120) * SubtitleSync.sampleRate).round());
          final r = SubtitleSync.find(part, windowStart: s, cues: wrong);
          if (r != null && evidence.confirms(r, s, s + 120)) confirmed++;
        }
      }
      expect(confirmed, lessThanOrEqualTo(1));

      // The right copy, 5 s late: confirmed by the second stretch.
      final right = [for (final c in longTalk) SubtitleCue(c.start + 5, c.end + 5)];
      final evidence = SubtitleTimingEvidence();
      var at = -1;
      for (var i = 0; i < 6 && at < 0; i++) {
        final s = i * 120.0;
        final part = longPcm.sublist((s * SubtitleSync.sampleRate).round(),
            ((s + 120) * SubtitleSync.sampleRate).round());
        final r = SubtitleSync.find(part, windowStart: s, cues: right);
        if (r != null && evidence.confirms(r, s, s + 120)) at = i;
      }
      expect(at, 1);
    });

    test('too few subtitles around: no answer', () {
      final r = SubtitleSync.find(pcm,
          windowStart: 0, cues: const [SubtitleCue(5, 6), SubtitleCue(9, 10)]);
      expect(r, isNull);
    });
  });
}
