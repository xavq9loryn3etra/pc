import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
/// Only on a computer that keeps up with it (owner, 1 Jan 2027: a film
/// stuttered and flashed black on a laptop with a 7th-generation i5 and no
/// graphics card): a film starts plain, and is made sharper once a few
/// seconds have shown there's time for it. What's found is remembered for
/// the next films, and watched all along (see PictureJudge).
///
/// Not on phones (sharp screens with colour modes of their own) or TVs
/// (their video chip shows the picture).
class PictureTreatment {
  PictureTreatment(this._player, this._controller);

  final Player _player;
  final VideoController _controller;

  /// `--dart-define=PICTURE=off` plays as before, to compare.
  /// `heavy` makes the sharper picture far too much for any graphics chip, to
  /// see what a weak computer does.
  static const _test = String.fromEnvironment('PICTURE');
  static const _off = _test == 'off';

  /// For every computer: next to no work.
  static const colours = {
    // Steps between shades smoothed over (media_kit turns this off).
    'dither': 'fruit',
    'dither-depth': '8',
    'saturation': '8',
    'gamma': '4',
  };

  /// For one that keeps up. (spline36, not the slightly rounder
  /// ewa_lanczossharp: as close to the original, and up to ten times
  /// lighter, which a laptop without a graphics card needs. No contrast:
  /// it wiped out what's in the brightest parts.)
  static const sharper = {
    'scale': 'spline36',
    'dscale': 'mitchell',
    'correct-downscaling': 'yes',
    'sigmoid-upscaling': 'yes',
    // The steps between shades already in the file.
    'deband': 'yes',
    'deband-iterations': '1',
    'deband-threshold': '32',
    'deband-range': '16',
    'deband-grain': '6',
  };

  /// As media_kit sets them: to start with, and for a computer that can't
  /// keep up.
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
  bool _closed = false;
  String? _sharpen;
  PictureJudge? _judge;
  Timer? _look;
  int? _dropped;
  bool _looking = false;

  bool get _sharp => _judge?.sharp ?? false;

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

