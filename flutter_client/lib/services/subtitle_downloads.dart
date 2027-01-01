import 'dart:async';

/// The text of subtitles on the web, for one player.
///
/// A download gets [patience] and no more, and one that fails is set aside
/// ([isAway]), for the player to show the next best copy meanwhile; it's
/// tried again quietly every [rest], and comes back once it's been had. Two
/// failures in a row with nothing had since: the library itself isn't
/// answering, so all it hasn't given yet is set aside at once, rather than
/// each copy waited for in turn.
///
/// Before (Severance S1E1, 1 Jan 2027): the player was given the address and
/// waited on it for a minute at a time, over and over, and all that came
/// after it waited too, the copy's own subtitles included: nothing was shown
/// for 3 min 45 s.
class SubtitleDownloads {
  SubtitleDownloads({
    required Future<String> Function(String url) fetch,
    required this.onChanged,
    this.patience = const Duration(seconds: 6),
    this.rest = const Duration(seconds: 20),
  }) : _fetch = fetch;

  final Future<String> Function(String url) _fetch;

  /// What's set aside changed: the copies are to be ranked again.
  final void Function() onChanged;
  final Duration patience;
  final Duration rest;

  final Map<String, String> _texts = {};
  final Map<String, Future<String>> _loading = {};

  // Set aside, the first to fail first: tried again in that order.
  final Set<String> _away = {};
  int _failedInARow = 0;
  Timer? _retry;
  bool _disposed = false;

  static bool onWeb(String url) => url.startsWith('http');

  /// Whether [url] can't be had for now.
  bool isAway(String url) =>
      onWeb(url) &&
      !_texts.containsKey(url) &&
      (_away.contains(url) || _failedInARow >= 2);

  /// The text at [url]: kept once had, and a download under way is shared.
  /// Throws when it can't be had in time.
  Future<String> text(String url) {
    final had = _texts[url];
    if (had != null) return Future.value(had);
    return _loading[url] ??= _load(url);
  }

  Future<String> _load(String url) async {
    try {
      final text = await _fetch(url).timeout(patience);
      if (text.trim().isEmpty) throw const FormatException('empty subtitle');
      _texts[url] = text;
      final changed = _away.remove(url) || _failedInARow >= 2;
      _failedInARow = 0;
      if (changed) _tell();
      return text;
    } catch (_) {
      final changed = !isAway(url);
      _away.add(url);
      _failedInARow++;
      _retry ??= Timer(rest, _tryAgain);
      if (changed || _failedInARow == 2) _tell();
      rethrow;
    } finally {
      unawaited(_loading.remove(url));
    }
  }

  void _tell() {
    if (!_disposed) onChanged();
  }

  // The first few set aside: one of them had is enough to know the library
  // answers again, and the others follow on the next round.
  Future<void> _tryAgain() async {
    await Future.wait([
      for (final url in _away.take(3).toList())
        text(url).then((_) {}, onError: (_) {
          // To the back: the others get their turn.
          if (_away.remove(url)) _away.add(url);
        }),
    ]);
    _retry = null;
    if (!_disposed && _away.isNotEmpty) _retry = Timer(rest, _tryAgain);
  }

  /// Another video: nothing set aside for it yet. What was had is kept.
  void startAfresh() {
    _retry?.cancel();
    _retry = null;
    _away.clear();
    _failedInARow = 0;
  }

  void dispose() {
    _disposed = true;
    startAfresh();
  }
}
