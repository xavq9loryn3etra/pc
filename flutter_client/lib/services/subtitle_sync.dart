import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';

import 'subtitle_slicing.dart';

/// One subtitle's time on screen, in the subtitle file's own seconds.
class SubtitleCue {
  final double start;
  final double end;

  /// Its words, as written (tags and all): for matching it against the
  /// video's own subtitles (SubtitleLineMatch). Empty where not kept.
  final String text;

  const SubtitleCue(this.start, this.end, [this.text = '']);

  @override
  String toString() => 'SubtitleCue($start–$end)';
}

/// What [SubtitleSync.align] found: the subtitle timing (mpv's sub-delay
/// and sub-speed — a subtitle at `t` in its file shows at
/// `t * speed + delay`) that best lines the subtitles up with the talking.
class SubtitleSyncResult {
  final double delay;
  final double speed;

  /// How well the talking and the subtitles line up there (-1 to 1).
  final double score;

  /// How much better that is than the best timing seconds away from it:
  /// small when the sound gave no clear answer (music, little talking).
  final double margin;

  /// Clear enough to go by (see [SubtitleSync.find]).
  final bool sure;

  const SubtitleSyncResult({
    required this.delay,
    required this.speed,
    required this.score,
    required this.margin,
    this.sure = false,
  });

  SubtitleSyncResult _withSure(bool sure) => SubtitleSyncResult(
      delay: delay, speed: speed, score: score, margin: margin, sure: sure);

  @override
  String toString() => 'delay ${delay.toStringAsFixed(2)} s, speed '
      '${speed.toStringAsFixed(4)}, score ${score.toStringAsFixed(3)}, '
      'margin ${margin.toStringAsFixed(3)}${sure ? '' : ', not sure'}';
}

/// What listening has found for one subtitle file on one video copy: a
/// timing is confirmed when two separate stretches of the video agree on
/// it (within 0.4 s, at the same speed) — sure or not on their own. Two
/// stretches agreeing by chance is unlikely; one stretch alone can be
/// confidently wrong (Ghosts S1E7's opening: 30 s out).
class SubtitleTimingEvidence {
  /// [minApart]: how far apart, in seconds of the video, the two agreeing
  /// stretches must be (see [SubtitleTimingEvidence.minApart]).
  SubtitleTimingEvidence({this.minApart = 0});

  /// How far apart the two agreeing stretches must be: 0 for most copies;
  /// more for one made from a TV broadcast for a video that isn't (or the
  /// reverse), whose timing can change at each ad break. The Mentalist
  /// S3E8 (12 Dec 2026): a broadcast copy was 2 s late from minute 4 to 9
  /// and right after; two stretches in those minutes agreed on 2 s, and it
  /// was shown 2 s late for the rest of the episode.
  final double minApart;

  /// The least a stretch's answer needs to count at all: a clear peak, not
  /// noise. Street Fighter on the S10 (23 Nov 2026): the right copy's
  /// answers had margins of 0.06–0.07; a copy that fits nowhere agreed with
  /// itself by chance at 0.033 and 0.019 (a fight scene) and was switched
  /// to — lower than 0.03 lets such chance agreements through.
  static const double minScore = 0.12;
  static const double minMargin = 0.03;

  /// How many answers are kept: the latest (more, and chance agreements
  /// between stray ones grow likelier).
  static const int _kept = 6;

  final _samples = <({double start, double end, SubtitleSyncResult result})>[];

  /// Every answer that counted, kept through confirmations (the latest
  /// [_historyKept]): what [slices] goes by.
  final _history = <HeardTiming>[];
  static const int _historyKept = 24;

  /// How many stretches have given an answer that counts.
  int get heard => _samples.length;

  /// The stretches that agreed at the latest confirmation (see
  /// [confirms]): where the timing is known to hold (see TimingRivals).
  List<({double start, double end})> get agreed => _agreed;
  List<({double start, double end})> _agreed = const [];

  /// A timing known from elsewhere — the series' previous episode, with
  /// the same video and subtitle releases (Attack on Titan S2E5 and E6:
  /// both +50 s): it counts as one stretch, so one listen agreeing confirms
  /// it.
  void seed(double delay, double speed) => _samples.add((
        start: -1e9,
        end: -1e9 + 1,
        result: SubtitleSyncResult(
            delay: delay, speed: speed, score: 1, margin: 1),
      ));

