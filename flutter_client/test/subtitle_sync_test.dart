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
  timingRivalsTests();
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

    test('sync pressed: the stretches heard are the ones around there', () {
      // The Mentalist S4E23, all downloaded, sync pressed at minute 20: talk
      // everywhere, the most of it at the start (where the doubted timing
      // was heard).
      final cues = [
        for (var t = 0.0; t < 2500; t += 4)
          SubtitleCue(t, t + (t < 300 ? 3.5 : 2.5)),
      ];
      const all = [(start: 0.0, end: 2520.0)];
      final near = SubtitleSync.around(all, 1200);
      expect(near, [(start: 900.0, end: 1500.0)]);
      final heard = <({double start, double end})>[];
      for (var i = 0; i < 3; i++) {
        final s = SubtitleSync.bestStretch(
            cues: cues,
            available: near,
            length: 120,
            heard: heard,
            near: 1200)!;
        expect(s.start, greaterThanOrEqualTo(900));
        expect(s.end, lessThanOrEqualTo(1500));
        for (final h in heard) {
          expect(s.end <= h.start || s.start >= h.end, isTrue);
        }
        heard.add(s);
      }
      expect(((heard.first.start + heard.first.end) / 2 - 1200).abs(),
          lessThanOrEqualTo(10));
      // Cut to what's downloaded; nothing where nothing is.
      expect(SubtitleSync.around(const [(start: 1100, end: 1250)], 1200),
          [(start: 1100.0, end: 1250.0)]);
      expect(SubtitleSync.around(const [(start: 0, end: 300)], 1200), isEmpty);
    });

    test('too few subtitles around: no answer', () {
      final r = SubtitleSync.find(pcm,
          windowStart: 0, cues: const [SubtitleCue(5, 6), SubtitleCue(9, 10)]);
      expect(r, isNull);
    });
  });
}

/// What the app's own measuring (speech detector and SubtitleSync.findAll)
/// answered for The Mentalist S3E18's video (Crazy4ad, named a web copy,
/// with the DVD's cut) on the owner's laptop, 21 Dec 2026, two minutes at
/// a time from minute 0: delay, score, margin — for the DVD subtitles
/// (REWARD), Amazon's web ones (ViSUM) and another web copy (42m32s).
const _s3e18 = {
  'dvd': [
    (-0.86, .62, .18), (-0.93, .59, .35), (-0.39, .57, .34), (-0.38, .41, .21),
    (-0.38, .42, .24), (-0.31, .58, .34), (-0.27, .53, .26), (-0.33, .52, .36),
    (-0.02, .50, .25), (-0.06, .57, .36), (-0.01, .57, .28), (-0.01, .64, .22),
    (-0.04, .66, .21), (-0.07, .33, .19), (0.04, .57, .37), (-0.05, .46, .28),
    (-0.34, .68, .20), (-0.44, .55, .23), (-0.38, .46, .22), (-0.38, .60, .37),
    (-0.84, .53, .17),
  ],
  'amzn': [
    (0.00, .54, .05), (-0.23, .57, .27), (-0.63, .51, .22), (-0.66, .45, .20),
    (-0.57, .42, .22), (-0.65, .59, .30), (-0.60, .46, .22), (-0.81, .35, .12),
    (-1.53, .41, .10), (-1.41, .49, .26), (-1.44, .52, .17), (-1.49, .59, .16),
    (-1.41, .63, .13), (-2.31, .29, .15), (-2.32, .55, .30), (-2.41, .40, .20),
    (-3.39, .62, .11), (-3.45, .48, .09), (-3.42, .45, .13), (-3.45, .59, .34),
    (-3.40, .53, .19),
  ],
  'web': [
    (1.17, .62, .18), (1.10, .59, .36), (3.12, .57, .36), (3.13, .41, .21),
    (3.13, .42, .24), (3.20, .58, .34), (3.24, .53, .29), (3.19, .33, .17),
    (4.98, .50, .25), (4.94, .57, .36), (4.99, .57, .28), (4.99, .64, .22),
    (4.95, .62, .16), (6.61, .33, .19), (6.72, .57, .37), (6.63, .47, .28),
    (8.40, .66, .22), (8.32, .55, .23), (8.38, .46, .22), (8.38, .60, .37),
    (7.92, .53, .17),
  ],
};

