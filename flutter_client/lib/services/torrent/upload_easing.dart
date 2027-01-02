/// Whether uploading should make way for the film (owner, 2 Jan 2027).
///
/// Sharers send more to those who send back, so on Wi-Fi the engine may
/// upload up to 1 MB/s. On a slow line that fills it and the download
/// suffers: measured on the owner's PC, 0.8 Mbps down while uploading at
/// that limit, against 1.4 with no upload and 1.5 at 64 KB/s. So while a
/// film is struggling (not started yet, waiting for data, or with little
/// of it in ahead) the engine uploads as little as on mobile data, and as
/// usual again once it's well ahead.
///
/// The player looks every 5 seconds and passes on what it sees.
class UploadEasing {
  /// Under this much of the film in ahead, it's struggling.
  static const double lowSeconds = 15;

  /// From this much on, it's doing well.
  static const double wellAheadSeconds = 40;

  /// Struggling looks in a row before uploading is eased: a normal start or
  /// a skip is over sooner.
  static const int _looksToEase = 2;

  /// Good looks in a row before it's as usual again, so it doesn't swing
  /// back and forth.
  static const int _looksToRestore = 4;

  int _struggling = 0;
  int _well = 0;
  bool _eased = false;

  /// Whether uploading is eased now.
  bool get eased => _eased;

  /// One look: [waiting] while the film is opening or has stopped for data;
  /// [ahead] is how many seconds of it are in past the spot being watched,
  /// [left] how many there are to its end. Returns [eased].
  bool look({
    required bool waiting,
    required double ahead,
    required double left,
  }) {
    // (All the rest is in: nothing left to struggle for.)
    final allIn = left > 0 && ahead >= left - 5;
    if (waiting || (ahead < lowSeconds && !allIn)) {
      _well = 0;
      if (++_struggling >= _looksToEase) _eased = true;
    } else if (ahead >= wellAheadSeconds || allIn) {
      _struggling = 0;
      if (++_well >= _looksToRestore) _eased = false;
    } else {
      _struggling = 0;
      _well = 0;
    }
    return _eased;
  }
}