  /// Records [result], heard from [start] to [end] seconds of the video;
  /// true when another, separate stretch already agreed.
  bool confirms(SubtitleSyncResult result, double start, double end) {
    if (result.score < minScore || result.margin < minMargin) return false;
    _history.add((
      start: start,
      end: end,
      delay: result.delay,
      speed: result.speed,
    ));
    if (_history.length > _historyKept) _history.removeAt(0);
    final match = _samples
        .where((sample) =>
            (start - sample.end >= minApart || sample.start - end >= minApart) &&
            (sample.result.delay - result.delay).abs() <= 0.4 &&
            (sample.result.speed - result.speed).abs() < 0.001)
        .firstOrNull;
    final agreed = match != null;
    if (agreed) {
      _agreed = [
        (start: start, end: end),
        // (Not a seed: no stretch of this video.)
        if (match.start > -1e8) (start: match.start, end: match.end),
      ];
      _samples.clear();
    } else {
      _samples.add((start: start, end: end, result: result));
      if (_samples.length > _kept) _samples.removeAt(0);
    }
    return agreed;
  }

  /// The subtitle in slices, when the stretches heard show it off by
  /// different amounts in different parts of the film, each confirmed by
  /// two stretches (see SubtitleSlicing.plan); null when it's one timing.
  /// [cues]: the subtitle's lines, for where to cut.
  SubtitleSlices? slices(List<SubtitleCue> cues) =>
      SubtitleSlicing.plan(_history, cues);

  /// Where to listen next to settle a disagreement (see
  /// SubtitleSlicing.listenNear), or null.
  double? get listenNear => SubtitleSlicing.listenNear(_history);
}

/// Several copies of a language timed by listening: which to believe.
/// Two stretches close together can agree on a timing that's right only
/// there. The Mentalist S3E18 on the owner's laptop (21 Dec 2026): its
/// video (named a web copy) had the DVD's cut; the DVD subtitles fitted to
/// within 0.9 s all through, the web ones were +1 s at the start, +5 s
/// in the middle and +8 s near the end (other pauses at the ad breaks).
/// Two stretches 16–24 minutes in timed them all at once, and a web copy
/// was shown (named like the video, it came first): seconds out for most
/// of the episode. At any one stretch both fitted equally well; what told
/// them apart was a timing that holds at places far apart.
abstract final class TimingRivals {
  /// An answer within this of a copy's timing agrees with it (as two
  /// stretches agree: SubtitleTimingEvidence).
  static const double agreeWithin = 0.4;

  /// An answer this far or more from a copy's timing, where another
  /// copy's fits, rules that copy's timing out. (The DVD copy above moved
  /// within 0.9 s at the ad breaks but never this far from where another
  /// fitted; the web ones were 1.6–3.8 s out there.)
  static const double outBy = 0.75;

  /// How far apart (seconds of the video) two agreeing stretches must be
  /// for a timing to hold across the video: ten minutes.
  static const double heldApart = 600;

  /// Clear enough to count at all (as for confirming).
  static bool clear(SubtitleSyncResult r) =>
      r.score >= SubtitleTimingEvidence.minScore &&
      r.margin >= SubtitleTimingEvidence.minMargin;

  /// Whether [r] (one stretch's answer) agrees with the timing [t].
  static bool agrees(SubtitleSyncResult r, ({double delay, double speed}) t) =>
      clear(r) &&
      (r.speed - t.speed).abs() < 0.001 &&
      (r.delay - t.delay).abs() <= agreeWithin;

  /// Of the copies timed by listening, answered on one stretch ([answers]:
  /// id → its answer and its timing there), those whose timing that
  /// stretch rules out: a strong answer [outBy] or more from it while
  /// another copy's answer fits its own. Never one in [held].
  static Set<String> outOfTime(
    Map<String, ({SubtitleSyncResult answer, ({double delay, double speed}) timing})>
        answers,
    Set<String> held,
  ) {
    final fitting = {
      for (final e in answers.entries)
        if (agrees(e.value.answer, e.value.timing)) e.key,
    };
    return {
      for (final e in answers.entries)
        if (!held.contains(e.key) &&
            !fitting.contains(e.key) &&
            fitting.any((f) => f != e.key) &&
            e.value.answer.score >= 0.15 &&
            e.value.answer.margin >= 0.05 &&
            ((e.value.answer.speed - e.value.timing.speed).abs() >= 0.001 ||
                (e.value.answer.delay - e.value.timing.delay).abs() >= outBy))
          e.key,
    };
  }

