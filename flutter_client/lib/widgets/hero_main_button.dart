import 'package:flutter/material.dart';

import '../models/movie.dart';
import '../services/feature_flags_service.dart';
import '../services/quick_play_state.dart';
import '../services/saved_movies_service.dart';

/// [movie] as Continue Watching has it, when its slide in the home's
/// slideshow offers Resume: it's being watched (by the same rule as its
/// card's play button there) and playback isn't hidden. Else null.
Movie? heroResumable(Movie movie) {
  if (FeatureFlagsService().hidePlayback.value) return null;
  final saved =
      SavedMoviesService().getMovieFromHistory(movie.id, type: movie.type);
  return saved == null || (saved.progress ?? 0) >= 0.95 ? null : saved;
}

/// What [heroResumable] goes by: a slide's buttons rebuild on these.
final Listenable heroResumeChanges = Listenable.merge([
  SavedMoviesService(),
  FeatureFlagsService().hidePlayback,
]);

/// The white pill of the home slideshow's slides, phone and wide alike:
/// More Info, or Resume for a title being watched ([resume]), which goes
/// straight into the player as Continue Watching's play button does
/// (quickPlay) — with a loading ring for its icon while it starts, when
/// pressing it again gives up.
class HeroMainButton extends StatelessWidget {
  final Movie movie;
  final bool resume;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool autofocus;

  const HeroMainButton({
    super.key,
    required this.movie,
    required this.resume,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      focusNode: focusNode,
      autofocus: autofocus,
      onPressed: onPressed,
      icon: resume
          ? ValueListenableBuilder<String?>(
              valueListenable: quickPlayStarting,
              builder: (context, starting, _) => SizedBox.square(
                dimension: 26,
                child: starting == movie.storageKey
                    ? const Padding(
                        padding: EdgeInsets.all(3),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.black,
                        size: 26,
                      ),
              ),
            )
          : const Icon(
              Icons.info_outline_rounded,
              color: Colors.black,
              size: 26,
            ),
      label: Text(resume ? 'Resume' : 'More Info'),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 32),
        fixedSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
