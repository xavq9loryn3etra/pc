import 'package:flutter_client/services/saved_movies_service.dart';
import 'package:flutter_client/services/subtitle_retime.dart';
import 'package:flutter_client/services/subtitle_slicing.dart';
import 'package:flutter_client/services/subtitle_sync.dart';
import 'package:flutter_client/services/subtitle_timing_store.dart';
import 'package:flutter_client/services/sync/sync_ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One stretch heard: [start]–[end] s of the video, timing [delay].
HeardTiming heard(double start, double end, double delay,
        [double speed = 1.0]) =>
    (start: start, end: end, delay: delay, speed: speed);

/// A line every 4 s (3 s long) from 0 to [until], with longer pauses
/// where [pauses] says (start → length), in the subtitle's own time.
List<SubtitleCue> lines(double until, Map<double, double> pauses) {
  final out = <SubtitleCue>[];
  var t = 0.0;
  while (t < until) {
    out.add(SubtitleCue(t, t + 3));
    t += 4;
    for (final p in pauses.entries) {
      if (t > p.key && t <= p.key + 4) t = p.key + p.value;
    }
  }
  return out;
}

SubtitleSyncResult answer(double delay, {double score = 0.3}) =>
    SubtitleSyncResult(delay: delay, speed: 1, score: score, margin: 0.1);

