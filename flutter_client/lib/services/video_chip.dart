import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tv_device.dart';

/// Whether the video chip puts the film's picture on screen itself, as
/// Netflix does (mpv `vo=mediacodec_embed`, `hwdec=mediacodec`), instead
/// of today's way: the chip decodes, then every frame is copied back and
/// redrawn by mpv (`vo=gpu`), which is heavy on weak TVs.
///
/// TVs only for now (owner, 12 Dec 2026: TVs first). Phones keep today's
/// way; `--dart-define=VIDEO_CHIP=on` (or `off`) forces it either way on
/// any Android device, for measuring — never in real builds.
///
/// It falls back to today's way by itself, and stays there on that device
/// for the rest of the app's version (a new version tries again):
///  * when the chip can't decode a film (mpv decodes it on the processor,
///    `hwdec-current` = no, and nothing would show): switched over during
///    that film ([fallBack]);
///  * when the app stopped while a film played this way (a crash in the
///    video chain): noticed on the next film ([started] / [ended]).
class VideoChip {
  VideoChip._();

  static const _test = String.fromEnvironment('VIDEO_CHIP');
  static const _offKey = 'video_chip_off';
  static const _tryingKey = 'video_chip_trying';

  static String? _version;
  static bool _offForVersion = false;

  /// Read at start-up (main.dart), so the player can decide at once.
  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    try {
      final info = await PackageInfo.fromPlatform();
      _version = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    // A film played this way when the app last stopped, and never ended:
    // the chip's way may have brought it down.
    if (_version != null && prefs.getString(_tryingKey) == _version) {
      debugPrint('[video] chip: the app stopped during a film last time; '
          'today\'s way for this version');
      await prefs.setString(_offKey, _version!);
    }
    await prefs.remove(_tryingKey);
    _offForVersion = _version != null && prefs.getString(_offKey) == _version;
  }

  /// Whether the next film plays the chip's way.
  static bool get wanted {
    if (!Platform.isAndroid) return false;
    if (_test == 'on') return true;
    if (_test == 'off') return false;
    return TvDevice.isTv && !_offForVersion;
  }

  /// The player's video output, as decided by [wanted].
  static VideoControllerConfiguration configuration({required bool chip}) =>
      chip
          ? const VideoControllerConfiguration(
              vo: 'mediacodec_embed',
              hwdec: 'mediacodec',
            )
          : const VideoControllerConfiguration();

  /// A film starts the chip's way: marked until [ended], so a crash is
  /// noticed at the next start-up (see [init]).
  static Future<void> started() async {
    if (_version == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tryingKey, _version!);
  }

  /// The player closed normally.
  static Future<void> ended() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tryingKey);
  }

  /// The chip couldn't decode this film: today's way from now on, this
  /// film included (switched while it plays) and for the rest of the
  /// version on this device. Returns whether it switched.
  static Future<bool> fallBack(Player player, String why) async {
    debugPrint('[video] chip: $why; switching to today\'s way');
    final mpv = player.platform;
    if (mpv is! NativePlayer) return false;
    try {
      // Never without the screen's surface: mpv's own output stops the
      // app then (an assertion on the window id, seen on the S10).
      final wid = await mpv.getProperty('wid');
      if (wid.isEmpty || wid == '0' || wid == '-1') {
        debugPrint('[video] chip: no surface yet; not switching now');
        return false;
      }
      // As media_kit itself changes the output: nothing first, then the
      // decoder, then the new output on the same surface, then a seek to
      // where it was so a picture comes at once.
      await mpv.setProperty('vo', 'null');
      await mpv.setProperty('hwdec', 'auto-safe');
      await mpv.setProperty('vo', 'gpu');
      await mpv.setProperty('vid', 'auto');
      await player.seek(player.state.position);
      if (_test != 'on' && _version != null) {
        _offForVersion = true;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_offKey, _version!);
      }
      return true;
    } catch (e) {
      debugPrint('[video] chip: switching failed: $e');
      return false;
    }
  }
}
