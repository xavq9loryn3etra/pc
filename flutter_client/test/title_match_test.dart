import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/tmdb_service.dart';
import 'package:flutter_client/services/torrent/stream_resolver.dart';
import 'package:flutter_client/services/torrent/title_match.dart';
import 'package:flutter_client/services/torrent/torrent_index_service.dart';
import 'package:flutter_test/flutter_test.dart';

bool fits(String name, String title, int year, [List<String> others = const []]) =>
    TitleMatch.matches(name, [title, ...others], year);

void main() {
  group('The Man with the Bag, real copy names', () {
    const others = [
      'Missione: salvare il Natale',
      'Человек с мешком',
      'Santův pytel dárků',
      'Missão: Resgate de Natal',
      'En busca del saco mágico',
    ];
    bool bag(String name) => fits(name, 'The Man with the Bag', 2026, others);

    test('its own, in any language it goes by', () {
      for (final name in [
        'The.Man.with.the.Bag.2026.1080p.WEBRip.10Bit.DDP5.1.x265-NeoNoir',
        'www.1TamilMV.money - The Man with the Bag (2026) HQ HDRip - 1080p',
        'Человек с мешком [2026 WEB-DL 1080p] Dub (WinMedia)',
        'The Man with the Bag2026-1080p-H265-Dual 6ch-AMZN-IATMG',
        'Santuv pytel darku (2026)(CZ)[1080p]',
        'Missione.salvare.il.Natale.2026.iTA-ENG.WEBDL.2160p.HEVC',
        'Missao Resgate de Natal 2026 WEB-DL 1080p x264 DUAL 5.1',
        'En Busca Del Saco Mágico Castellano-Ingles-Subt H264 BDRip HD 1080p',
      ]) {
        expect(bag(name), isTrue, reason: name);
      }
    });

    test('not another film', () {
      for (final name in [
        'The.Man.with.the.Golden.Gun.1974.1080p.BluRay',
        'Violent.Night.2.2026.1080p.WEB-DL',
        'The Man 2026 1080p WEBRip',
      ]) {
        expect(bag(name), isFalse, reason: name);
      }
    });
  });

  test('written as release names write them', () {
    expect(fits('Spiderman.No.Way.Home.2021.1080p', 'Spider-Man: No Way Home', 2021), isTrue);
    expect(fits('Back to the Future 2 1989', 'Back to the Future Part II', 1989), isTrue);
    expect(fits('Oceans.11.2001.720p', "Ocean's Eleven", 2001), isTrue);
    expect(fits('Fast.and.Furious.2009', 'Fast & Furious', 2009), isTrue);
    expect(fits('Amelie.2001.1080p', 'Amélie', 2001), isTrue);
    expect(fits('Maedchen.in.Uniform.1931', 'Mädchen in Uniform', 1931), isTrue);
    expect(fits('WALL-E.2008.1080p', 'WALL·E', 2008), isTrue);
    expect(fits('Thor.4.Love.and.Thunder.2022', 'Thor: Love and Thunder', 2022), isTrue);
    expect(fits('Birds.of.Prey.2020.1080p',
        'Birds of Prey (and the Fantabulous Emancipation of One Harley Quinn)', 2020), isTrue);
    expect(
        fits('Dr.Strangelove.1964.1080p',
            'Dr. Strangelove or: How I Learned to Stop Worrying and Love the Bomb', 1964),
        isTrue);
    expect(fits('[Group] 千と千尋の神隠し (2001) [1080p]', 'Spirited Away', 2001, ['千と千尋の神隠し']), isTrue);
  });

  test('not inside another word, nor by the year alone', () {
    expect(fits('Aliens.1986.1080p', 'Alien', 1979), isFalse);
    expect(fits('Split.2016.1080p', 'It', 2017), isFalse);
    expect(fits('Hope.2026.1080p.WEB', 'Mutiny', 2026), isFalse);
    expect(fits('Mission.1986.1080p', 'Mission: Impossible - Fallout', 2018), isFalse);
  });

  group('in the list of copies', () {
    final inception = Movie(
      id: '27205', title: 'Inception', year: 2010, rating: '8.8',
      voteCount: 1, description: '', type: 'movie', inCinemas: false,
    );
    TorrentStream copy(String title) => TorrentStream(
        infoHash: '0' * 40, title: title, name: title.split('\n').first);

    test("a collection counts by its file's name", () {
      expect(
          StreamResolver.namesTitle(
              copy('The Christopher Nolan Collection (2000-2023)\n'
                  'Inception.2010.1080p.mkv\n👤 12 💾 2 GB ⚙️ X'),
              inception, const []),
          isTrue);
    });
    test('unjudged while its other titles are unknown', () {
      final s = copy('Начало 2010 1080p\n👤 12 💾 2 GB ⚙️ X');
      expect(StreamResolver.namesTitle(s, inception, null), isTrue);
      expect(StreamResolver.namesTitle(s, inception, const []), isFalse);
      expect(StreamResolver.namesTitle(s, inception, const ['Начало']), isTrue);
    });
  });

  test("TMDB's titles are all read", () {
    expect(
        TMDBService.otherTitlesIn({
          'title': 'The Man with the Bag',
          'original_title': 'The Man with the Bag',
          'alternative_titles': {
            'titles': [
              {'iso_3166_1': 'IT', 'title': 'Missione: salvare il Natale'}
            ]
          },
          'translations': {
            'translations': [
              {'data': {'title': 'Человек с мешком'}},
              {'data': {'title': ''}},
            ]
          },
        }),
        ['The Man with the Bag', 'Missione: salvare il Natale', 'Человек с мешком']);
  });
}