  /// Whether stretches that agreed with a timing ([agreed]) show it holds
  /// across the video: two of them [heldApart] or more apart.
  static bool heldAcross(List<({double start, double end})> agreed) {
    for (final a in agreed) {
      for (final b in agreed) {
        if (a.start - b.end >= heldApart) return true;
      }
    }
    return false;
  }
}

/// Lines subtitles up with a video's sound, in any language: not by what's
/// said, but by when — the moments people talk against the moments
/// subtitles are on screen (as ffsubsync and alass do).
abstract final class SubtitleSync {
  /// The sound [speechScores] takes: 16 kHz, mono, 16-bit (see
  /// [decodeSound]).
  static const int sampleRate = 16000;

  /// The least sound [find] is sure from.
  static const Duration minSure = Duration(seconds: 150);

  /// [speechScores]' step: 10 ms.
  static const double frameSeconds = 0.01;
  static const int _frameSamples = 160;

  /// The frame rate changes a subtitle may have been made for (European TV
  /// copies run 25 frames a second, film 23.976): the speeds tried.
  static const List<double> speeds = [1.0, 25 / 23.976, 23.976 / 25];

  /// The timing that lines [cues] up with [pcm] — the sound from
  /// [windowStart] seconds into the video, best several minutes of it (see
  /// [decodeSound]) — and whether it's sure: [minSure] of sound or more,
  /// clear, and found again by one half of it on its own. (Tried on Tears
  /// of Steel, its subtitles moved by known amounts: right to 0.1 s
  /// wherever there's talking; in its long battle with little said, wrong
  /// — and never sure. But where talk hardly stops, as in a sitcom, the
  /// pauses it goes by are few: Ghosts' first 75 s gave a confident wrong
  /// answer, 30 s out — hence the minutes, and the second opinion.) Null
  /// when there are too few subtitles around there to tell.
  static SubtitleSyncResult? find(
    Int16List pcm, {
    required double windowStart,
    required List<SubtitleCue> cues,
    double maxDelay = 60,
  }) =>
      findAll(pcm,
              windowStart: windowStart, cueSets: [cues], maxDelay: maxDelay)
          .single;

  /// [find] for several subtitle files at once against the same sound —
  /// every copy in a language, tested against one listen: the sound is
  /// measured once, and each copy then takes a fraction of a second.
  ///
  /// With [speech] (a speech detector's chance of talking, every 10 ms of
  /// [pcm]: SpeechDetector), the sound is measured by that instead of
  /// [speechScores].
  static List<SubtitleSyncResult?> findAll(
    Int16List pcm, {
    required double windowStart,
    required List<List<SubtitleCue>> cueSets,
    double maxDelay = 60,
    Float32List? speech,
  }) {
    Float64List measure(int from, int to) => speech == null
        ? speechScores(pcm.sublist(from, to))
        : detectedScores(speech, from ~/ _frameSamples, to ~/ _frameSamples);
    final scores = measure(0, pcm.length);
    final half = pcm.length ~/ 2 ~/ _frameSamples * _frameSamples;
    final longEnough = pcm.length >= minSure.inMilliseconds * sampleRate ~/ 1000;
    // Each half on its own (for "sure"), measured only when needed.
    Float64List? firstScores, secondScores;
    return [
      for (final cues in cueSets)
        () {
          final whole = align(scores,
              windowStart: windowStart, cues: cues, maxDelay: maxDelay);
          if (whole == null) return null;
          if (whole.score < 0.12 || whole.margin < 0.05 || !longEnough) {
            return whole;
          }
          bool agrees(SubtitleSyncResult? r) =>
              r != null &&
              r.margin >= 0.05 &&
              r.speed == whole.speed &&
              (r.delay - whole.delay).abs() <= 0.3;
          firstScores ??= measure(0, half);
          final first = align(firstScores!,
              windowStart: windowStart, cues: cues, maxDelay: maxDelay);
          if (agrees(first)) return whole._withSure(true);
          secondScores ??= measure(half, pcm.length);
          final second = align(secondScores!,
              windowStart: windowStart + half / sampleRate,
              cues: cues,
              maxDelay: maxDelay);
          return whole._withSure(agrees(second));
        }(),
    ];
  }