void main() {
  group('SubtitleSlicing.plan', () {
    // Pauses (subtitle time): 10 s at 400, 6 s at 500.
    final cues = lines(1500, {400: 10, 500: 6});

    test('two slices, the jump at the longest pause between them', () {
      final slices = SubtitleSlicing.plan([
        heard(0, 120, 5),
        heard(130, 250, 5.2),
        heard(600, 720, 25),
        heard(730, 850, 25.1),
      ], cues);
      expect(slices, isNotNull);
      expect(slices!.delays, hasLength(2));
      expect(slices.delays[0], closeTo(5.1, 0.11));
      expect(slices.delays[1], closeTo(25.05, 0.06));
      // Between 245 (250 − 5.1) and 575 (600 − 25): pauses at 400 (10 s)
      // and 500 (6 s); the longer one wins.
      expect(slices.cuts.single, closeTo(405, 2));
      final map = slices.map;
      expect(map.delayAt(300), closeTo(5.1, 0.11));
      expect(map.delayAt(450), closeTo(25.05, 0.06));
      // A line's new time, either side of the jump.
      expect(map.map(300), closeTo(305.1, 0.11));
      expect(map.map(450), closeTo(475.05, 0.06));
      // The video's time → the slice playing there.
      expect(slices.delayAt(100), closeTo(5.1, 0.11));
      expect(slices.delayAt(800), closeTo(25.05, 0.06));
    });

    test('several jumps (ad breaks): a slice each', () {
      final cues = lines(3000, {400: 12, 1000: 9, 1050: 5});
      final slices = SubtitleSlicing.plan([
        heard(0, 120, 2),
        heard(200, 320, 2.1),
        heard(700, 820, 32),
        heard(830, 950, 31.9),
        heard(1300, 1420, 62),
        heard(1500, 1620, 62.2),
      ], cues);
      expect(slices, isNotNull);
      expect(slices!.delays, hasLength(3));
      expect(slices.delays[0], closeTo(2.05, 0.06));
      expect(slices.delays[1], closeTo(32, 0.11));
      expect(slices.delays[2], closeTo(62.1, 0.11));
      expect(slices.cuts, hasLength(2));
      expect(slices.cuts[0], closeTo(406, 2)); // The 12 s pause at 400.
      expect(slices.cuts[1], closeTo(1004.5, 2)); // 9 s at 1000, not 5.
    });

    test('heard out of order along the film: still slices', () {
      final slices = SubtitleSlicing.plan([
        heard(600, 720, 25),
        heard(0, 120, 5),
        heard(730, 850, 25.1),
        heard(130, 250, 5.2),
      ], cues);
      expect(slices?.delays, hasLength(2));
    });

    test('one stray answer is not a jump', () {
      // The stray one between stretches that agree: one timing.
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(130, 250, 5.1),
            heard(300, 420, 47),
            heard(600, 720, 5.2),
            heard(730, 850, 5),
          ], cues),
          isNull);
      // A second timing heard once only: not confirmed.
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(130, 250, 5.1),
            heard(300, 420, 5.2),
            heard(600, 720, 25),
          ], cues),
          isNull);
      // The same stretch heard twice isn't two.
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(130, 250, 5.1),
            heard(600, 720, 25),
            heard(600, 720, 25),
          ], cues),
          isNull);
    });

    test('noise either way along the film is not slices', () {
      // 5, 25, 5, 25 in turn: neither holds for a stretch of the film.
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(130, 250, 25),
            heard(300, 420, 5),
            heard(430, 550, 25),
          ], cues),
          isNull);
    });

    test('slices whose stretches overlap where the jump would be: none', () {
      // The first ends at 400 − 5 in its own time, the second starts at
      // 405 − 25: no room for a jump.
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(280, 400, 5),
            heard(405, 525, 25),
            heard(600, 720, 25),
          ], cues),
          isNull);
    });

    test('one timing all along: none', () {
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5),
            heard(130, 250, 5.1),
            heard(600, 720, 5.3),
            heard(730, 850, 5.2),
          ], cues),
          isNull);
    });

    test('another speed than the latest is left out', () {
      expect(
          SubtitleSlicing.plan([
            heard(0, 120, 5, 1.04),
            heard(130, 250, 5, 1.04),
            heard(600, 720, 25),
            heard(730, 850, 25),
          ], cues),
          isNull);
    });
  });

  group('SubtitleSlicing.listenNear', () {
    test('after a disagreement: near the latest', () {
      expect(
          SubtitleSlicing.listenNear([heard(0, 120, 5), heard(600, 720, 25)]),
          660);
    });

    test('nothing to settle: null', () {
      expect(SubtitleSlicing.listenNear([heard(0, 120, 5)]), isNull);
      expect(
          SubtitleSlicing.listenNear([heard(0, 120, 5), heard(600, 720, 5.2)]),
          isNull);
      // Agreed with already, earlier.
      expect(
          SubtitleSlicing.listenNear([
            heard(600, 720, 25),
            heard(0, 120, 5),
            heard(730, 850, 25),
          ]),
          isNull);
    });
  });

  group('SubtitleTimingEvidence', () {
    final cues = lines(1500, {400: 10});

    test('slices from what it heard, and where to listen next', () {
      final evidence = SubtitleTimingEvidence();
      expect(evidence.confirms(answer(5), 0, 120), isFalse);
      expect(evidence.confirms(answer(5.1), 130, 250), isTrue);
      expect(evidence.slices(cues), isNull);
      expect(evidence.confirms(answer(25), 600, 720), isFalse);
      expect(evidence.listenNear, 660);
      expect(evidence.confirms(answer(25.1), 730, 850), isTrue);
      expect(evidence.listenNear, isNull);
      final slices = evidence.slices(cues);
      expect(slices?.delays, hasLength(2));
      expect(slices!.cuts.single, closeTo(405, 2));
    });

    test('unclear answers are not counted', () {
      final evidence = SubtitleTimingEvidence();
      evidence.confirms(answer(5), 0, 120);
      evidence.confirms(answer(5.1), 130, 250);
      evidence.confirms(answer(25, score: 0.05), 600, 720);
      evidence.confirms(answer(25, score: 0.05), 730, 850);
      expect(evidence.slices(cues), isNull);
      expect(evidence.listenNear, isNull);
    });
  });

  group('SubtitleSlices', () {
    test('rebuilt from its points as kept', () {
      const slices = SubtitleSlices(1.0, [2, 32, 62], [406, 1004.5]);
      final again = SubtitleSlices.fromPoints(1.0, slices.map.points);
      expect(again.delays, [2, 32, 62]);
      expect(again.cuts[0], closeTo(406, 0.01));
      expect(again.cuts[1], closeTo(1004.5, 0.01));
      expect(again.sameAs(slices), isTrue);
      expect(
          const SubtitleSlices(1.0, [2, 33], [406]).sameAs(
              const SubtitleSlices(1.0, [2, 32], [406])),
          isFalse);
    });

    test('in the gap a jump leaves: the next slice', () {
      const slices = SubtitleSlices(1.0, [5, 25], [405]);
      expect(slices.delayAt(400), 5); // 395 of its own: before the cut.
      expect(slices.delayAt(420), 25); // In the gap (410–430).
      expect(slices.delayAt(440), 25);
    });

    test('a retimed file follows each slice', () {
      const slices = SubtitleSlices(1.0, [5, 25], [405]);
      const srt = '1\n00:05:00,000 --> 00:05:02,000\nBefore\n\n'
          '2\n00:07:30,000 --> 00:07:32,000\nAfter\n';
      final out = SubtitleRetime.retime(srt, slices.map);
      expect(out, contains('00:05:05,000 --> 00:05:07,000'));
      expect(out, contains('00:07:55,000 --> 00:07:57,000'));
    });
  });

  group('bestStretch near', () {
    final cues = lines(1500, {});

    test('the most talking, or the nearest with enough of it', () {
      final available = [(start: 0.0, end: 1500.0)];
      final best = SubtitleSync.bestStretch(
          cues: cues, available: available, length: 120);
      final near = SubtitleSync.bestStretch(
          cues: cues,
          available: available,
          length: 120,
          heard: [(start: 600.0, end: 720.0)],
          near: 660);
      expect(best, isNotNull);
      expect(near, isNotNull);
      // Next to what was heard, not on it.
      final middle = (near!.start + near.end) / 2;
      expect((middle - 660).abs(), lessThanOrEqualTo(140));
      expect(near.end <= 600 || near.start >= 720, isTrue);
    });
  });

  group('kept and synced in slices', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      SyncLedger().reset();
      SubtitleTimingStore().reset();
      await SavedMoviesService().init();
    });

    const key = 'abcdef0123456789abcdef0123456789abcdef01_9';

    test('its pieces kept beside the one delay', () async {
      final store = SubtitleTimingStore();
      const slices = SubtitleSlices(1.0, [5, 25], [405]);
      await store.remember(key, (delay: 25, speed: 1),
          pieces: slices.map.points);
      expect(store.kept(key), (delay: 25.0, speed: 1.0));
      final pieces = store.piecesOf(key)!;
      expect(SubtitleSlices.fromPoints(1, pieces).sameAs(slices), isTrue);
      // One delay again: the pieces go.
      await store.remember(key, (delay: 25, speed: 1));
      expect(store.piecesOf(key), isNull);
    });

    test('the same slices again change nothing; others do', () async {
      final store = SubtitleTimingStore();
      const a = SubtitleSlices(1.0, [5, 25], [405]);
      await store.remember(key, (delay: 5, speed: 1), pieces: a.map.points);
      final at = SyncLedger().changedAt(SubtitleTimingStore.section, key);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await store.remember(key, (delay: 5, speed: 1), pieces: a.map.points);
      expect(SyncLedger().changedAt(SubtitleTimingStore.section, key), at);
      const b = SubtitleSlices(1.0, [5, 30], [405]);
      await store.remember(key, (delay: 5, speed: 1), pieces: b.map.points);
      expect(store.piecesOf(key)!.last.delay, 30);
    });

    test('through the sync, and from an older version without them',
        () async {
      final store = SubtitleTimingStore();
      const slices = SubtitleSlices(1.0, [5, 25], [405]);
      await store.remember(key, (delay: 5, speed: 1),
          pieces: slices.map.points);
      final out = await store.exportForSync();
      expect((out[key]!['v'] as Map)['p'], isNotNull);
      // Another device: the same, pieces and all.
      store.reset();
      SharedPreferences.setMockInitialValues({});
      await store.replaceFromSync(out);
      expect(store.kept(key), (delay: 5.0, speed: 1.0));
      expect(SubtitleSlices.fromPoints(1, store.piecesOf(key)!).sameAs(slices),
          isTrue);
      // An older version's: one delay, no pieces.
      await store.replaceFromSync({
        key: {
          't': 1,
          'v': {'d': 7.5, 's': 1.0},
        },
      });
      expect(store.kept(key), (delay: 7.5, speed: 1.0));
      expect(store.piecesOf(key), isNull);
      // Pieces that make no sense are left out, the delay kept.
      await store.replaceFromSync({
        key: {
          't': 2,
          'v': {
            'd': 7.5,
            's': 1.0,
            'p': ['x', 3],
          },
        },
      });
      expect(store.kept(key), (delay: 7.5, speed: 1.0));
      expect(store.piecesOf(key), isNull);
    });
  });
}
