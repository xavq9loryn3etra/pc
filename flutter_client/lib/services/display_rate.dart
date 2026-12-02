import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'tv_device.dart';

/// One of a screen's modes: its size and how many times a second it draws.
@immutable
class DisplayMode {
  final int id;
  final int width;
  final int height;
  final double refreshRate;

  const DisplayMode(this.id, this.width, this.height, this.refreshRate);

  @override
  String toString() =>
      '#$id ${width}x$height @ ${refreshRate.toStringAsFixed(3)} Hz';
}

/// A TV's screen switched to the film's frame rate while it plays, as on
/// Netflix: a 23.976 fps film on a 60 Hz screen shows its frames for
/// uneven times (3, 2, 3, 2 refreshes), a judder on slow camera pans. Only
/// a mode of the same size is chosen, and the TV's own mode comes back when
/// the player closes. Some TVs go black for a moment while switching.
class DisplayRate {
  DisplayRate._();

  static const _channel = MethodChannel('popcorn/device');

  /// The mode asked for, while one is (so it isn't asked again).
  static int? _asked;

  /// The mode that shows [fps] smoothly — the same size as [current], at a
  /// refresh rate a whole multiple of the frame rate (the highest such, so
  /// the controls drawn over the film stay as smooth as they can) — or null
  /// to stay as it is: [current] fits already, or no mode does.
  static DisplayMode? pick(
      List<DisplayMode> modes, DisplayMode current, double fps) {
    if (!fps.isFinite || fps < 10 || fps > 70) return null;
    bool fits(double rate, double tolerance) {
      final times = (rate / fps).round();
      return times >= 1 && (rate - times * fps).abs() / rate <= tolerance;
    }

    // Exactly (23.976 on 23.976 or 47.952 Hz), or nearly (on 24 Hz: one
    // frame repeated every 40 seconds or so, still far better than 60).
    const exactly = 0.0005, nearly = 0.0015;
    if (fits(current.refreshRate, exactly)) return null;
    final sameSize = [
      for (final m in modes)
        if (m.width == current.width && m.height == current.height) m,
    ];
    DisplayMode? best(double tolerance) {
      DisplayMode? found;
      for (final m in sameSize) {
        if (!fits(m.refreshRate, tolerance)) continue;
        if (found == null || m.refreshRate > found.refreshRate) found = m;
      }
      return found;
    }

    final exact = best(exactly);
    if (exact != null) return exact;
    if (fits(current.refreshRate, nearly)) return null;
    return best(nearly);
  }

  /// On a TV, the screen to the mode that fits [fps] (see [pick]).
  static Future<void> matchFilm(double fps) async {
    if (!TvDevice.isTv) return;
    try {
      final raw =
          await _channel.invokeMapMethod<String, Object?>('displayModes');
      if (raw == null) return;
      final modes = [
        for (final m in (raw['modes'] as List? ?? const []))
          if (m is Map)
            DisplayMode(
              (m['id'] as num).toInt(),
              (m['width'] as num).toInt(),
              (m['height'] as num).toInt(),
              (m['refreshRate'] as num).toDouble(),
            ),
      ];
      final currentId = (raw['current'] as num?)?.toInt();
      final current = modes.where((m) => m.id == currentId).firstOrNull;
      if (current == null) return;
      final mode = pick(modes, current, fps);
      print('[display] film ${fps.toStringAsFixed(3)} fps, screen $current'
          '${mode == null ? ': stays' : ' → $mode'}');
      if (mode == null || mode.id == _asked) return;
      _asked = mode.id;
      await _channel.invokeMethod('setDisplayMode', {'id': mode.id});
    } catch (e) {
      print('[display] couldn\'t match the film: $e');
    }
  }

  /// The TV's own mode again (the player closing).
  static Future<void> restore() async {
    if (_asked == null) return;
    _asked = null;
    try {
      await _channel.invokeMethod('setDisplayMode', {'id': 0});
    } catch (_) {}
  }
}
