import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Where shared_preferences keeps the settings on Windows: the same file it
/// uses itself, written in the background.
///
/// Its own Windows code rewrites the whole file on the thread that draws,
/// at every save. With the lists, watch history and sync records in it
/// (388 KB on the owner's PC) each took some 11 ms, more than a frame, and
/// several come together as the home opens (2 Jan 2027).
///
/// Here a save counts at once for anything that reads it, and the writing
/// starts straight away in an isolate; saves made meanwhile go together
/// into the next one. The file is written beside the old one and then takes
/// its place, so ending the app midway can't leave half a file. [flush]
/// waits for it all to be on the disk, and closing the window does too.
class WindowsSettingsStore extends SharedPreferencesStorePlatform {
  WindowsSettingsStore(this._folder);

  /// The folder of the settings file, as shared_preferences has it.
  final Future<String?> Function() _folder;

  static WindowsSettingsStore? _installed;
  static const _prefix = 'flutter.';

  /// Takes shared_preferences' place. Before anything reads a setting.
  static void install(Future<String?> Function() folder) {
    if (!Platform.isWindows || _installed != null) return;
    final store = _installed = WindowsSettingsStore(folder);
    SharedPreferencesStorePlatform.instance = store;
    WidgetsBinding.instance.addObserver(_SaveOnExit(store));
  }

  /// Every save made so far is on the disk. Before ending the app by hand.
  static Future<void> flushAll() async => _installed?.flush();

  Map<String, Object>? _values;
  Future<Map<String, Object>>? _reading;
  File? _file;
  bool _changed = false;
  Future<void>? _writing;

  Future<Map<String, Object>> _read() async {
    final values = _values;
    if (values != null) return values;
    try {
      return await (_reading ??= _readFile());
    } finally {
      // Read again next time if it failed (see _recoverCorruptPrefs).
      _reading = null;
    }
  }

  Future<Map<String, Object>> _readFile() async {
    final folder = await _folder();
    var values = <String, Object>{};
    if (folder != null) {
      final file = _file =
          File('$folder${Platform.pathSeparator}shared_preferences.json');
      if (await file.exists()) {
        final text = await file.readAsString();
        if (text.isNotEmpty) {
          final json = jsonDecode(text);
          if (json is Map) values = json.cast<String, Object>();
        }
      }
    }
    return _values = values;
  }

  void _save() {
    _changed = true;
    _writing ??= _write().whenComplete(() => _writing = null);
  }

  Future<void> _write() async {
    while (_changed) {
      _changed = false;
      final file = _file;
      if (file == null) return;
      // A copy: the isolate's start reads it while saves go on. Shallow:
      // what's in it is never changed in place.
      final values = Map<String, Object>.of(_values!);
      final path = file.path;
      try {
        await Isolate.run(() => _writeFile(path, values));
      } catch (e) {
        debugPrint('Error saving the settings: $e');
      }
    }
  }

  static void _writeFile(String path, Map<String, Object> values) {
    final text = jsonEncode(values);
    final next = File('$path.new');
    try {
      next.parent.createSync(recursive: true);
      next.writeAsStringSync(text, flush: true);
      next.renameSync(path);
    } on FileSystemException {
      // Something else (a virus scanner, say) has the file open and it
      // can't be replaced: written over, as shared_preferences does.
      File(path).writeAsStringSync(text, flush: true);
    }
  }

  Future<void> flush() async {
    while (_writing != null) {
      await _writing;
    }
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final values = await _read();
    values[key] = value is List ? List<String>.of(value.cast()) : value;
    _save();
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    final values = await _read();
    if (values.remove(key) != null) _save();
    return true;
  }

  bool _matches(String key, PreferencesFilter filter) =>
      key.startsWith(filter.prefix) &&
      (filter.allowList?.contains(key) ?? true);

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final values = await _read();
    values.removeWhere((key, _) => _matches(key, parameters.filter));
    _save();
    return true;
  }

  @override
  Future<bool> clearWithPrefix(String prefix) => clearWithParameters(
      ClearParameters(filter: PreferencesFilter(prefix: prefix)));

  @override
  Future<bool> clear() => clearWithPrefix(_prefix);

  @override
  Future<Map<String, Object>> getAllWithParameters(
      GetAllParameters parameters) async {
    final values = await _read();
    return {
      for (final e in values.entries)
        if (_matches(e.key, parameters.filter)) e.key: e.value,
    };
  }

  @override
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
          GetAllParameters(filter: PreferencesFilter(prefix: prefix)));

  @override
  Future<Map<String, Object>> getAll() => getAllWithPrefix(_prefix);
}

/// Closing the window waits (briefly) for the last save.
class _SaveOnExit with WidgetsBindingObserver {
  _SaveOnExit(this._store);

  final WindowsSettingsStore _store;

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await _store.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    return AppExitResponse.exit;
  }
}