    for (final o in colours.entries) {
      await set(o.key, o.value);
    }
    _sharpen = await _shaderFile('sharpen-1', sharpenShader);
    final known = await PictureMemory.read();
    if (_closed) return;
    _judge = PictureJudge(known);
    debugPrint('[picture] this computer: ${known.name}');
    await _setLevel(mpv);
    _look = Timer.periodic(PictureJudge.every, (_) => _lookAt(mpv));
    await mpv.observeProperty('video-params/gamma', (gamma) async {
      if (gamma.isEmpty) return;
      debugPrint('[picture] ${isHdr(gamma) ? 'HDR' : 'ordinary'} ($gamma)');
      await set('target-peak', isHdr(gamma) ? _hdrScreen : 'auto');
      // Brighter already: lifted as well, its brightest parts went pale.
      await set('gamma', isHdr(gamma) ? '0' : colours['gamma']!);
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
      _judge?.startAfresh();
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
    if (_closed || !_sharp) return;
    _resize?.cancel();
    _resize = Timer(const Duration(milliseconds: 250), _applySize);
  }

  Future<void> _applySize() async {
    final film = _film, screen = _screen;
    if (_closed || !_sharp || film == null || screen == null) return;
    final size = drawnSize(film, screen, _fit);
    if (size == _asked) return;
    _asked = size;
    try {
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

  // The sharper picture, or the plain one at the film's own size.
  Future<void> _setLevel(NativePlayer mpv) async {
    final sharp = _sharp;
    try {
      final shaders = [
        if (sharp && _sharpen != null) _sharpen!,
        if (sharp && _test == 'heavy')
          (await _shaderFile(
              'heavy', List.filled(6, _heavyShader).join('\n')))!,
      ];
      for (final o in (sharp ? sharper : _plain).entries) {
        if (_closed) return;
        await mpv.setProperty(o.key, o.value);
      }
      if (_closed) return;
      if (sharp) {
        if (shaders.isNotEmpty) {
          await mpv.setProperty(
              'glsl-shaders', shaders.join(Platform.isWindows ? ';' : ':'));
        }
        _asked = null;
        _resize?.cancel();
        await _applySize();
      } else {
        _asked = null;
        await _controller.setSize();
      }
    } catch (e) {
      debugPrint('[picture] not changed: $e');
    }
  }

  // How long the last couple of seconds' frames took to draw.
  Future<void> _lookAt(NativePlayer mpv) async {
    final judge = _judge;
    if (judge == null || _closed || _looking) return;
    _looking = true; // (One at a time.)
    try {
      var times = _untimed ? null : await _takeTimes();
      final dropped =
          int.tryParse(await mpv.getProperty('frame-drop-count')) ?? 0;
      final before = _dropped;
      _dropped = dropped;
      final drops = before == null || dropped < before ? 0 : dropped - before;
      // (A Mac can't say how long they took: judged by the dropped ones.)
      if (_untimed && _player.state.playing) {
        final ms = drops > 3 ? PictureJudge.tooLong + 1 : 0.0;
        times = [
          PictureJudge.enough,
          (ms * 1000 * PictureJudge.enough).round(),
          0,
        ];
      }
      if (_closed || times == null || times.length < 3) {
        return;
      }
      final verdict = judge.hear(
        frames: times[0],
        milliseconds: times[0] == 0 ? 0 : times[1] / times[0] / 1000,
        dropped: drops,
      );
      if (_test.isNotEmpty && times[0] > 0) {
        debugPrint('[picture] ${times[0]} frames, '
            '${(times[1] / times[0] / 1000).toStringAsFixed(1)} ms each, '
            'longest ${(times[2] / 1000).toStringAsFixed(1)} ms'
            '${judge.sharp ? ', sharper' : ''}');
      }
      switch (verdict) {
        case null:
          break;
        case PictureVerdict.tryIt:
          debugPrint('[picture] time to spare: sharper');
          await _setLevel(mpv);
        case PictureVerdict.tooMuch:
          debugPrint('[picture] too much for this computer: plain');
          await _setLevel(mpv);
          await PictureMemory.write(PictureKnown.weak);
        case PictureVerdict.keepsUp:
          await PictureMemory.write(PictureKnown.strong);
      }
    } catch (e) {
      debugPrint('[picture] not measured: $e');
    } finally {
      _looking = false;
    }
  }

  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');
  bool _untimed = false;

  // Frames drawn since last asked, and how long they took: in all and the
  // longest, in microseconds (VideoOutput::TakeDrawTimes).
  Future<List<int>?> _takeTimes() async {
    try {
      return await _channel.invokeListMethod<int>(
          'VideoOutputManager.TakeDrawTimes',
          {'handle': '${await _player.handle}'});
    } on MissingPluginException {
      _untimed = true;
      return null;
    }
  }

  void dispose() {
    _closed = true;
    _look?.cancel();
    _resize?.cancel();
    _paramsSub?.cancel();
  }

  static Future<String?> _shaderFile(String name, String shader) async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File('${folder.path}${Platform.pathSeparator}$name.glsl');
      if (!await file.exists() || await file.length() != shader.length) {
        await file.writeAsString(shader, flush: true);
      }
      return file.path;
    } catch (e) {
      debugPrint('[picture] no $name: $e');
      return null;
    }
  }

  // For [_test]: a few hundred looks at the picture for each dot of it.
  static const _heavyShader = '''
//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Popcorn: far too much work, for testing

vec4 hook() {
    vec4 c = HOOKED_texOff(vec2(0.0));
    vec3 s = vec3(0.0);
    for (int i = 0; i < 300; i++)
        s += HOOKED_texOff(vec2(float(i % 17) - 8.0, float(i % 13) - 6.0)).rgb;
    return vec4(mix(c.rgb, s / 300.0, 0.001), c.a);
}
''';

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

/// What's known of this computer from the films before.
enum PictureKnown { nothing, strong, weak }

/// Kept on this computer only (never synced).
class PictureMemory {
  static const _key = 'picture_computer';

  /// A computer found too weak is tried again after this long: it may only
  /// have been busy, or on its battery.
  static const _forget = Duration(days: 30);

  static Future<PictureKnown> read() async {
    try {
      final kept = (await SharedPreferences.getInstance()).getStringList(_key);
      if (kept == null || kept.length != 2) return PictureKnown.nothing;
      if (kept[0] == PictureKnown.strong.name) return PictureKnown.strong;
      final at = DateTime.fromMillisecondsSinceEpoch(int.parse(kept[1]));
      return DateTime.now().difference(at) < _forget
          ? PictureKnown.weak
          : PictureKnown.nothing;
    } catch (_) {
      return PictureKnown.nothing;
    }
  }

  static Future<void> write(PictureKnown known) async {
    try {
      await (await SharedPreferences.getInstance()).setStringList(
          _key, [known.name, '${DateTime.now().millisecondsSinceEpoch}']);
    } catch (_) {}
  }
}

enum PictureVerdict {
  /// Time to spare: the sharper picture from here.
  tryIt,

  /// It can't keep up: back to the plain one, for this film and the next.
  tooMuch,

  /// It's kept up long enough to start the next films sharper.
  keepsUp,
}

/// Whether a computer has the time for the sharper picture, by how long its
/// frames take to draw, told every [every] of playing. While one's drawn the
/// window's own drawing waits for the graphics chip too, so a frame may take
/// no more than a part of the screen's 16.7 ms (at 60 a second), well under
/// the 42 ms a film's frame lasts.
class PictureJudge {
  PictureJudge(this.known) : sharp = known == PictureKnown.strong;

  final PictureKnown known;

  static const every = Duration(seconds: 2);

  /// The plain picture drawn within this (ms) leaves time for the sharper.
  static const toSpare = 4.0;

  /// The sharper taking longer than this (ms) is too much, twice running ...
  static const tooLong = 12.0;

  /// ... or longer than this at once.
  static const farTooLong = 25.0;

  /// Fewer frames than this in a look, dropped ones too: paused, loading or
  /// skipping.
  static const enough = 20;

  bool sharp;
  bool _ruledOut = false;
  int _good = 0, _bad = 0;
  bool _told = false;

  // The look after a change has the new picture being made ready in it (its
  // shaders, and the first frames waiting for them): not counted.
  bool _settling = true;

  /// Another film: judged from the start, but a verdict stands.
  void startAfresh() {
    _good = _bad = 0;
    _settling = true;
  }

  PictureVerdict? hear({
    required int frames,
    required double milliseconds,
    required int dropped,
  }) {
    if (frames + dropped < enough) return null;
    if (_settling) {
      _settling = false;
      return null;
    }
    if (!sharp) {
      if (_ruledOut || known == PictureKnown.weak) return null;
      _good = milliseconds <= toSpare && dropped == 0 ? _good + 1 : 0;
      if (_good < 2) return null;
      startAfresh();
      sharp = true;
      return PictureVerdict.tryIt;
    }
    // Frames dropped while drawing was quick aren't the picture's doing.
    final bad = milliseconds > tooLong ||
        dropped > frames ||
        (dropped > 2 && milliseconds > tooLong * 2 / 3);
    _bad = bad ? _bad + 1 : 0;
    if (_bad >= 2 || milliseconds > farTooLong) {
      sharp = false;
      _ruledOut = true;
      _good = _bad = 0;
      return PictureVerdict.tooMuch;
    }
    if (bad) return null;
    if (++_good < 15 || _told) return null;
    _told = true;
    return PictureVerdict.keepsUp;
  }
}