  /// Where to listen next: the [length]-second stretch inside [available]
  /// (stretches of the video, in seconds, already downloaded — watched, or
  /// buffered ahead) that overlaps none of [heard] and has the most talking
  /// in [cues] (their own times: near enough, as a copy's subtitles are
  /// seconds out at most). Fights and music tell nothing; dialogue does.
  /// Null when no such stretch is long enough yet.
  ///
  /// With [near] (seconds of the video: a stretch whose answer disagreed
  /// with the one before, see SubtitleTimingEvidence.listenNear), the
  /// stretch nearest it among those with a fair share of talking (at least
  /// [_nearTalk] of the most): two neighbours agreeing show a jump in the
  /// subtitle's timing there, rather than a stray answer.
  static ({double start, double end})? bestStretch({
    required List<SubtitleCue> cues,
    required List<({double start, double end})> available,
    required double length,
    List<({double start, double end})> heard = const [],
    double? near,
  }) {
    // What's free: the available stretches, less what's been heard.
    var free = [
      for (final a in available)
        if (a.end > a.start) a,
    ];
    for (final h in heard) {
      free = [
        for (final f in free)
          if (h.end <= f.start || h.start >= f.end)
            f
          else ...[
            if (h.start > f.start) (start: f.start, end: h.start),
            if (h.end < f.end) (start: h.end, end: f.end),
          ],
      ];
    }
    ({double start, double end})? best;
    var bestTalk = -1.0;
    final tried = <({double start, double end, double talk})>[];
    for (final f in free) {
      if (f.end - f.start < length) continue;
      for (var s = f.start;; s += 10) {
        if (s + length > f.end) s = f.end - length;
        final e = s + length;
        var talk = 0.0;
        for (final c in cues) {
          if (c.end <= s || c.start >= e) continue;
          talk += math.min(c.end, e) - math.max(c.start, s);
        }
        tried.add((start: s, end: e, talk: talk));
        if (talk > bestTalk) {
          bestTalk = talk;
          best = (start: s, end: e);
        }
        if (s + length >= f.end) break;
      }
    }
    if (near != null && best != null) {
      double away(({double start, double end, double talk}) t) =>
          ((t.start + t.end) / 2 - near).abs();
      final fair = tried.where((t) => t.talk >= bestTalk * _nearTalk);
      final nearest = fair.reduce((a, b) => away(b) < away(a) ? b : a);
      return (start: nearest.start, end: nearest.end);
    }
    return best;
  }

  /// See [bestStretch]'s near.
  static const double _nearTalk = 0.6;

  /// The parts of [ranges] (stretches of the video, in seconds) within
  /// [reach] of [at]: where to listen when the viewer says the subtitles
  /// are out of time there (see PlayerScreen._resyncSubtitles). Five
  /// minutes each way holds the separate stretches that have to agree.
  static List<({double start, double end})> around(
    List<({double start, double end})> ranges,
    double at, {
    double reach = 300,
  }) =>
      [
        for (final r in ranges)
          if (r.end > at - reach && r.start < at + reach)
            (
              start: math.max(r.start, at - reach),
              end: math.min(r.end, at + reach),
            ),
      ];

  // ─── Subtitles ───

  static final RegExp _arrow = RegExp(
      r'((?:\d+:)?\d{1,2}:\d{2}[,.]\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}[,.]\d{1,3})');

