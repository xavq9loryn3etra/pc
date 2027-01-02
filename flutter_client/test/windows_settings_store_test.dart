import 'dart:convert';
import 'dart:io';

import 'package:flutter_client/services/windows_settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late Directory folder;
  late File file;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('popcorn_settings_');
    file = File('${folder.path}${Platform.pathSeparator}shared_preferences.json');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  WindowsSettingsStore store() => WindowsSettingsStore(() async => folder.path);
  Map<String, dynamic> onDisk() =>
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

  test('reads what shared_preferences wrote, and writes it the same', () async {
    file.writeAsStringSync(jsonEncode({
      'flutter.name': 'සිංහල "x"',
      'flutter.list': ['a', 'b'],
      'flutter.count': 3,
      'flutter.ratio': 0.5,
      'flutter.on': true,
      'other.key': 'kept',
    }));
    SharedPreferences.resetStatic();
    final it = store();
    SharedPreferencesStorePlatform.instance = it;
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('name'), 'සිංහල "x"');
    expect(prefs.getStringList('list'), ['a', 'b']);
    expect(prefs.getInt('count'), 3);
    expect(prefs.getDouble('ratio'), 0.5);
    expect(prefs.getBool('on'), true);

    await prefs.setStringList('list', ['c']);
    await prefs.remove('count');
    await it.flush();
    expect(onDisk(), {
      'flutter.name': 'සිංහල "x"',
      'flutter.list': ['c'],
      'flutter.ratio': 0.5,
      'flutter.on': true,
      'other.key': 'kept',
    });
  });

  test('saves made together all reach the disk, the last one last', () async {
    final it = store();
    for (var i = 0; i < 200; i++) {
      it.setValue('Int', 'flutter.n', i);
      it.setValue('Int', 'flutter.k$i', i);
      if (i % 50 == 0) await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await it.setValue('String', 'flutter.last', 'x');
    expect((await it.getAll())['flutter.n'], 199);
    await it.flush();
    expect(onDisk().length, 202);
    expect(onDisk()['flutter.n'], 199);
    expect(folder.listSync().length, 1);
  });

  test('a save made while one is being written is written after it', () async {
    final it = store();
    await it.setValue('String', 'flutter.a', 'x' * 2000000);
    await it.setValue('String', 'flutter.a', 'short');
    await it.flush();
    expect(onDisk(), {'flutter.a': 'short'});
  });

  test('an unreadable file throws, and reads again once moved aside', () async {
    file.writeAsStringSync('{"flutter.a": "cut sh');
    final it = store();
    await expectLater(it.getAll(), throwsFormatException);
    file.renameSync('${file.path}.bak');
    expect(await it.getAll(), isEmpty);
    await it.setValue('Bool', 'flutter.b', true);
    await it.flush();
    expect(onDisk(), {'flutter.b': true});
  });

  test('clear takes only what it is asked to', () async {
    final it = store();
    await it.setValue('Int', 'flutter.a', 1);
    await it.setValue('Int', 'other.b', 2);
    await it.clear();
    await it.flush();
    expect(onDisk(), {'other.b': 2});
  });
}
