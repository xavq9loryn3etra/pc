import 'package:flutter_client/services/episode_numbering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime day(String d) => DateTime.parse(d);

  // A show IMDb splits 3 + 3, aired weekly from 1 January.
  final imdb = <ImdbEpisode>[
    for (var i = 0; i < 6; i++)
      (
        season: i < 3 ? 1 : 2,
        episode: i < 3 ? i + 1 : i - 2,
        aired: day('2020-01-01').add(Duration(days: 7 * i)),
        name: null,
      ),
  ];

  test('the same numbers when IMDb has them airing then', () {
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 2, episode: 1, position: 3, aired: day('2020-01-22')),
      (2, 1),
    );
  });

  test("TMDB's other split: matched by place in the run", () {
    // TMDB splits it 2 + 4: its S2E1 is the third episode, IMDb's S1E3.
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 2, episode: 1, position: 2, aired: day('2020-01-15')),
      (1, 3),
    );
  });

  test('One Piece style: TMDB numbers episodes across the whole run', () {
    // TMDB's season 2 starts at episode 4, numbered 4.
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 2, episode: 4, position: 3, aired: day('2020-01-22')),
      (2, 1),
    );
  });

  test('a day off still counts (time zones)', () {
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 2, episode: 1, position: 2, aired: day('2020-01-16')),
      (1, 3),
    );
  });

  test('place off but the air date known: the episode aired that day', () {
    // A missing episode on one side shifts the count by one.
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 2, episode: 3, position: 5, aired: day('2020-01-29')),
      (2, 2),
    );
  });

  test('nothing matching: null (the numbers stay as they were)', () {
    expect(
      EpisodeNumbering.matchEpisode(imdb,
          season: 5, episode: 1, position: 40, aired: day('2024-06-01')),
      isNull,
    );
  });

  group('a show TMDB lists on its own, IMDb as a season', () {
    // Goosebumps (2023) on IMDb: season 1 weekly from October 2023,
    // season 2 (TMDB's own show "Goosebumps: The Vanishing") all on
    // 10 January 2025.
    const vanishing = [
      'Stay Out of the Basement (1)',
      'Stay Out of the Basement (2)',
      'The Haunted Car',
      'Monster Blood',
      'The Boy Who Cried Monster',
      'The Girl Next Door',
      'Welcome to Camp Nightmare',
      'Invasion of the Body Squeezers',
    ];
    final goosebumps = <ImdbEpisode>[
      for (var i = 0; i < 10; i++)
        (
          season: 1,
          episode: i + 1,
          aired: day('2023-10-13').add(Duration(days: 7 * i)),
          name: 'Season one episode ${i + 1}',
        ),
      for (var i = 0; i < 8; i++)
        (
          season: 2,
          episode: i + 1,
          aired: day('2025-01-10T11:00:00Z'),
          name: vanishing[i],
        ),
    ];
    final tmdb = <TitledEpisode>[
      for (final n in vanishing) (name: n, aired: day('2025-01-10')),
    ];

    test('its episodes found by title and day', () {
      expect(EpisodeNumbering.matchingEpisodes(tmdb, goosebumps), 8);
    });

    test('each episode its own, though all aired one day', () {
      for (var i = 0; i < 8; i++) {
        expect(
          EpisodeNumbering.matchEpisode(goosebumps,
              season: 1,
              episode: i + 1,
              position: i,
              aired: day('2025-01-10'),
              name: vanishing[i]),
          (2, i + 1),
        );
      }
    });

    test('the same titles another year: not this show', () {
      final otherYear = <TitledEpisode>[
        for (final n in vanishing) (name: n, aired: day('1996-03-01')),
      ];
      expect(EpisodeNumbering.matchingEpisodes(otherYear, goosebumps), 0);
    });

    test('one title in common is not enough', () {
      final other = <TitledEpisode>[
        (name: 'Monster Blood', aired: day('2025-01-10')),
        for (var i = 0; i < 7; i++)
          (name: 'Something else $i', aired: day('2025-01-10')),
      ];
      expect(EpisodeNumbering.matchingEpisodes(other, goosebumps), 0);
    });

    test('"Episode 1" titles never match', () {
      final plain = <ImdbEpisode>[
        for (var i = 0; i < 4; i++)
          (
            season: 1,
            episode: i + 1,
            aired: day('2025-01-10'),
            name: 'Episode ${i + 1}',
          ),
      ];
      final tmdbPlain = <TitledEpisode>[
        for (var i = 0; i < 4; i++)
          (name: 'Episode ${i + 1}', aired: day('2025-01-10')),
      ];
      expect(EpisodeNumbering.matchingEpisodes(tmdbPlain, plain), 0);
    });
  });
}
