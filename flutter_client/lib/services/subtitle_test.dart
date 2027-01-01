/// A test switch, never on in real builds: `--dart-define=SUBTITLE_TEST=bad`
/// makes every downloaded English subtitle badly timed, each moved by its
/// own amount (3–40 s, either way), and has the player forget what it knew
/// of their timing (timings kept or synced, an earlier episode's, copies
/// made for the file, copies agreeing with each other), so that listening
/// has to find it. Nothing it times is kept or synced: the moved copies'
/// timings would spoil the real ones on every device.
abstract final class SubtitleTest {
  static const String _mode = String.fromEnvironment('SUBTITLE_TEST');

  static bool get bad => _mode == 'bad';

  /// `late`: the library doesn't answer at first, as on a connection the
  /// film is filling: no list for 12 s from the first time it's asked for
  /// one, and no subtitles for 30 s. `latefiles`: only the latter.
  static void failIfLate({required bool list}) {
    if (_mode != 'late' && (list || _mode != 'latefiles')) return;
    _asked ??= DateTime.now();
    final since = DateTime.now().difference(_asked!).inSeconds;
    if (since < (list ? 12 : 30)) throw Exception('late, for testing');
  }

  static DateTime? _asked;

  /// How far [id]'s copy is moved (seconds; later when positive): 3–40 s,
  /// the same each time for the same copy.
  static double shiftFor(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final s = 3 + (h % 3701) / 100;
    return h.isEven ? s : -s;
  }

  static final RegExp _time =
      RegExp(r'(\d{1,2}):(\d{2}):(\d{2})([,.])(\d{2,3})');

  /// [text] (SRT, VTT or ASS) with every line's times moved by [seconds]
  /// (none before 0).
  static String moved(String text, double seconds) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!l.contains('-->') && !l.startsWith('Dialogue:')) continue;
      lines[i] = l.replaceAllMapped(_time, (m) {
        final fraction = m.group(5)!;
        final unit = fraction.length == 3 ? 1000 : 100;
        final t = int.parse(m.group(1)!) * 3600 +
            int.parse(m.group(2)!) * 60 +
            int.parse(m.group(3)!) +
            int.parse(fraction) / unit;
        final total = ((t + seconds).clamp(0, 1e6) * unit).round();
        final f = total % unit;
        final s = total ~/ unit;
        String two(int v) => v.toString().padLeft(2, '0');
        final h = s ~/ 3600;
        return '${m.group(1)!.length == 1 ? h : two(h)}:${two(s ~/ 60 % 60)}:'
            '${two(s % 60)}${m.group(4)}'
            '${f.toString().padLeft(fraction.length, '0')}';
      });
    }
    return lines.join('\n');
  }
}
