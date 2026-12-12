import 'subtitle_retime.dart';
import 'subtitle_sync.dart';

/// One stretch of the video heard, and the timing it gave a subtitle: shown
/// at `t * speed + delay` there.
typedef HeardTiming = ({double start, double end, double delay, double speed});

/// A subtitle in slices: off by one amount up to a point in the film, by
/// another after it (a different cut, ad breaks in one copy and not the
/// other). Each slice's delay was confirmed by two separate stretches.
class SubtitleSlices {
  final double speed;

  /// Each slice's delay, in order along the film.
  final List<double> delays;

  /// Where each slice after the first begins, in the subtitle's own time
  /// at [speed] (its line times × speed): each at the longest pause
  /// between lines where the jump can be.
  final List<double> cuts;

  const SubtitleSlices(this.speed, this.delays, this.cuts);

  /// Rebuilt from [TimingMap] points ([map]'s, as kept): a cut midway
  /// between two neighbouring points of different delays.
  factory SubtitleSlices.fromPoints(
      double speed, List<({double at, double delay})> points) {
    final sorted = [...points]..sort((a, b) => a.at.compareTo(b.at));
    final delays = <double>[];
    final cuts = <double>[];
    for (var i = 0; i < sorted.length; i++) {
      if (delays.isEmpty) {
        delays.add(sorted[i].delay);
      } else if ((sorted[i].delay - delays.last).abs() > 0.001) {
        cuts.add((sorted[i - 1].at + sorted[i].at) / 2);
        delays.add(sorted[i].delay);
      }
    }
    return SubtitleSlices(speed, delays, cuts);
  }

  /// The timing as SubtitleRetime takes it: a point just either side of
  /// each cut, so the delay changes exactly there (TimingMap goes by the
  /// nearest point).
  TimingMap get map => TimingMap(speed, [
        for (var k = 0; k < delays.length; k++) ...[
          if (k > 0) (at: cuts[k - 1] + 0.001, delay: delays[k]),
          if (k < cuts.length) (at: cuts[k] - 0.001, delay: delays[k]),
        ],
      ]);

  /// The delay of the slice the video is in at [videoTime] seconds.
  double delayAt(double videoTime) {
    for (var k = 0; k < delays.length; k++) {
      final u = videoTime - delays[k];
      final from = k == 0 ? double.negativeInfinity : cuts[k - 1];
      final to = k == cuts.length ? double.infinity : cuts[k];
      if (u >= from && u < to) return delays[k];
    }
    // In the gap a jump leaves (an ad break): the next slice's.
    for (var k = 0; k < cuts.length; k++) {
      if (videoTime - delays[k + 1] < cuts[k]) return delays[k + 1];
    }
    return delays.last;
  }

  /// The same slices, to within [tolerance] seconds.
  bool sameAs(SubtitleSlices other, {double tolerance = 0.2}) {
    if ((speed - other.speed).abs() > 0.001 ||
        delays.length != other.delays.length) {
      return false;
    }
    for (var k = 0; k < delays.length; k++) {
      if ((delays[k] - other.delays[k]).abs() > tolerance) return false;
    }
    for (var k = 0; k < cuts.length; k++) {
      if ((cuts[k] - other.cuts[k]).abs() > 1) return false;
    }
    return true;
  }

  @override
  String toString() => [
        for (var k = 0; k < delays.length; k++)
          '${k == 0 ? 'from the start' : 'from ${(cuts[k - 1] / 60).toStringAsFixed(1)} min'}'
              ' ${delays[k] >= 0 ? '+' : ''}${delays[k].toStringAsFixed(2)} s',
      ].join(', ');
}

/// Subtitles off by different amounts in different parts of the film: the
/// stretches heard, in order along it, fall into runs that agree among
/// themselves (within [agree]); runs confirmed by two separate stretches,
/// at different delays, are slices, the jump between two at the longest
/// pause between lines where it can be. One stretch alone (noise, or a
/// stretch that straddles a jump) never makes a slice.
abstract final class SubtitleSlicing {
  /// Two answers within this many seconds are the same timing.
  static const double agree = 0.4;