/// The player's weighing of copies timed by listening (see TimingRivals and
/// _testCopies), on [_s3e18]'s answers heard in [order] (stretch numbers):
/// the copy it would show at the end, and those ruled out.
({String? shown, Set<String> out, Set<String> held}) _replay(
    List<int> order) {
  // Named like the video first (both web), as SubtitleService.rank puts
  // them.
  const byName = ['web', 'amzn', 'dvd'];
  final evidence = <String, SubtitleTimingEvidence>{};
  final timing = <String, double>{};
  final agreedAt = <String, List<({double start, double end})>>{};
  final held = <String>{}, out = <String>{};
  for (final i in order) {
    final start = i * 120.0, end = start + 120;
    SubtitleSyncResult answer(String id) {
      final (d, s, m) = _s3e18[id]![i];
      return SubtitleSyncResult(delay: d, speed: 1, score: s, margin: m);
    }

    final timedHere = {
      for (final id in timing.keys)
        id: (answer: answer(id), timing: (delay: timing[id]!, speed: 1.0)),
    };
    for (final e in timedHere.entries) {
      if (TimingRivals.agrees(e.value.answer, e.value.timing)) {
        final at = agreedAt[e.key]!..add((start: start, end: end));
        if (TimingRivals.heldAcross(at)) held.add(e.key);
      }
    }
    for (final id in TimingRivals.outOfTime(timedHere, held)) {
      timing.remove(id);
      agreedAt.remove(id);
      evidence.remove(id);
      out.add(id);
    }
    for (final id in byName) {
      if (!timing.containsKey(id)) continue;
      // Timed: moved when two stretches agree on another timing.
      final r = answer(id);
      final ev = evidence[id]!;
      if (ev.confirms(r, start, end) && (r.delay - timing[id]!).abs() >= 0.4) {
        timing[id] = r.delay;
        agreedAt[id] = [...ev.agreed];
        held.remove(id);
        if (TimingRivals.heldAcross(ev.agreed)) held.add(id);
      }
    }
    for (final id in byName) {
      if (timing.containsKey(id)) continue;
      final ev = evidence.putIfAbsent(
          id, () => SubtitleTimingEvidence(minApart: out.contains(id) ? 600 : 0));
      final r = answer(id);
      if (!ev.confirms(r, start, end)) continue;
      timing[id] = r.delay;
      agreedAt[id] = [...ev.agreed];
      if (TimingRivals.heldAcross(ev.agreed)) held.add(id);
    }
  }
  final timed = byName.where(timing.containsKey).toList();
  final steady = timed.where(held.contains).toList();
  return (
    shown: steady.firstOrNull ?? timed.firstOrNull,
    out: out,
    held: held,
  );
}

void timingRivalsTests() {
  group('copies timed by listening, weighed against each other', () {
    SubtitleSyncResult at(double d, {double score = .3, double margin = .1}) =>
        SubtitleSyncResult(delay: d, speed: 1, score: score, margin: margin);
    const t0 = (delay: 0.0, speed: 1.0);
    const t5 = (delay: 5.0, speed: 1.0);

    test('a stretch rules out a timing only where another copy fits', () {
      // The web copy 1.6 s out, the DVD's right: the web one goes.
      expect(
          TimingRivals.outOfTime({
            'dvd': (answer: at(0.1), timing: t0),
            'web': (answer: at(6.6), timing: t5),
          }, {}),
          {'web'});
      // Neither fits here: neither goes (it may be drift, or noise).
      expect(
          TimingRivals.outOfTime({
            'dvd': (answer: at(0.9), timing: t0),
            'web': (answer: at(6.6), timing: t5),
          }, {}),
          isEmpty);
      // Only a little out (the DVD copy moves within 0.9 s at ad breaks).
      expect(
          TimingRivals.outOfTime({
            'dvd': (answer: at(0.6), timing: t0),
            'web': (answer: at(5.1), timing: t5),
          }, {}),
          isEmpty);
      // A weak answer rules nothing out; nor one held across the video.
      final weak = {
        'dvd': (answer: at(0.1), timing: t0),
        'web': (answer: at(8, score: .13, margin: .04), timing: t5),
      };
      expect(TimingRivals.outOfTime(weak, {}), isEmpty);
      expect(
          TimingRivals.outOfTime({
            'dvd': (answer: at(0.1), timing: t0),
            'web': (answer: at(8), timing: t5),
          }, {'web'}),
          isEmpty);
    });

    test('a timing holds once it fits at places ten minutes apart', () {
      expect(
          TimingRivals.heldAcross([
            (start: 960, end: 1080),
            (start: 1080, end: 1200),
          ]),
          isFalse);
      expect(
          TimingRivals.heldAcross([
            (start: 960, end: 1080),
            (start: 1920, end: 2040),
          ]),
          isTrue);
    });

    test('a confirmation tells which stretches agreed (not a seed)', () {
      final evidence = SubtitleTimingEvidence()..seed(2, 1);
      expect(evidence.confirms(at(2.1), 300, 420), isTrue);
      expect(evidence.agreed, [(start: 300.0, end: 420.0)]);
      final two = SubtitleTimingEvidence();
      expect(two.confirms(at(2.1), 300, 420), isFalse);
      expect(two.confirms(at(2.0), 600, 720), isTrue);
      expect(two.agreed.length, 2);
    });

    test('The Mentalist S3E18: the DVD copy wins, the web ones go', () {
      // Watched from minute 16 (as on the laptop: every copy confirmed by
      // 16–20, the web one +5 s shown first), then on.
      final mid = _replay([for (var i = 8; i < 21; i++) i]);
      expect(mid.shown, 'dvd');
      expect(mid.out, containsAll(['web', 'amzn']));
      expect(mid.held, contains('dvd'));
      // From the start.
      final start = _replay([for (var i = 0; i < 21; i++) i]);
      expect(start.shown, 'dvd');
      expect(start.out, contains('web'));
      expect(start.out, isNot(contains('dvd')));
    });
  });
}
