import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/new_episode_watch.dart';
import 'package:flutter_client/services/saved_movies_service.dart';
import 'package:flutter_client/services/sync/sync_bridge.dart';
import 'package:flutter_client/services/sync/sync_data.dart';
import 'package:flutter_client/services/sync/sync_ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Movie show(String id) => Movie(
      id: id,
      title: 'Show $id',
      year: 2026,
      rating: '8',
      voteCount: 1,
      description: '',
      type: 'tv',
      inCinemas: false,
    );

/// A series watched to its latest episode keeps which episodes were
/// watched (Harry Potter, 1 Jan 2027: both came back unwatched).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final history = SavedMoviesService();
  final watch = NewEpisodeWatch();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SyncLedger().reset();
    watch.reset();
    await history.init();
    await watch.init();
  });

  Future<void> watchTwo(String id) async {
    await history.addToHistory(show(id), season: 1, episode: 1, progress: 1.0);
    await history.addToHistory(show(id), season: 1, episode: 2, progress: 1.0);
    await history.saveEpisodeLength(id, 1, 2, const Duration(minutes: 55));
  }

  test('finished: off Continue Watching, its episodes still watched', () async {
    await watchTwo('9');
    await history.removeFromHistory('9', type: 'tv', watched: true);
    expect(history.getMovieFromHistory('9', type: 'tv'), isNull);
    expect(history.getEpisodeProgress('9', 1, 1), 1.0);
    expect(history.getEpisodeProgress('9', 1, 2), 1.0);
    expect(history.getEpisodeMinutes('9', 1, 2), 55);
    // And after a restart.
    await history.flush();
    await history.init();
    expect(history.getEpisodeProgress('9', 1, 2), 1.0);
  });

  test('removed by the viewer: its episodes go, as before', () async {
    await watchTwo('9');
    await history.removeFromHistory('9', type: 'tv');
    expect(history.getEpisodeProgress('9', 1, 1), isNull);
  });

  test('a sync keeps them too, whatever the other device had', () async {
    await watchTwo('9');
    // Another device, as it was before the last episode was finished.
    final other = await SyncBridge.gather();
    await history.removeFromHistory('9', type: 'tv', watched: true);
    final merged = SyncData.merge([await SyncBridge.gather(), other],
        now: SyncLedger().now());
    expect(SyncData.isRemoved(merged['history']['tv_9']!), isTrue);
    expect({for (final e in merged.live('episodes')) e.key},
        {'tv_9_1_1', 'tv_9_1_2'});
    await SyncBridge.apply(merged);
    expect(history.getEpisodeProgress('9', 1, 1), 1.0);
  });

  test('marks lost to an older version come back, through a sync', () async {
    await watchTwo('9');
    await history.removeFromHistory('9', type: 'tv'); // as it used to
    await watch.remember(show('9'), season: 1, episode: 2);
    watch.restoreLostMarks();
    expect(history.getEpisodeProgress('9', 1, 1), 1.0);
    expect(history.getEpisodeProgress('9', 1, 2), 1.0);
    expect(history.getEpisodeProgress('9', 1, 3), isNull);
    expect(history.getMovieFromHistory('9', type: 'tv'), isNull);

    final merged =
        SyncData.merge([await SyncBridge.gather()], now: SyncLedger().now());
    expect({for (final e in merged.live('episodes')) e.key},
        {'tv_9_1_1', 'tv_9_1_2'});
  });

  test('a series with marks of its own is left as it is', () async {
    await history.addToHistory(show('9'), season: 1, episode: 5, progress: 1.0);
    await history.removeFromHistory('9', type: 'tv', watched: true);
    await watch.remember(show('9'), season: 1, episode: 5);
    watch.restoreLostMarks();
    expect(history.getEpisodeProgress('9', 1, 5), 1.0);
    expect(history.getEpisodeProgress('9', 1, 4), isNull);
  });
}
