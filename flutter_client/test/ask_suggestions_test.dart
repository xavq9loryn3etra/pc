import 'dart:convert';

import 'package:flutter_client/enums/app_mode.dart';
import 'package:flutter_client/services/ai_service.dart';
import 'package:flutter_client/services/ask_suggestions.dart';
import 'package:flutter_client/services/gemini_key_service.dart';
import 'package:flutter_client/services/sync/sync_bridge.dart';
import 'package:flutter_client/services/sync/sync_ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _popcorn = [
  'A cosy heist movie',
  'Something like Dark',
  'A Korean thriller',
  'A Friday night comedy'
];
const _ramen = [
  'A cosy anime',
  'Something like Naruto',
  'A short anime film',
  'A sports anime'
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var calls = 0;
  var today = DateTime(2026, 12, 2, 9);

  Future<void> start(Map<String, Object> prefs, {String? key}) async {
    SharedPreferences.setMockInitialValues({
      ...prefs,
      if (key != null) GeminiKeyService.prefsKey: key,
    });
    await GeminiKeyService().init();
    await AskSuggestions().init(listenForKey: false);
    AskSuggestions().debugReset();
    calls = 0;
    AskSuggestions().debugNow = () => today;
    AskSuggestions().debugGenerate = (yesterday) async {
      calls++;
      return (popcorn: _popcorn, ramen: _ramen);
    };
  }

  String stored(String day, List<String> p, List<String> r) =>
      jsonEncode({'day': day, 'popcorn': p, 'ramen': r});

  test('no key: the fixed four, and Gemini is never asked', () async {
    await start({});
    await AskSuggestions().refresh();
    expect(calls, 0);
    expect(AskSuggestions().forMode(AppMode.movies), isNull);
  });

  test("a new day: today's made, stored and marked for sync", () async {
    today = DateTime(2026, 12, 2, 9);
    await start({
      AskSuggestions.prefsKey: stored('2026-12-01',
          ['Old 1', 'Old 2', 'Old 3', 'Old 4'], ['R 1', 'R 2', 'R 3', 'R 4']),
    }, key: 'k');
    // Yesterday's until today's are in.
    expect(AskSuggestions().forMode(AppMode.movies)!.first, 'Old 1');
    final before = SyncLedger().changedAt('settings', AskSuggestions.prefsKey);
    await AskSuggestions().refresh();
    expect(calls, 1);
    expect(AskSuggestions().forMode(AppMode.movies), _popcorn);
    expect(AskSuggestions().forMode(AppMode.anime), _ramen);
    expect(SyncLedger().changedAt('settings', AskSuggestions.prefsKey),
        isNot(before));
    expect(SyncBridge.isSyncedSetting(AskSuggestions.prefsKey), isTrue);
  });

  test("today's already in (another device made them): kept", () async {
    today = DateTime(2026, 12, 3, 9);
    await start({
      AskSuggestions.prefsKey: stored('2026-12-03', _popcorn, _ramen),
    }, key: 'k');
    await AskSuggestions().refresh();
    expect(calls, 0);
  });

  test('Gemini gives nothing: the last ones stay', () async {
    today = DateTime(2026, 12, 4, 9);
    await start({
      AskSuggestions.prefsKey: stored('2026-12-03', _popcorn, _ramen),
    }, key: 'k');
    AskSuggestions().debugGenerate = (_) async => null;
    await AskSuggestions().refresh();
    expect(AskSuggestions().forMode(AppMode.movies), _popcorn);
  });

  test("the model's reply is tidied, and needs four of each", () {
    final ok = AiService.parseDailyExamples('''```json
{"popcorn": ["a feel-good film for Sunday.", "Something like \\"Dark\\"", "A Korean thriller — twisty", "A Friday night comedy", "extra"],
 "ramen": ["A cosy anime", "Something like Naruto", "A short anime film", "A sports anime"]}
```''');
    expect(ok!.popcorn, [
      'A feel-good film for Sunday',
      'Something like Dark',
      'A Korean thriller, twisty',
      'A Friday night comedy',
    ]);
    expect(AiService.parseDailyExamples('{"popcorn": ["one"], "ramen": []}'),
        isNull);
    expect(AiService.parseDailyExamples('not json'), isNull);
  });
}
