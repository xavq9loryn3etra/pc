import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

/// A better picture on computers (owner, 15 Dec 2026: films looked dim on a
/// laptop), all by mpv's own renderer, with no settings: drawn at the
/// screen's size instead of the film's, sharpened a little, without stripes
/// in skies and dark scenes, its colours and mid-tones lifted a touch, and
/// HDR films made brighter on the ordinary picture they're turned into.
///
/// media_kit has mpv draw a film at its own size, which Flutter then
/// stretches to the window as plainly as can be: mpv's scaling had nothing
/// to do. Measured off-screen with the Windows app's own libmpv (1 Jan
/// 2027), a 720p film on a full-HD screen: 33.0 dB from the original instead
/// of 31.7, and most of the lost detail back; a dark sky's widest stripe 9
/// pixels instead of 181.
///
/// Not on phones (sharp screens with colour modes of their own) or TVs
/// (their video chip shows the picture).
class PictureTreatment {
  PictureTreatment(this._player, this._controller);

  final Player _player;
  final VideoController _controller;

  /// `--dart-define=PICTURE=off` plays as before, to compare.
  static const _off = String.fromEnvironment('PICTURE') == 'off';

  /// Set as the player's set up. (spline36, not the slightly rounder
  /// ewa_lanczossharp: as close to the original, and up to ten times
  /// lighter, which a laptop without a graphics card needs. No contrast:
  /// it wiped out what's in the brightest parts.)
  static const options = {
    'scale': 'spline36',
    'dscale': 'mitchell',
    'correct-downscaling': 'yes',
    'sigmoid-upscaling': 'yes',
    // Steps between shades smoothed over (media_kit turns this off), and
    // those already in the file.
    'dither': 'fruit',
    'dither-depth': '8',
    'deband': 'yes',
    'deband-iterations': '1',
    'deband-threshold': '32',
    'deband-range': '16',
    'deband-grain': '6',
    'saturation': '8',
    'gamma': '4',
  };

  /// As media_kit sets them: for a computer that can't keep up.
  static const _plain = {
    'scale': 'bilinear',
    'dscale': 'bilinear',
    'correct-downscaling': 'no',
    'sigmoid-upscaling': 'no',
    'deband': 'no',
    'glsl-shaders': '',
  };

  /// How bright a screen (in nits) an HDR film is fitted to. Left to itself
  /// mpv takes 203, and films came out dim. For HDR alone: it washes an
  /// ordinary film out. (There's no true HDR to lose: what reaches Flutter
  /// is always an ordinary 8-bit picture.)
  static const _hdrScreen = '120';

  /// Whether a film whose transfer curve mpv names [gamma] is HDR.
  static bool isHdr(String gamma) => gamma == 'pq' || gamma == 'hlg';

  StreamSubscription<VideoParams>? _paramsSub;
  Timer? _resize;
  Size? _film, _screen, _asked;
  BoxFit _fit = BoxFit.contain;
  bool _light = false, _closed = false;
  int? _dropped;
  int _badSpells = 0;

  Future<void> start(NativePlayer mpv) async {
    if (_off) return;
    Future<void> set(String name, String value) async {
      if (_closed) return;
      try {
        await mpv.setProperty(name, value);
      } catch (e) {
        debugPrint('[picture] $name not applied: $e');
      }
    }

    for (final o in options.entries) {
      await set(o.key, o.value);
    }
    final sharpen = await _shaderFile();
    if (sharpen != null) await set('glsl-shaders', sharpen);
    if (_closed) return;
    await mpv.observeProperty('video-params/gamma', (gamma) async {
      if (gamma.isEmpty) return;
      debugPrint('[picture] ${isHdr(gamma) ? 'HDR' : 'ordinary'} ($gamma)');
      await set('target-peak', isHdr(gamma) ? _hdrScreen : 'auto');
      // Brighter already: lifted as well, its brightest parts went pale.
      await set('gamma', isHdr(gamma) ? '0' : options['gamma']!);
    });
    if (_closed) return;
    _paramsSub = _player.stream.videoParams.listen((p) {
      final w = p.dw ?? 0, h = p.dh ?? 0;
      if (w <= 0 || h <= 0) return;
      final turned = p.rotate == 90 || p.rotate == 270;
      final film = turned
          ? Size(h.toDouble(), w.toDouble())
          : Size(w.toDouble(), h.toDouble());
      if (film == _film) return;
      _film = film;
      // media_kit puts the film's own size back for each new one.
      _asked = null;
      _resizeSoon();
    });
  }

