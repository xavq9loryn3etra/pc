import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/services/skip_segments_service.dart';

// Breaking Bad S1E2 as IntroDB.app has it: intro 314.5–331 s, credits
// 2843–2901 s, measured on a copy 2901 s long.
const _reference = Duration(seconds: 2901);
const _intro = SkipSegment(
  type: SkipSegmentType.intro,
  start: Duration(milliseconds: 314500),
  end: Duration(seconds: 331),
  source: 'introdb',
  referenceLength: _reference,
);
const _credits = SkipSegment(
  type: SkipSegmentType.credits,
  start: Duration(seconds: 2843),
  end: Duration(seconds: 2901),
  source: 'introdb',
  referenceLength: _reference,
);

void main() {
  final service = SkipSegmentsService();

  test('a copy the same length (within a few seconds) is left alone', () {
    final out = service.alignToFile(
        [_intro, _credits], const Duration(seconds: 2903));
    expect(out[0].start, _intro.start);
    expect(out[1].start, _credits.start);
  });

  test('a 25 fps copy (~4% shorter) has every time scaled', () {
    final file = Duration(
        milliseconds: (_reference.inMilliseconds * 23.976 / 25).round());
    final out = service.alignToFile([_intro, _credits], file);
    expect(out[0].start.inMilliseconds / 1000, closeTo(301.6, 0.5));
    expect(out[1].start.inMilliseconds / 1000, closeTo(2726.6, 0.5));
  });

  test('a longer copy keeps credits their distance from the end', () {
    // 40 s longer (say, a recap the measured copy didn't have).
    final out = service.alignToFile(
        [_intro, _credits], const Duration(seconds: 2941));
    expect(out[0].start, _intro.start); // The intro: from the start.
    expect(out[1].start, const Duration(seconds: 2883));
    expect(out[1].end, const Duration(seconds: 2941)); // The file's end.
  });

  test('parts past the end of a shorter file are dropped', () {
    final out = service.alignToFile([
      const SkipSegment(
        type: SkipSegmentType.credits,
        start: Duration(seconds: 2843),
        source: 'theintrodb',
      ),
    ], const Duration(seconds: 1300));
    expect(out, isEmpty);
  });

  test('the service measured on a copy like the file wins (Ghosts S1E5)', () {
    const theIntroDb = SkipSegment(
      type: SkipSegmentType.credits,
      start: Duration(seconds: 1111),
      source: 'theintrodb',
    );
    const introDb = SkipSegment(
      type: SkipSegmentType.credits,
      start: Duration(seconds: 1249),
      end: Duration(seconds: 1306),
      source: 'introdb',
      referenceLength: Duration(seconds: 1306),
    );
    // A 21:47 file, as IntroDB.app's copy: its credits.
    var out = service.alignToFile(
        [theIntroDb, introDb], const Duration(seconds: 1307));
    expect(out.single.start, const Duration(seconds: 1249));
    // A copy 24 s longer: IntroDB.app's credits, kept their distance from
    // the end — still later than TheIntroDB's, which would cut into the
    // story.
    out = service.alignToFile(
        [theIntroDb, introDb], const Duration(seconds: 1330));
    expect(out.single.source, 'introdb');
    expect(out.single.start, const Duration(seconds: 1273));
    // TheIntroDB's later than IntroDB.app's (moved to a shorter copy): it.
    out = service.alignToFile(
        [theIntroDb, introDb], const Duration(seconds: 1150));
    expect(out.single.source, 'theintrodb');
  });

  test('chapter names: story scenes are not taken for skippable parts', () {
    String chapters(List<String> titles) => '[${[
          for (var i = 0; i < titles.length; i++)
            '{"title":"${titles[i]}","time":${i * 600}}'
        ].join(',')}]';
    final out = service.parseMpvChapterList(
      chapters(['Prologue', 'Opening Scene', 'Epilogue', 'The Ending',
          'Intro', 'End Credits']),
      totalDuration: const Duration(seconds: 3600),
    );
    // "Intro" at 40 min of 60 is too late to be one; "End Credits" fits.
    expect(out.map((s) => s.type), [SkipSegmentType.credits]);
  });

  test('one episode\'s credits are not taken for a double copy\'s '
      '(The Mentalist S3E23)', () {
    // Both services' answers: the intro agrees, the credits don't.
    // TheIntroDB's are from the 43-minute episode, IntroDB.app's from
    // the 85:02 copy with part 2 after part 1.
    const theIntroDb = [
      SkipSegment(
        type: SkipSegmentType.intro,
        start: Duration(seconds: 312),
        end: Duration(seconds: 320),
        source: 'theintrodb',
      ),
      SkipSegment(
        type: SkipSegmentType.credits,
        start: Duration(milliseconds: 2495098),
        source: 'theintrodb',
      ),
    ];
    const copy = Duration(seconds: 5102);
    const introDb = [
      SkipSegment(
        type: SkipSegmentType.intro,
        start: Duration(seconds: 312),
        end: Duration(seconds: 320),
        source: 'introdb',
        referenceLength: copy,
      ),
      SkipSegment(
        type: SkipSegmentType.credits,
        start: Duration(seconds: 5073),
        end: Duration(seconds: 5102),
        source: 'introdb',
        referenceLength: copy,
      ),
    ];
    final both = SkipSegmentsService.combine(theIntroDb, introDb);
    // The intros agree: TheIntroDB's intro is from a copy that starts
    // alike; its credits are not known to be from this copy's length.
    expect(both[0].referenceLength, copy);
    expect(both[1].referenceLength, isNull);
    var out = service.alignToFile(both, const Duration(seconds: 5102));
    final credits = out.singleWhere((s) => s.type == SkipSegmentType.credits);
    expect(credits.start, const Duration(seconds: 5073));
    // IntroDB.app not answering: TheIntroDB's credits halfway through the
    // file are not credits.
    out = service.alignToFile(theIntroDb, const Duration(seconds: 5102));
    expect(out.map((s) => s.type), [SkipSegmentType.intro]);
    // On the 43-minute episode they are.
    out = service.alignToFile(theIntroDb, const Duration(seconds: 2560));
    expect(out.last.start, const Duration(milliseconds: 2495098));
  });

  test('credits that agree: the whole copy is the same length', () {
    const theIntroDb = [
      SkipSegment(
        type: SkipSegmentType.recap,
        start: Duration.zero,
        end: Duration(seconds: 40),
        source: 'theintrodb',
      ),
      SkipSegment(
        type: SkipSegmentType.credits,
        start: Duration(seconds: 2844),
        source: 'theintrodb',
      ),
    ];
    final both = SkipSegmentsService.combine(theIntroDb, [_intro, _credits]);
    expect(both.take(2).map((s) => s.referenceLength), [_reference, _reference]);
    expect(SkipSegmentsService.combine(theIntroDb, null), theIntroDb);
  });
}