  /// The slices [heard] shows, by [cues] (the subtitle's lines, its own
  /// times), or null when there's one timing (or no clear one).
  static SubtitleSlices? plan(
      List<HeardTiming> heard, List<SubtitleCue> cues) {
    if (heard.length < 4) return null;
    final speed = heard.last.speed;
    final same = [
      for (final h in heard)
        if ((h.speed - speed).abs() < 0.001) h,
    ]..sort((a, b) => a.start.compareTo(b.start));

    // Runs along the film, each agreeing with itself.
    final runs = <List<HeardTiming>>[];
    for (final h in same) {
      if (runs.isNotEmpty && (h.delay - _middle(runs.last)).abs() <= agree) {
        runs.last.add(h);
      } else {
        runs.add([h]);
      }
    }
    // Only those two separate stretches confirm; neighbours that agree
    // (with a lone stretch between them dropped) are one.
    final kept = <List<HeardTiming>>[];
    for (final run in runs.where(_confirmed)) {
      if (kept.isNotEmpty &&
          (_middle(run) - _middle(kept.last)).abs() <= agree) {
        kept.last.addAll(run);
      } else {
        kept.add([...run]);
      }
    }
    if (kept.length < 2) return null;

    final delays = [
      for (final run in kept) (_middle(run) * 100).round() / 100,
    ];
    final lines = [...cues]..sort((a, b) => a.start.compareTo(b.start));
    final cuts = <double>[];
    for (var k = 0; k + 1 < kept.length; k++) {
      // The jump comes after the last line heard at the first delay and
      // before the first heard at the next, in the subtitle's own time.
      final before = kept[k].map((h) => h.end).reduce((a, b) => a > b ? a : b);
      final after =
          kept[k + 1].map((h) => h.start).reduce((a, b) => a < b ? a : b);
      final lo = before - delays[k];
      final hi = after - delays[k + 1];
      if (hi <= lo) return null; // They overlap: not a clean jump.
      final cut = _longestPause(lines, speed, lo, hi) ?? (lo + hi) / 2;
      if (cuts.isNotEmpty && cut <= cuts.last) return null;
      cuts.add(cut);
    }
    return SubtitleSlices(speed, delays, cuts);
  }

  /// When the latest stretch heard disagrees with the one before it and
  /// nothing has agreed with it yet: its middle, so the next stretch is
  /// heard near it (two neighbours agreeing tell a jump from a stray
  /// answer). Null otherwise.
  static double? listenNear(List<HeardTiming> heard) {
    if (heard.length < 2) return null;
    final last = heard.last;
    final before = heard[heard.length - 2];
    if ((last.delay - before.delay).abs() <= agree) return null;
    final agreed = heard.take(heard.length - 1).any((h) =>
        (h.delay - last.delay).abs() <= agree &&
        (h.speed - last.speed).abs() < 0.001);
    if (agreed) return null;
    return (last.start + last.end) / 2;
  }

  /// The middle of the longest pause between [lines] (times × [speed])
  /// that falls between [lo] and [hi], counting only its part in there.
  static double? _longestPause(
      List<SubtitleCue> lines, double speed, double lo, double hi) {
    double? best;
    var longest = 0.0;
    for (var i = 0; i + 1 < lines.length; i++) {
      final from = (lines[i].end * speed).clamp(lo, hi);
      final to = (lines[i + 1].start * speed).clamp(lo, hi);
      if (to - from > longest) {
        longest = to - from;
        best = (from + to) / 2;
      }
    }
    return best;
  }

  static bool _confirmed(List<HeardTiming> run) {
    for (var i = 0; i < run.length; i++) {
      for (var j = i + 1; j < run.length; j++) {
        if (run[i].end <= run[j].start || run[j].end <= run[i].start) {
          return true;
        }
      }
    }
    return false;
  }

  static double _middle(List<HeardTiming> run) {
    final d = run.map((h) => h.delay).toList()..sort();
    return d[d.length ~/ 2];
  }
}