  /// The player's on a window of [screen] real pixels, the film in it as
  /// [fit]. Called as it's built: does nothing unless that changed.
  void fitTo(Size screen, BoxFit fit) {
    if (_off || (screen == _screen && fit == _fit)) return;
    _screen = screen;
    _fit = fit;
    _resizeSoon();
  }

  // Once a window being dragged is let go of: each new size is a new
  // texture.
  void _resizeSoon() {
    if (_closed || _light) return;
    _resize?.cancel();
    _resize = Timer(const Duration(milliseconds: 250), _applySize);
  }

  Future<void> _applySize() async {
    final film = _film, screen = _screen;
    if (_closed || _light || film == null || screen == null) return;
    final size = drawnSize(film, screen, _fit);
    if (size == _asked) return;
    _asked = size;
    try {
      // (The film's own first: asked for the size it had before, media_kit
      // takes it as there already, though a new film put its own back.)
      await _controller.setSize();
      if (_closed || _light) return;
      await _controller.setSize(
          width: size.width.round(), height: size.height.round());
      debugPrint('[picture] film ${film.width.round()}x${film.height.round()}'
          ' drawn at ${size.width.round()}x${size.height.round()}');
    } catch (e) {
      debugPrint('[picture] size not applied: $e');
    }
  }

  /// The size to draw a [film] at, in real pixels, to show it as [fit] on
  /// [screen]: always the film's own shape (Flutter does any stretching out
  /// of it), and never more than 4K's worth.
  static Size drawnSize(Size film, Size screen, BoxFit fit) {
    final x = screen.width / film.width, y = screen.height / film.height;
    var scale = fit == BoxFit.contain ? math.min(x, y) : math.max(x, y);
    const most = 3840.0 * 2160.0;
    final pixels = film.width * film.height * scale * scale;
    if (pixels > most) scale *= math.sqrt(most / pixels);
    return Size(math.max(2, (film.width * scale).roundToDouble()),
        math.max(2, (film.height * scale).roundToDouble()));
  }

  /// Told every 30 s of playing how many frames have been [dropped] in all:
  /// a computer that drops more than one in twenty-five, twice running,
  /// can't keep up, and gets the plain picture for the rest of the film.
  Future<void> check(NativePlayer mpv, int dropped) async {
    if (_off || _light || _closed) return;
    final before = _dropped;
    _dropped = dropped;
    if (before == null || dropped < before) return;
    _badSpells = dropped - before > 30 ? _badSpells + 1 : 0;
    if (_badSpells < 2) return;
    _light = true;
    debugPrint('[picture] too much for this computer: the plain picture');
    try {
      for (final o in _plain.entries) {
        await mpv.setProperty(o.key, o.value);
      }
      if (!_closed) await _controller.setSize();
    } catch (_) {}
  }

  void dispose() {
    _closed = true;
    _resize?.cancel();
    _paramsSub?.cancel();
  }

  static Future<String?> _shaderFile() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file =
          File('${folder.path}${Platform.pathSeparator}sharpen-1.glsl');
      if (!await file.exists() ||
          await file.length() != sharpenShader.length) {
        await file.writeAsString(sharpenShader, flush: true);
      }
      return file.path;
    } catch (e) {
      debugPrint('[picture] no sharpening: $e');
      return null;
    }
  }

  /// Light sharpening, least where the picture's sharp already (so edges
  /// get no halo): the method of AMD's FidelityFX CAS (MIT), on what's
  /// about to be shown.
  @visibleForTesting
  static const sharpenShader = '''
//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Popcorn: light sharpening (after AMD FidelityFX CAS, MIT)

#define STRENGTH 0.4

vec4 hook() {
    vec3 a = HOOKED_texOff(vec2( 0.0, -1.0)).rgb;
    vec3 b = HOOKED_texOff(vec2(-1.0,  0.0)).rgb;
    vec4 c = HOOKED_texOff(vec2( 0.0,  0.0));
    vec3 d = HOOKED_texOff(vec2( 1.0,  0.0)).rgb;
    vec3 e = HOOKED_texOff(vec2( 0.0,  1.0)).rgb;
    vec3 low = clamp(min(c.rgb, min(min(a, b), min(d, e))), 0.0, 1.0);
    vec3 high = clamp(max(c.rgb, max(max(a, b), max(d, e))), 0.0, 1.0);
    vec3 room = sqrt(clamp(min(low, 1.0 - high) / max(high, 1e-4), 0.0, 1.0));
    float w = -room.g * mix(0.0, 0.2, STRENGTH);
    vec3 sharp = (c.rgb + (a + b + d + e) * w) / (1.0 + 4.0 * w);
    return vec4(clamp(sharp, 0.0, 1.0), c.a);
}
''';
}
