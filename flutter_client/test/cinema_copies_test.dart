import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/torrent/stream_resolver.dart';
import 'package:flutter_client/services/torrent/torrent_index_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which copies count as good while a film is only in cinemas: names from
/// Avengers: Doomsday's list, 16 days after it opened.
void main() {
  final film = Movie(
    id: '1',
    title: 'Avengers: Doomsday',
    year: 2026,
    rating: '0',
    voteCount: 0,
    description: '',
    type: 'movie',
    inCinemas: true,
  );
  bool good(String name) => StreamResolver.isHomeRelease(
      TorrentStream(infoHash: 'a', title: name, name: name), film);

  test('copied from a web release or the cinemas\' own file', () {
    expect(good('Avengers Doomsday 2026 1080p WEBRip x264 - RMXG'), isTrue);
    expect(good('Avengers.Doomsday.2026.1080p.DCPRIP.x264-DKS'), isTrue);
    expect(good('Avengers Doomsday 2026 1080p DCP-Rip'), isTrue);
    expect(good('Avengers Doomsday 2026 1080p DCP Rip'), isTrue);
  });

  test('a name that says nothing of where it came from is not enough', () {
    expect(good('Avengers Doomsday (2026) (1080P) - V3'), isFalse);
    expect(good('Avengers.Doomsday.2026.1080p.H264.AC3'), isFalse);
    expect(good('Avengers.Doomsday.2026.1080p.10bit.HDRip.x265-ASP'), isFalse);
  });

  test('burnt-in subtitles still rule a DCPRip out', () {
    const name = 'AVENGERS: DOOMSDAY (2026) HC DCPRip AAC5 1';
    expect(
        StreamResolver.isHardCoded(
            TorrentStream(infoHash: 'a', title: name, name: name), film),
        isTrue);
  });
}