  /// The cues of an SRT, WebVTT or ASS/SSA subtitle file [text] — only
  /// those with words: "[door slams]", "(laughs)" and song lyrics (♪) are
  /// left out, as they aren't talking.
  static List<SubtitleCue> parseCues(String text) {
    final cues = <SubtitleCue>[];
    final lines = text.replaceAll('\r', '').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('Dialogue:')) {
        // ASS: Dialogue: layer,start,end,style,name,ml,mr,mv,effect,text
        final fields = line.substring(9).split(',');
        if (fields.length < 10) continue;
        final start = _seconds(fields[1].trim());
        final end = _seconds(fields[2].trim());
        final words = fields.sublist(9).join(',');
        if (start != null && end != null && end > start && _isTalk(words)) {
          cues.add(SubtitleCue(start, end, words));
        }
        continue;
      }
      final m = _arrow.firstMatch(line);
      if (m == null) continue;
      final start = _seconds(m.group(1)!);
      final end = _seconds(m.group(2)!);
      final words = StringBuffer();
      while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
        i++;
        words.writeln(lines[i]);
      }
      if (start != null && end != null && end > start &&
          _isTalk(words.toString())) {
        cues.add(SubtitleCue(start, end, words.toString()));
      }
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  /// "01:02:03,450", "02:03.45" (ASS: hundredths), "1:02:03.4" → seconds.
  static double? _seconds(String s) {
    final m = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})$')
        .firstMatch(s);
    if (m == null) return null;
    final h = int.parse(m.group(1) ?? '0');
    final min = int.parse(m.group(2)!);
    final sec = int.parse(m.group(3)!);
    final ms = int.parse(m.group(4)!.padRight(3, '0'));
    return h * 3600 + min * 60 + sec + ms / 1000;
  }

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  static bool _isTalk(String words) {
    if (words.contains('♪') || words.contains('♫')) return false;
    final spoken = words
        .replaceAll(RegExp(r'<[^>]*>'), ' ') // <i>, <font …>
        .replaceAll(RegExp(r'\{[^}]*\}'), ' ') // ASS {\i1}
        .replaceAll(r'\N', ' ')
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ') // [door slams]
        .replaceAll(RegExp(r'\([^)]*\)'), ' '); // (laughs)
    return _letter.hasMatch(spoken);
  }

  // ─── The sound ───

  /// How speech-like the sound is, every 10 ms of [pcm] (16 kHz mono):
  /// the loudness of the voice's band (300–3400 Hz), less its average over
  /// the 10 seconds around — so a steady music bed or rumble doesn't count
  /// as talking, the comings and goings of voices do — scaled to a mean of
  /// 0 and a spread of 1.
  static Float64List speechScores(Int16List pcm) {
    final frames = pcm.length ~/ _frameSamples;
    final loud = Float64List(frames);
    final hp = _Biquad.highPass(300, sampleRate);
    final lp = _Biquad.lowPass(3400, sampleRate);
    for (var f = 0; f < frames; f++) {
      var energy = 0.0;
      final from = f * _frameSamples;
      for (var i = from; i < from + _frameSamples; i++) {
        final y = lp.step(hp.step(pcm[i].toDouble()));
        energy += y * y;
      }
      loud[f] = 10 * math.log(energy / _frameSamples + 1) / math.ln10;
    }
    // Less the average around it (5 s each way).
    const half = 500;
    final sums = Float64List(frames + 1);
    for (var f = 0; f < frames; f++) {
      sums[f + 1] = sums[f] + loud[f];
    }
    final scores = Float64List(frames);
    for (var f = 0; f < frames; f++) {
      final a = math.max(0, f - half);
      final b = math.min(frames, f + half + 1);
      scores[f] = loud[f] - (sums[b] - sums[a]) / (b - a);
    }
    _standardize(scores, clip: 3);
    return scores;
  }

  /// [speechScores] from a speech detector's chance of talking ([speech],
  /// every 10 ms), frames [from] to [to]: scaled to a mean of 0 and a
  /// spread of 1. (Tried on the PC, 14 Dec 2026: four films and an episode,
  /// subtitles moved, sped up and cut on purpose: right as often, in
  /// fewer listens, and never confirmed for the wrong film.)
  static Float64List detectedScores(Float32List speech, int from, int to) {
    final end = math.min(to, speech.length);
    final v = Float64List(math.max(0, end - from));
    for (var i = 0; i < v.length; i++) {
      v[i] = speech[from + i];
    }
    _standardize(v);
    return v;
  }

  /// Scales [v] to a mean of 0 and a spread of 1, cut off at ±[clip].
  static void _standardize(Float64List v, {double? clip}) {
    if (v.isEmpty) return;
    var mean = 0.0;
    for (final x in v) {
      mean += x;
    }
    mean /= v.length;
    var variance = 0.0;
    for (final x in v) {
      variance += (x - mean) * (x - mean);
    }
    final sd = math.sqrt(variance / v.length);
    for (var i = 0; i < v.length; i++) {
      var z = sd > 0 ? (v[i] - mean) / sd : 0.0;
      if (clip != null) z = z.clamp(-clip, clip);
      v[i] = z;
    }
  }

  // ─── Lining them up ───

  /// The timing that best lines [cues] up with the talking in [scores]
  /// ([speechScores] of the sound from [windowStart] seconds into the
  /// video): every delay up to [maxDelay] seconds either way, at each of
  /// [speeds]. Null when too few cues fall around there to tell.
  static SubtitleSyncResult? align(
    Float64List scores, {
    required double windowStart,
    required List<SubtitleCue> cues,
    double maxDelay = 60,
  }) {
    final windowEnd = windowStart + scores.length * frameSeconds;
    // Enough talking around here to go by?
    final near = cues
        .where((c) =>
            c.end > windowStart - maxDelay && c.start < windowEnd + maxDelay)
        .length;
    if (near < 8 || scores.length < 3000) return null;

    // First every 100 ms, over the whole range…
    const coarse = 0.1;
    const per = 10; // frames in a coarse step
    final talk = Float64List(scores.length ~/ per);
    for (var j = 0; j < talk.length; j++) {
      var sum = 0.0;
      for (var k = 0; k < per; k++) {
        sum += scores[j * per + k];
      }
      talk[j] = sum / per;
    }
    _standardize(talk);

    ({double delay, double score, double margin})? bestAt(double speed) {
      final reach = (maxDelay / coarse).round();
      final curve = _correlate(talk, cues, speed,
          from: windowStart - maxDelay, step: coarse, shifts: 2 * reach + 1);
      var best = -1;
      for (var o = 0; o < curve.length; o++) {
        if (best < 0 || curve[o] > curve[best]) best = o;
      }
      if (best < 0) return null;
      // The best timing 2 s or more away from it.
      var runnerUp = -1.0;
      for (var o = 0; o < curve.length; o++) {
        if ((o - best).abs() * coarse >= 2 && curve[o] > runnerUp) {
          runnerUp = curve[o];
        }
      }
      return (
        delay: maxDelay - best * coarse,
        score: curve[best],
        margin: curve[best] - runnerUp,
      );
    }

    // At film speed, and the frame rate changes: one of those only when
    // clearly better (a little stretch can always be bent to fit).
    final atSpeed = {
      for (final s in speeds) s: bestAt(s),
    };
    var speed = 1.0;
    var best = atSpeed[1.0];
    if (best == null) return null;
    for (final s in speeds.skip(1)) {
      final r = atSpeed[s];
      if (r != null && r.score > best!.score * 1.15 + 0.02) {
        best = r;
        speed = s;
      }
    }

    // …then to 10 ms, around the best.
    final talkFine = Float64List.fromList(scores);
    _standardize(talkFine);
    const span = 0.3;
    final fine = _correlate(talkFine, cues, speed,
        from: windowStart - (best!.delay + span),
        step: frameSeconds,
        shifts: (2 * span / frameSeconds).round() + 1);
    var o = 0;
    for (var i = 1; i < fine.length; i++) {
      if (fine[i] > fine[o]) o = i;
    }
    return SubtitleSyncResult(
      delay: best.delay + span - o * frameSeconds,
      speed: speed,
      score: best.score,
      margin: best.margin,
    );
  }

  /// How well [talk] (standardized, every [step] seconds of the window)
  /// lines up with [cues] shown at [speed] — at each shift: shift `at`
  /// compares the window with the cues' coverage from `from + at * step`,
  /// i.e. a delay of `windowStart - from - at * step`. (Pearson's
  /// correlation: [talk] has a mean of 0 and a spread of 1.)
  static Float64List _correlate(
    Float64List talk,
    List<SubtitleCue> cues,
    double speed, {
    required double from,
    required double step,
    required int shifts,
  }) {
    final n = talk.length;
    final length = n + shifts - 1;
    // How much of each step a cue covers (0–1).
    final on = Float64List(length);
    for (final c in cues) {
      final a = (c.start * speed - from) / step;
      final b = (c.end * speed - from) / step;
      if (b <= 0 || a >= length) continue;
      final first = math.max(0, a.floor());
      final last = math.min(length - 1, b.ceil() - 1);
      for (var k = first; k <= last; k++) {
        final cover = math.min(b, k + 1.0) - math.max(a, k.toDouble());
        if (cover > 0) on[k] = math.min(1, on[k] + cover);
      }
    }
    final sum = Float64List(length + 1);
    final sumSq = Float64List(length + 1);
    for (var k = 0; k < length; k++) {
      sum[k + 1] = sum[k] + on[k];
      sumSq[k + 1] = sumSq[k] + on[k] * on[k];
    }
    // Shift `at`: the window's step j against on[at + j] — a delay of
    // windowStart - from - at * step.
    final curve = Float64List(shifts);
    for (var at = 0; at < shifts; at++) {
      final mean = (sum[at + n] - sum[at]) / n;
      final variance = (sumSq[at + n] - sumSq[at]) / n - mean * mean;
      if (variance <= 1e-9) {
        curve[at] = 0;
        continue;
      }
      var dot = 0.0;
      for (var j = 0; j < n; j++) {
        dot += talk[j] * on[at + j];
      }
      curve[at] = dot / n / math.sqrt(variance);
    }
    return curve;
  }

  // ─── Getting the sound ───

  /// The sound of [url] from [start] to [end] (seconds), as [speechScores]
  /// takes it — decoded by a second, silent player as fast as it can
  /// (mpv: no picture, sound written to a file rather than played, not in
  /// real time), though never faster than playback's download brings the
  /// video (a background read: see the engine's serve_range) — [audioTrack]'s (mpv's id), the one being heard, when
  /// there's a choice. Null if it couldn't be, or when [isCancelled] turns
  /// true (checked twice a second): the player closed or moved to another
  /// video, so there's no reason to go on reading the stream.
  static Future<Int16List?> decodeSound(
    String url, {
    required double start,
    required double end,
    String? audioTrack,
    Duration timeout = const Duration(minutes: 3),
    bool Function()? isCancelled,
    bool gentle = false,
    bool centreOnly = false,
  }) async {
    if (isCancelled?.call() ?? false) return null;
    final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}'
        'popcorn_sync_${DateTime.now().microsecondsSinceEpoch}.pcm');
    final player = Player();
    final cancelled = Completer<void>();
    var failed = false; // Nothing will read the file: delete it.
    Timer? cancelPoll;
    Timer? duty;
    if (isCancelled != null) {
      cancelPoll = Timer.periodic(const Duration(milliseconds: 500), (t) {
        if (!isCancelled()) return;
        t.cancel();
        cancelled.complete();
      });
    }
    Timer? pictureOff;
    try {
      final mpv = player.platform as NativePlayer;
      for (final p in {
        // The picture on for the jump to [start], then off (see below):
        // mpv's own Matroska reader finds its place by the picture's
        // entries in the file's index, and with the picture off by the
        // sound's — most files index only the picture, so it went back to
        // the file's start and read every byte up to [start] (decoding the
        // sound all the way), and on a copy resumed partway, where the
        // start was never downloaded, it waited there for good (Windows
        // and the S10, 3 Dec 2026: The Mentalist S2E6/S2E7, Street
        // Fighter). Shown nowhere (vo null), decoded on the processor (not
        // taking the video chip from the film), cheaply.
        'vid': 'auto',
        'vo': 'null',
        'hwdec': 'no',
        'vd-lavc-skiploopfilter': 'all',
        'vd-lavc-skipidct': 'all',
        'vd-lavc-fast': 'yes',
        'vd-lavc-threads': '1',
        'sid': 'no',
        if (audioTrack != null) 'aid': audioTrack,
        'ao': 'pcm',
        'ao-pcm-file': file.path,
        'ao-pcm-waveheader': 'no',
        'audio-samplerate': '$sampleRate',
        // Surround sound: the centre channel alone, where films put the
        // dialogue — a mix of every channel buries it under the fights and
        // music in the others. Written as 5.1 (front left, front right,
        // centre, bass, back left, back right; 7.1 folded in) and the
        // centre taken out below: the lavfi pan filter used before isn't
        // in the phones' player, which then dropped the sound altogether
        // — no surround copy could be listened to (the S10, 3 Dec 2026).
        'audio-channels': centreOnly ? '5.1' : 'mono',
        'audio-format': 's16',
        'untimed': 'yes',
        // [gentle] (TVs, slow phones): the sound decoded on one core (and
        // paused half the time: see below), so the video being watched
        // keeps the processor it needs.
        if (gentle) 'ad-lavc-threads': '1',
        // To the torrent engine, a background read: it never takes over
        // from the video being watched — cutting it off, moving its
        // download elsewhere — and gets the sound only as that download
        // brings it. (Set on this player, not as Media.httpHeaders:
        // media_kit keeps those per address, and the watched video's next
        // reopen at it would have been sent as background too.)
        'http-header-fields': 'X-Popcorn-Background: 1',
      }.entries) {
        await mpv.setProperty(p.key, p.value);
      }
      // orElse: closing the player ends the stream; that mustn't throw.
      final done =
          player.stream.completed.firstWhere((c) => c, orElse: () => false);
      Duration at(double seconds) =>
          Duration(milliseconds: (seconds * 1000).round());
      await player.open(Media(url, start: at(start), end: at(end)));
      // The first sound written: the jump is done, at [start] — the
      // picture off (no jump again: tried) for the rest.
      pictureOff = Timer.periodic(const Duration(milliseconds: 50), (t) {
        if (!file.existsSync() || file.lengthSync() == 0) return;
        t.cancel();
        mpv.setProperty('vid', 'no').ignore();
      });
      if (gentle) {
        // Every quarter second, paused then going again: half the
        // processor at most (a listen takes twice as long). Not sped up —
        // mpv would stretch the sound itself.
        var paused = false;
        duty = Timer.periodic(const Duration(milliseconds: 250), (_) {
          paused = !paused;
          mpv.setProperty('pause', paused ? 'yes' : 'no').ignore();
        });
      }
      try {
        await Future.any([done.timeout(timeout), cancelled.future]);
      } on TimeoutException {
        // The rest isn't downloaded yet: what's been heard so far.
        print('[sync] stopped listening after ${timeout.inSeconds} s');
      }
      if (cancelled.isCompleted) {
        failed = true;
        return null;
      }
    } catch (e) {
      print('[sync] couldn\'t get the sound: $e');
      failed = true;
      return null;
    } finally {
      cancelPoll?.cancel();
      duty?.cancel();
      pictureOff?.cancel();
      // Closing it finishes the file.
      await player.dispose();
      if (failed) file.delete().ignore();
    }
    try {
      if (centreOnly) {
        // Off the screen's thread: two million samples picked out one by
        // one would hold up the video on a TV.
        return await _centreOf(file.path);
      }
      final bytes = await file.readAsBytes();
      final samples = bytes.lengthInBytes ~/ 2;
      // Little-endian samples, as the devices are: the bytes read as they
      // are, not converted one by one — two million of those held up the
      // screen's thread (and so the video) for a moment on a TV.
      if (Endian.host == Endian.little && bytes.offsetInBytes.isEven) {
        return Int16List.sublistView(bytes, 0, samples * 2);
      }
      final pcm = Int16List(samples);
      final data = ByteData.sublistView(bytes);
      for (var i = 0; i < samples; i++) {
        pcm[i] = data.getInt16(i * 2, Endian.little);
      }
      return pcm;
    } catch (_) {
      return null;
    } finally {
      file.delete().ignore();
    }
  }

  /// [centreChannel] of the file at [path], in an isolate. (A function of
  /// its own: made inside decodeSound, the closure would carry its player
  /// and timers along, which an isolate can't be sent.)
  static Future<Int16List> _centreOf(String path) =>
      Isolate.run(() => centreChannel(File(path).readAsBytesSync()));

  /// The centre channel of 5.1 sound as [decodeSound] writes it: 16-bit
  /// little-endian samples, six to a moment, the centre third.
  static Int16List centreChannel(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final frames = bytes.lengthInBytes ~/ 12;
    final out = Int16List(frames);
    for (var i = 0; i < frames; i++) {
      out[i] = data.getInt16(i * 12 + 4, Endian.little);
    }
    return out;
  }
}

/// A second-order filter (RBJ's cookbook), 0.707 Q.
class _Biquad {
  final double b0, b1, b2, a1, a2;
  double _x1 = 0, _x2 = 0, _y1 = 0, _y2 = 0;

  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory _Biquad.lowPass(double hz, int rate) {
    final w = 2 * math.pi * hz / rate;
    final alpha = math.sin(w) / (2 * math.sqrt1_2);
    final c = math.cos(w);
    final a0 = 1 + alpha;
    return _Biquad((1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0,
        -2 * c / a0, (1 - alpha) / a0);
  }

  factory _Biquad.highPass(double hz, int rate) {
    final w = 2 * math.pi * hz / rate;
    final alpha = math.sin(w) / (2 * math.sqrt1_2);
    final c = math.cos(w);
    final a0 = 1 + alpha;
    return _Biquad((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0,
        -2 * c / a0, (1 - alpha) / a0);
  }

  double step(double x) {
    final y = b0 * x + b1 * _x1 + b2 * _x2 - a1 * _y1 - a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}
