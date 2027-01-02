part of '../player_screen.dart';

/// Sinhala's size against English's: Noto Sans Sinhala's letters draw
/// much bigger than the app's English font's at the same size (measured at
/// 38: their body some 26 px tall against English's 19 px), so Sinhala
/// subtitles looked bigger than English ones (owner, 24 Nov 2026). At 0.8
/// they look the same size.
const double _sinhalaTextScale = 0.8;

/// The shown subtitles' timing: being checked (glowing blocks in their
/// place), known to fit, or none of the language's copies fits so far.
enum _SubtitleTiming { checking, ready, noFit }

extension _PlayerSubtitles on _PlayerScreenState {
  /// Subtitles just above the seek bar while the controls are up (they
  /// were under it), at the foot again once they're gone — moved smoothly.
  /// A menu open keeps the seek bar up, and them above it: they dropped
  /// under it there (owner, 24 Nov 2026).
  void _placeSubtitles() {
    var bottom = 24.0;
    if (_controlsVisible) {
      final box = _bottomBarKey.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize && box.attached) {
        final barTop = _topLeftInPlayer(box).dy;
        bottom = MediaQuery.sizeOf(context).height - barTop + 12;
      }
    }
    if ((bottom - _subtitleBottom.value).abs() < 1) return;
    _subtitleBottom.value = bottom;
    _videoKey.currentState?.setSubtitleViewPadding(
      EdgeInsets.fromLTRB(16, 0, 16, bottom),
      duration: const Duration(milliseconds: 250),
    );
  }

  TextStyle _subtitleStyle() {
    final track = _selectedSubtitle;
    final sinhala = track != null && _getLanguageName(track.lang) == 'Sinhala';
    return TextStyle(
      // Keep Sinhala punctuation and spaces in the same font as the words.
      fontFamily: sinhala ? 'NotoSansSinhala' : null,
      height: 1.4,
      // Sinhala a little smaller: see _sinhalaTextScale.
      fontSize: sinhala ? 38 * _sinhalaTextScale : 38,
      letterSpacing: 0,
      wordSpacing: 0,
      // Shown while paused too (owner, 24 Nov 2026), as on Netflix.
      color: Colors.white,
      fontWeight: TvDevice.isTv ? FontWeight.w500 : FontWeight.normal,
      backgroundColor: const Color(0xaa000000),
      fontFamilyFallback: ['NotoSansSinhala'],
    );
  }

  String _getLanguageName(String code) {
    final cleanCode = code.toLowerCase().trim();
    switch (cleanCode) {
      case 'eng':
      case 'en':
        return 'English';
      case 'spa':
      case 'es':
        return 'Spanish';
      case 'fre':
      case 'fra':
      case 'fr':
        return 'French';
      case 'ger':
      case 'deu':
      case 'de':
        return 'German';
      case 'ita':
      case 'it':
        return 'Italian';
      case 'por':
      case 'pt':
        return 'Portuguese';
      case 'rus':
      case 'ru':
        return 'Russian';
      case 'chi':
      case 'zho':
      case 'zh':
        return 'Chinese';
      case 'jpn':
      case 'ja':
        return 'Japanese';
      case 'ara':
      case 'ar':
        return 'Arabic';
      case 'tur':
      case 'tr':
        return 'Turkish';
      case 'dut':
      case 'nld':
      case 'nl':
        return 'Dutch';
      case 'swe':
      case 'sv':
        return 'Swedish';
      case 'nor':
      case 'no':
        return 'Norwegian';
      case 'dan':
      case 'da':
        return 'Danish';
      case 'fin':
      case 'fi':
        return 'Finnish';
      case 'pol':
      case 'pl':
        return 'Polish';
      case 'ind':
      case 'id':
        return 'Indonesian';
      case 'vie':
      case 'vi':
        return 'Vietnamese';
      case 'hin':
      case 'hi':
        return 'Hindi';
      case 'sin':
      case 'si':
        return 'Sinhala';
      case 'tam':
      case 'ta':
        return 'Tamil';
      case 'tel':
      case 'te':
        return 'Telugu';
      case 'mal':
      case 'ml':
        return 'Malayalam';
      case 'kan':
      case 'kn':
        return 'Kannada';
      case 'ben':
      case 'bn':
        return 'Bengali';
      case 'urd':
      case 'ur':
        return 'Urdu';
      case 'may':
      case 'msa':
      case 'ms':
        return 'Malay';
      case 'tha':
      case 'th':
        return 'Thai';
      case 'kor':
      case 'ko':
        return 'Korean';
      case 'per':
      case 'fas':
      case 'fa':
        return 'Persian';
      case 'heb':
      case 'he':
        return 'Hebrew';
      case 'ell':
      case 'gre':
      case 'el':
        return 'Greek';
      case 'pob':
      case 'pb':
        return 'Portuguese (Brazil)';
      case 'hrv':
      case 'scr':
      case 'hr':
        return 'Croatian';
      case 'alb':
      case 'sqi':
      case 'sq':
        return 'Albanian';
      case 'srp':
      case 'scc':
      case 'sr':
        return 'Serbian';
      case 'bos':
      case 'bs':
        return 'Bosnian';
      case 'slv':
      case 'sl':
        return 'Slovenian';
      case 'mac':
      case 'mkd':
      case 'mk':
        return 'Macedonian';
      case 'bul':
      case 'bg':
        return 'Bulgarian';
      case 'ron':
      case 'rum':
      case 'ro':
        return 'Romanian';
      case 'hun':
      case 'hu':
        return 'Hungarian';
      case 'ces':
      case 'cze':
      case 'cs':
        return 'Czech';
      case 'slk':
      case 'slo':
      case 'sk':
        return 'Slovak';
      case 'ukr':
      case 'uk':
        return 'Ukrainian';
      case 'est':
      case 'et':
        return 'Estonian';
      case 'lav':
      case 'lv':
        return 'Latvian';
      case 'lit':
      case 'lt':
        return 'Lithuanian';
      case 'ice':
      case 'isl':
      case 'is':
        return 'Icelandic';
      case 'cat':
      case 'ca':
        return 'Catalan';
      case 'baq':
      case 'eus':
      case 'eu':
        return 'Basque';
      case 'glg':
      case 'gl':
        return 'Galician';
      case 'geo':
      case 'kat':
      case 'ka':
        return 'Georgian';
      case 'arm':
      case 'hye':
      case 'hy':
        return 'Armenian';
      case 'aze':
      case 'az':
        return 'Azerbaijani';
      case 'kaz':
      case 'kk':
        return 'Kazakh';
      case 'uzb':
      case 'uz':
        return 'Uzbek';
      case 'tgl':
      case 'fil':
      case 'tl':
        return 'Filipino';
      case 'zht':
      case 'zhe':
        return 'Chinese (Traditional)';
      case 'spn':
      case 'ea':
        return 'Spanish (Latin America)';
      case 'nep':
      case 'ne':
        return 'Nepali';
      case 'mar':
      case 'mr':
        return 'Marathi';
      case 'pan':
      case 'pa':
        return 'Punjabi';
      case 'guj':
      case 'gu':
        return 'Gujarati';
      case 'swa':
      case 'sw':
        return 'Swahili';
      case 'afr':
      case 'af':
        return 'Afrikaans';
      case 'mon':
      case 'mn':
        return 'Mongolian';
      case 'khm':
      case 'km':
        return 'Khmer';
      case 'bur':
      case 'mya':
      case 'my':
        return 'Burmese';
      case 'lao':
      case 'lo':
        return 'Lao';
      case 'kur':
      case 'ku':
        return 'Kurdish';
      case 'pus':
      case 'ps':
        return 'Pashto';
      case 'amh':
      case 'am':
        return 'Amharic';
      default:
        return code.toUpperCase();
    }
  }

  /// Deletes the retimed subtitle files written to the temp folder (see
  /// _retimeFromReferences) and forgets them: they were for one file.
  void _discardRetimedFiles() {
    for (final path in [..._retimedPaths.values, ..._driftPaths.values]) {
      File(path).delete().ignore();
    }
    _retimedPaths.clear();
    _retimedMaps.clear();
    _driftPaths.clear();
    _driftPoints.clear();
    _slicePlans.clear();
    for (final path in _copySubtitlePaths) {
      File(path).delete().ignore();
      _subtitleTexts.remove(path);
    }
    _copySubtitlePaths.clear();
    _copySubtitlesFor = null;
  }

  /// The downloaded subtitles given to the player as files: see
  /// _subtitleFileFor.
  void _discardSubtitleFiles() {
    for (final path in _subtitleFiles.values) {
      File(path).delete().ignore();
    }
    _subtitleFiles.clear();
  }

  /// A download failed and its copy is set aside, or one is back: the next
  /// best shown meanwhile, or the better one again (see _copyRank).
  void _onSubtitleDownloadsChanged() {
    if (!mounted || _closing) return;
    unawaited(_rebuildAvailableSubtitles());
  }

  /// [track]'s download as a file here, for the player: given the address,
  /// it waits on a library that doesn't answer for minutes (see
  /// SubtitleDownloads). Throws when it can't be had.
  Future<String> _subtitleFileFor(SubtitleTrackData track) async {
    final url = track.url;
    if (!SubtitleDownloads.onWeb(url)) return url;
    final had = _subtitleFiles[url];
    if (had != null) return had;
    final text = await _subtitleDownloads.text(url);
    final temp = await getTemporaryDirectory();
    final path = '${temp.path}${Platform.pathSeparator}'
        'popcorn_sub_dl_${DateTime.now().microsecondsSinceEpoch}'
        '.${_subtitleExtension(text)}';
    await File(path).writeAsString(text);
    // (Written twice at once: the first is kept, as the player has it.)
    return _subtitleFiles.putIfAbsent(url, () => path);
  }

  static String _subtitleExtension(String text) => text.contains('[Events]')
      ? 'ass'
      : text.trimLeft().startsWith('WEBVTT')
          ? 'vtt'
          : 'srt';

  /// Everything learnt about subtitles' timing: it was for one file (another
  /// copy, or episode, is timed afresh). Called inside setState.
  void _forgetSubtitleTiming() {
    _discardRetimedFiles();
    _lineMatches.clear();
    _lineTimed.clear();
    _builtInLines.clear();
    _builtInSeen.clear();
    _builtInHeard.clear();
    _builtInNextCheck = Duration.zero;
    _builtInOff.clear();
    _builtInListens = 0;
    _builtInResync = null;
    _lineRef = null;
    _lastRefLine = '';
    _subtitleTimings.clear();
    _autoSynced.clear();
    _agreedAt.clear();
    _held.clear();
    _unsteady.clear();
    _answers.clear();
    _autoSyncTries.clear();
    _autoSyncSeen.clear();
    _heardStretches.clear();
    _heardRanges.clear();
    _listened.clear();
    _testedOn.clear();
    _watchedRanges.clear();
    _nextListenAt = Duration.zero;
    _noFitLanguage = null;
    _retimedWith.clear();
    _referenceTimed.clear();
    // Another video: subtitles that didn't fit the last may fit this one.
    _rejectedSubtitles.clear();
    _kindCache.clear();
    _earlyCache.clear();
    _conflictCache.clear();
    _cuesFailed.clear();
    _subtitleDownloads.startAfresh();
    _resyncing = null;
    _resyncKept = null;
    _distrusted.clear();
  }

  /// Before opening another copy of the same video (a quality switch, a
  /// reconnect): the old file's built-in tracks, and one picked from them,
  /// don't belong to the new file — each file's tracks are numbered afresh,
  /// so the old number could be another language there, or nothing. The
  /// viewer's language is kept (saved when they picked it), so the new
  /// file's track in it is picked once its tracks are read; a downloaded
  /// track stays on meanwhile. Called inside setState.
  void _forgetFileSubtitles() {
    _stopSinhala();
    _forgetSubtitleTiming();
    // Made for the old file isn't made for this one (its fingerprint is
    // looked up again once it plays).
    // (The old copy's own subtitle files went with it.)
    if (_selectedSubtitle case final s? when _cameWithCopy(s)) {
      _selectedSubtitle = null;
    }
    _externalSubtitles = [
      for (final s in _externalSubtitles)
        if (_cameWithCopy(s))
          ...const <SubtitleTrackData>[]
        else if (s.matchesFile)
          SubtitleTrackData(
            id: s.id,
            url: s.url,
            lang: s.lang,
            label: s.label,
            releaseName: s.releaseName,
            releaseGroup: s.releaseGroup,
          )
        else
          s,
    ];
    _embeddedSubtitles = [];
    _userPickedSubtitleForThisVideo = false;
    if (_selectedSubtitle?.isEmbedded ?? false) _selectedSubtitle = null;
    _availableSubtitles = [..._externalSubtitles];
  }

  static bool _isPictureSubtitle(String? codec) {
    final c = (codec ?? '').toLowerCase();
    return c.contains('pgs') ||
        c.contains('dvd_sub') ||
        c.contains('dvdsub') ||
        c.contains('vobsub') ||
        c.contains('dvb_sub') ||
        c.contains('dvbsub') ||
        c.contains('xsub');
  }

  /// The subtitle tracks the player was given from a download (sub-add:
  /// see _applySubtitleTrackToPlayer) — its id → the file's url. They're
  /// in its track list with the video's own, and media_kit doesn't tell
  /// them apart; mpv's own list does.
  Future<Map<String, String>> _addedSubtitleTracks() async {
    try {
      final raw =
          await (player.platform as NativePlayer).getProperty('track-list');
      final list = jsonDecode(raw);
      if (list is! List) return const {};
      return {
        for (final t in list)
          if (t is Map && t['type'] == 'sub' && t['external'] == true)
            '${t['id']}': '${t['external-filename'] ?? ''}',
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> _onMpvTracksChanged(Tracks tracks) async {
    if (!mounted) return;
    _scheduleAudioCheck();
    // Downloaded subtitles given to the player aren't the video's own:
    // they'd be listed twice, the second time as "Embedded in video" —
    // and picked first, as if made for it.
    final added = await _addedSubtitleTracks();
    if (!mounted) return;
    final embedded = <SubtitleTrackData>[];
    for (final s in tracks.subtitle) {
      if (s.id == 'no' || s.id == 'auto' || s.uri) continue;
      if (added.containsKey(s.id)) continue;
      // Picture subtitles (Blu-ray PGS, DVD VobSub, DVB) can't be shown:
      // the subtitles are drawn from mpv's text, and these have none.
      // Left out, so a text track or a downloaded one is picked instead.
      if (_isPictureSubtitle(s.codec)) continue;
      final lang = (s.language ?? '').trim();
      final title = (s.title ?? '').trim();
      if (lang.isEmpty && title.isEmpty) continue;
      embedded.add(SubtitleTrackData(
        id: 'embedded:${s.id}',
        url: s.id,
        lang: lang.isNotEmpty ? lang : title,
        label: title.isNotEmpty ? title : null,
        isEmbedded: true,
      ));
    }

    // Sort non-forced / full dialogue tracks ahead of forced / signs / SDH
    // tracks so auto-selection picks full dialogue first.
    int trackRank(SubtitleTrackData t) {
      final l = (t.label ?? '').toLowerCase();
      if (l.contains('forced') || l.contains('sign')) return 2;
      if (l.contains('sdh') || l.contains('cc')) return 1;
      return 0;
    }

    embedded.sort((a, b) => trackRank(a).compareTo(trackRank(b)));
    _embeddedSubtitles = embedded;
    BuiltInSubtitles.noteTracks(_currentStream.infoHash, embedded);
    await _rebuildAvailableSubtitles();
    unawaited(_followBuiltInLines());
  }

  /// The library didn't answer: asked again in a while. One failure used to
  /// leave the whole film without subtitles, and without a word.
  void _retrySubtitleList() {
    _subtitleListRetry?.cancel();
    _subtitleListTries++;
    final wait = Duration(seconds: math.min(5 * _subtitleListTries, 60));
    _subtitleListRetry = Timer(wait, () {
      if (mounted && !_closing) unawaited(_loadSubtitles());
    });
  }

  /// The list is on its way: the note says so if it takes long (see
  /// _subtitleActivityLabel), unless subtitles are off.
  Future<void> _noteSubtitleListAwaited() async {
    final prefs = await SharedPreferences.getInstance();
    final off =
        prefs.getString(_PlayerScreenState._subtitleLangPrefKey) == '';
    if (!mounted) return;
    final waiting = _isLoadingSubtitles ||
        (_subtitleListRetry?.isActive ?? false);
    if (waiting && !off) _updateState(() => _subtitleListAwaited = true);
  }

  Future<void> _loadSubtitles() async {
    _subtitleListRetry?.cancel();
    final imdbId = await _imdbShow();
    if (imdbId == null || imdbId.isEmpty) {
      print('Subtitle load skipped: No IMDB ID available.');
      return;
    }

    if (mounted) {
      _updateState(() => _isLoadingSubtitles = true);
      unawaited(_noteSubtitleListAwaited());
    }

    try {
      final isTv = widget.movie.type == 'tv';
      // (Subtitles made for this very file are looked for once the video
      // plays: see _fingerprintSubtitles.)
      final stream = _currentStream;
      final videoSizeBytes =
          TorrentDownloadRegistry.parseSizeBytes(stream.size);
      List<SubtitleTrackData> subs;
      final imdbEpisode = isTv ? await _imdbEpisode(imdbId) : null;
      if (!mounted) return;
      if (imdbEpisode != null) {
        subs = await SubtitleService().fetchSubtitles(
          imdbId,
          season: imdbEpisode.$1,
          episode: imdbEpisode.$2,
          videoSizeBytes: videoSizeBytes,
          filename: stream.name,
          orThrow: true,
        );
      } else {
        subs = await SubtitleService().fetchSubtitles(
          imdbId,
          videoSizeBytes: videoSizeBytes,
          filename: stream.name,
          orThrow: true,
        );
      }

      if (!mounted) return;
      // Not those named for another episode (uploaded under this one).
      if (imdbEpisode != null) {
        final wanted = [
          imdbEpisode,
          if (_currentSeason != null && _currentEpisode != null)
            (_currentSeason!, _currentEpisode!),
        ];
        final before = subs.length;
        subs = [
          for (final s in subs)
            if (!SubtitleService.namesAnotherEpisode(s, wanted)) s,
        ];
        if (subs.length < before) {
          print('[subtitles] ${before - subs.length} left out: named for '
              'another episode');
        }
      }
      // Made for the same release first (see rank): the language's first
      // is the one picked.
      subs = SubtitleService.rank(subs, '${stream.title}\n${stream.name}');
      print('[subtitles] ${subs.length} found');

      // Any found meanwhile by the file's fingerprint (see
      // _fingerprintSubtitles) kept, first: this list knows nothing of it.
      final exact = [
        for (final s in _externalSubtitles)
          if (s.matchesFile || _cameWithCopy(s)) s,
      ];
      final exactIds = {for (final s in exact) s.id};
      _externalSubtitles = [
        ...exact,
        for (final s in subs)
          if (!exactIds.contains(s.id)) s,
      ];
      _updateState(() {
        _isLoadingSubtitles = false;
        _subtitleListAwaited = false;
        _subtitleListTries = 0;
      });
      await _rebuildAvailableSubtitles();
      // (After a switch of copy, its video may have started before the
      // player knew it by name.)
      if (mounted && !_isMediaOpening) unawaited(_loadCopySubtitles());
    } catch (e) {
      print('Error loading subtitles: $e');
      if (mounted) {
        _updateState(() => _isLoadingSubtitles = false);
        _retrySubtitleList();
      }
    }
  }

  /// The episode playing in IMDb's numbering, which the subtitle finder
  /// (OpenSubtitles) goes by, like the stream finders — for long anime it
  /// isn't TMDB's, shown in the app (One Piece: TMDB's season 12 episode
  /// 408 is IMDb's season 13 episode 27). Asked by TMDB's numbers, it found
  /// nothing or another episode's: no subtitles, so no Sinhala either.
  /// Null without a season and episode.
  /// The title's IMDb id, which the subtitle finder goes by: for a show
  /// TMDB has none for, the IMDb show found holding its episodes
  /// (Goosebumps: The Vanishing is IMDb's Goosebumps season 2: see
  /// EpisodeNumbering.imdbShowFor). Null when there's none.
  Future<String?> _imdbShow() async {
    final own = widget.details.imdbId ?? widget.movie.imdbId;
    if ((own != null && own.isNotEmpty) || widget.movie.type != 'tv') {
      return own;
    }
    return EpisodeNumbering().imdbShowFor(widget.details.id);
  }

  Future<(int, int)?> _imdbEpisode(String imdbId) async {
    final season = _currentSeason;
    final episode = _currentEpisode;
    if (season == null || episode == null) return null;
    return EpisodeNumbering().toImdb(
      imdbId: imdbId,
      tmdbId: widget.details.id,
      season: season,
      episode: episode,
    );
  }

  /// Subtitles made for this very file — found by its fingerprint (its size
  /// and first and last 64 KB) — added to the list, first: they're in time
  /// with it from the start, so one in the language being watched is
  /// switched to at once (see _rebuildAvailableSubtitles). Looked for as
  /// soon as the video plays, not before: on a torrent, reading the file's
  /// end has the engine fetch it first, which slowed starting (the subtitle
  /// list waited on it). Its two 64 KB reads never take over playback's
  /// (the engine's serve_range).
  Future<void> _fingerprintSubtitles() async {
    final url = _streamUrl;
    if (url.isEmpty || _fingerprinted == url) return;
    _fingerprinted = url;
    final imdbId = await _imdbShow();
    if (imdbId == null || !mounted || _streamUrl != url) return;
    final fingerprint = await SubtitleService().videoFingerprint(url);
    if (!mounted || _streamUrl != url) return;
    if (fingerprint == null) {
      print('[subtitles] no fingerprint');
      return;
    }
    final isTv = widget.movie.type == 'tv';
    final imdbEpisode = isTv ? await _imdbEpisode(imdbId) : null;
    if (!mounted || _streamUrl != url) return;
    final found = await SubtitleService().fetchSubtitles(
      imdbId,
      season: imdbEpisode?.$1,
      episode: imdbEpisode?.$2,
      videoSizeBytes: fingerprint.size,
      filename: _currentStream.name,
      videoHash: fingerprint.hash,
    );
    final exact = found.where((s) => s.matchesFile).toList();
    print('[subtitles] fingerprint ${fingerprint.hash}: '
        '${exact.length} made for this file');
    // Subtitles made for this very file named for a recording with them
    // burnt into the picture: so is this one, whatever its own name says
    // (Kraven the Hunter's GalaxyRG copy, with Arabic in the picture: an
    // English and a Bulgarian "…HC.WebRip…" were made for it). Played
    // after the other copies of its quality from now on.
    final hardCoded = exact
        .where((s) => SubtitleService.namesHardCoded(s.releaseName ?? ''))
        .toList();
    if (hardCoded.isNotEmpty && _currentStream.infoHash.isNotEmpty) {
      print('[subtitles] made for a hard-coded copy: '
          '${hardCoded.map((s) => s.releaseName).join(', ')}');
      unawaited(StreamResolver.noteHardCoded(_currentStream.infoHash));
    }
    if (!mounted || _streamUrl != url || exact.isEmpty) return;
    final ids = {for (final s in exact) s.id};
    _externalSubtitles = [
      ...exact,
      ..._externalSubtitles.where((s) => !ids.contains(s.id)),
    ];
    // Picked again: one made for this file now comes first in its
    // language, and is switched to.
    await _rebuildAvailableSubtitles();
  }

  static const _copySubtitlePrefix = 'withcopy_';

  /// Whether [s] is one of the copy's own subtitle files (see
  /// _loadCopySubtitles).
  bool _cameWithCopy(SubtitleTrackData s) =>
      s.id.startsWith(_copySubtitlePrefix);

  /// The subtitle files the copy carries beside its video (CopySubtitles),
  /// added to the list ahead of the online library's: it may have none for
  /// a new film (The Man with the Bag, Dec 2026: its YTS copy had 36 files,
  /// unseen). Timed like downloaded ones, by listening, before they're
  /// shown. Fetched once the video plays, behind it (the engine's
  /// lt_fetch_file): the viewer's language, English and Sinhala first, the
  /// rest a few at a time.
  Future<void> _loadCopySubtitles() async {
    final url = _streamUrl;
    if (url.isEmpty || _copySubtitlesFor == url || SubtitleTest.bad) return;
    _copySubtitlesFor = url;
    bool gone() => !mounted || _closing || _streamUrl != url;
    try {
      final stream = _currentStream;
      final torrentId = _torrentId;
      final engine = TorrentEngineService.instance;
      final files = engine.filesOf(torrentId);
      final video = stream.fileIdx ?? CopySubtitles.videoIn(files);
      if (video == null) return;
      final waiting = CopySubtitles.of(files, video);
      if (waiting.isEmpty) return;
      print('[subtitles] ${waiting.length} files come with this copy');
      final prefs = await SharedPreferences.getInstance();
      final usual = _getLanguageName(
          prefs.getString(_PlayerScreenState._subtitleLangPrefKey) ?? 'eng');
      int order(CopySubtitle s) {
        final name = s.lang == null ? 'English' : _getLanguageName(s.lang!);
        if (name == usual) return 0;
        return name == 'English' || name == 'Sinhala' ? 1 : 2;
      }

      final hash = stream.infoHash.toLowerCase();
      final folder = await TorrentPaths.savePathFor(hash);
      final temp = await getTemporaryDirectory();
      final sep = Platform.pathSeparator;
      var queue = [
        for (var o = 0; o <= 2; o++) ...waiting.where((s) => order(s) == o),
      ];
      // About five minutes at most: a copy nobody shares those pieces of.
      for (var round = 0; round < 300 && queue.isNotEmpty; round++) {
        if (round > 0) await Future.delayed(const Duration(seconds: 1));
        if (gone()) return;
        // Four a second, asked off the thread that draws.
        final now = queue.take(4).toList();
        final again = <CopySubtitle>[];
        final found = <SubtitleTrackData>[];
        final asked = await engine.fetchFiles(
            torrentId, [for (final s in now) s.file.index]);
        if (gone()) return;
        for (final (i, s) in now.indexed) {
          final there = asked[i];
          if (there == null) continue; // It can't be had.
          final track = there
              ? await _readCopySubtitle(s, stream, folder, temp.path + sep)
              : null;
          if (gone()) return;
          if (track == null) {
            again.add(s);
          } else if (track.url.isNotEmpty) {
            found.add(track);
          }
        }
        // The likely wanted ones looked at again next time, the rest in turn.
        final soon = again.where((s) => order(s) < 2).take(2).toList();
        queue = [
          ...soon,
          ...queue.skip(now.length),
          ...again.where((s) => !soon.contains(s)),
        ];
        if (found.isEmpty) continue;
        print('[subtitles] with the copy: '
            '${found.map((s) => s.lang).join(', ')}');
        final ids = {for (final s in found) s.id};
        final others = [
          for (final s in _externalSubtitles)
            if (!ids.contains(s.id)) s,
        ];
        bool first(SubtitleTrackData s) => s.matchesFile || _cameWithCopy(s);
        _externalSubtitles = [
          ...others.where(first),
          ...found,
          ...others.where((s) => !first(s)),
        ];
        await _rebuildAvailableSubtitles();
      }
    } catch (e) {
      print('[subtitles] with the copy: $e');
    }
  }

  /// The copy's subtitle file [s], from the torrent's [folder], as a track:
  /// its text written to a file of its own in [temp] (always UTF-8). Null
  /// when it isn't all on disk yet; with no url when it's no use (in a
  /// language that can't be told, or characters that can't be read).
  Future<SubtitleTrackData?> _readCopySubtitle(CopySubtitle s,
      TorrentStream stream, String folder, String temp) async {
    final hash = stream.infoHash.toLowerCase();
    final id = '$_copySubtitlePrefix${hash.substring(0, 12)}_${s.file.index}';
    final file = File('$folder/${s.file.path}');
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    // (A stretch still to be written reads as zeros.)
    if (bytes.length < s.file.size) return null;
    final text = CopySubtitles.textOf(bytes, s.lang);
    if (text == null && bytes.contains(0)) return null;
    final lang = s.lang ??
        (text != null && CopySubtitles.readsAsEnglish(text) ? 'eng' : null);
    if (text == null || lang == null) {
      return SubtitleTrackData(id: id, url: '', lang: lang ?? '');
    }
    final type = s.file.name.split('.').last.toLowerCase();
    final path = '${temp}popcorn_$id.$type';
    await File(path).writeAsString(text);
    if (mounted) {
      _copySubtitlePaths.add(path);
    } else {
      File(path).delete().ignore();
    }
    return SubtitleTrackData(
      id: id,
      url: path,
      lang: lang,
      label: s.sdh ? 'SDH' : null,
      // Made for this release, whatever the file's called.
      releaseName: stream.name,
    );
  }

  /// The timings confirmed for copies of this video before (see
  /// _rememberTiming), every copy's: one known to fit is picked at once,
  /// not checked afresh behind another.
  Future<void> _loadSavedTimings() async {
    final url = _streamUrl;
    final store = SubtitleTimingStore();
    await store.init();
    if (!mounted || _streamUrl != url) return;
    for (final s in _externalSubtitles) {
      if (_autoSynced.contains(s.id) ||
          _referenceTimed.contains(s.id) ||
          _distrusted.contains(s.id)) {
        continue;
      }
      final saved = store.kept(_timingKey(s));
      if (saved == null) continue;
      _autoSynced.add(s.id);
      _subtitleTimings[s.id] = (delay: saved.delay, speed: saved.speed);
      // Kept in slices: its file retimed to them again.
      final pieces = store.piecesOf(_timingKey(s));
      if (pieces != null) {
        unawaited(_applySlicedTiming(
            s, SubtitleSlices.fromPoints(saved.speed, pieces),
            remember: false));
      }
    }
  }

  Future<void> _rebuildAvailableSubtitles() async {
    // After this, whatever stays selected: retimed if it can be now.
    Future<void>.delayed(Duration.zero, _retimeSelected);
    await _loadSavedTimings();
    await _loadSeriesTimings();
    if (!mounted) return;
    unawaited(_followSourceTiming());
    final sinhala = _sinhalaTrack();
    // Each language's best first (the panel shows one per language).
    final ordered = [..._embeddedSubtitles, ..._externalSubtitles];
    final position = {
      for (var i = 0; i < ordered.length; i++) ordered[i].id: i
    };
    ordered.sort((a, b) {
      final byRank = _copyRank(a).compareTo(_copyRank(b));
      return byRank != 0 ? byRank : position[a.id]!.compareTo(position[b.id]!);
    });
    final combined = <SubtitleTrackData>[
      if (sinhala != null) sinhala,
      ...ordered,
    ];
    if (mounted) {
      _updateState(() {
        _availableSubtitles = combined;
        // The one shown, as the list has it now: found again by the file's
        // fingerprint, it's "made for this file" only in the new entry.
        final shown = _selectedSubtitle;
        final fresh = shown == null
            ? null
            : combined.where((s) => s.id == shown.id).firstOrNull;
        if (fresh != null && !identical(fresh, shown)) {
          _selectedSubtitle = fresh;
        }
      });
    }

    // The language: the viewer's choice for this video (or off), else
    // their usual one. The copy in it is the app's to pick, and to swap
    // as better ones turn up: built into the file, made for it, or timed
    // (see _copyRank) — Netflix-style, one button per language.
    final String language;
    if (_userPickedSubtitleForThisVideo) {
      final chosen = _selectedSubtitle;
      if (chosen == null) return; // Turned off.
      language = _getLanguageName(chosen.lang);
    } else {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _userPickedSubtitleForThisVideo) return;
      final preferred =
          prefs.getString(_PlayerScreenState._subtitleLangPrefKey) ?? 'eng';
      if (preferred.isEmpty) {
        if (_selectedSubtitle != null) {
          await _selectSubtitle(null, remember: false);
        }
        return;
      }
      language = _getLanguageName(preferred);
    }

    // Sinhala chosen and none made by people: made from English, with the
    // viewer's Gemini key.
    final bestMatch = _bestSubtitleIn(language) ??
        (language == 'Sinhala' && GeminiKeyService().hasKey ? sinhala : null);
    // The language with nothing to show for it (yet, or every copy ruled
    // out): left be — the panel says none fits — rather than turned off.
    final shown = _selectedSubtitle;
    if (bestMatch == null &&
        (_userPickedSubtitleForThisVideo ||
            (shown != null && _getLanguageName(shown.lang) == language))) {
      return;
    }
    if (!mounted) return;
    if (bestMatch?.id != _selectedSubtitle?.id) {
      if (bestMatch != null && _selectedSubtitle != null) {
        print('[subtitles] switching to ${bestMatch.id} '
            '(${_isTimed(bestMatch) ? 'timed' : 'better match'})');
      }
      await _selectSubtitle(bestMatch, remember: false);
    } else if (_subtitleAwaited &&
        _subtitleGiving != _selectedSubtitle!.id &&
        !_subtitleDownloads.isAway(_selectedSubtitle!.url)) {
      // Still the one, but its download had failed, and it's here now (or
      // can be asked for again): given to the player at last. It was only
      // given when picked, so it counted as shown, with nothing on screen
      // and no word why, until another was picked (1 Jan 2027).
      await _applySubtitleTrackToPlayer(_selectedSubtitle);
    }
  }

  /// The downloaded subtitles picked aren't in the player yet: still on
  /// their way, or their download failed and is being tried again.
  bool get _subtitleAwaited {
    final track = _selectedSubtitle;
    return track != null &&
        !track.isEmbedded &&
        track.translatedFrom == null &&
        track.url.isNotEmpty &&
        _subtitleGiven != track.id;
  }

  /// Hearing a dub: English sound on a title not made in English — then
  /// subtitles written for the dub fit, and the usual ones (a translation
  /// of the original voices, built into the file or not) don't.
  bool get _hearingDub =>
      AudioLanguageService.appliesTo(widget.details) &&
      AudioLanguageService().of(widget.details) == AudioLanguage.english;

  /// How well [s] suits what's heard, best (0) first: written for what's
  /// heard (the dub's, when that's on; otherwise the original dialogue's)
  /// — built into this file or made for it first — then the rest that
  /// follow the dialogue, then signs-only tracks. Ones whose length rules
  /// them out (see _fitsLength) last.
  int _subtitleRank(SubtitleTrackData s) {
    if (_rejectedSubtitles.contains(s.id)) return 6;
    final kind = _kindOf(s);
    if (kind == SubtitleKind.signsOnly) return 5;
    if (_subtitleSourceConflicts(s)) return 4;
    final fitsWhatsHeard = _hearingDub ? _followsDub(s) : !_followsDub(s);
    if (fitsWhatsHeard) return s.isEmbedded || s.matchesFile ? 0 : 1;
    return s.isEmbedded || s.matchesFile ? 2 : 3;
  }

  bool _subtitleSourceConflicts(SubtitleTrackData track) =>
      !track.isEmbedded &&
      _conflictCache.putIfAbsent(
          track.id,
          () =>
              SubtitleService.likeness(
                  track, '${_currentStream.title}\n${_currentStream.name}') <
              0);

  /// SubtitleService.kindOf, worked out once per subtitle: it's asked for
  /// every copy each time copies are ranked (its name read by patterns).
  SubtitleKind _kindOf(SubtitleTrackData s) =>
      _kindCache.putIfAbsent(s.id, () => SubtitleService.kindOf(s));

  /// SubtitleService.madeForEarlyRecording, worked out once per subtitle.
  bool _madeForEarly(SubtitleTrackData s) => _earlyCache.putIfAbsent(
      s.id, () => SubtitleService.madeForEarlyRecording(s));

  /// The copy picked in a language: one known to be in time with this
  /// video before any that isn't (shown now, rather than glowing blocks for
  /// minutes; a better one that's timed later takes over) — one whose
  /// timing has held across the video before one heard to fit in one
  /// place only (see TimingRivals) — and among those, by [_subtitleRank].
  /// One made for an early or hard-coded recording (see _madeForEarly)
  /// after every other timed copy: it's usually re-told, not what's said,
  /// so it's shown only while no other copy is in time (owner, 23 Dec
  /// 2026). Signs-only and ruled-out ones last, timed or not.
  int _copyRank(SubtitleTrackData s) {
    final rank = _subtitleRank(s);
    if (rank >= 5) return 40 + rank;
    // Can't be downloaded for now: any other first, and back in its place
    // once it can (see SubtitleDownloads).
    final file = s.translatedFrom ?? s;
    if (!_retimedPaths.containsKey(file.id) &&
        _subtitleDownloads.isAway(file.url)) {
      return 35 + rank;
    }
    if (!_isTimed(s)) return 30 + rank;
    final source = s.translatedFrom ?? s;
    return (_madeForEarly(source) ? 10 : 0) +
        (_steady(source) ? 0 : 5) +
        rank;
  }

  /// Whether [s] is a downloaded copy timed by listening (or kept so from
  /// an earlier visit): what TimingRivals weighs against the others.
  bool _listeningTimed(SubtitleTrackData s) =>
      s.translatedFrom == null &&
      !s.isEmbedded &&
      _autoSynced.contains(s.id) &&
      !_referenceTimed.contains(s.id) &&
      !_lineTimed.contains(s.id);

  /// Whether [s]'s timing is settled: not one timed by listening, or one
  /// whose timing has held at places ten minutes apart (or is in slices,
  /// each confirmed apart).
  bool _steady(SubtitleTrackData s) =>
      !_listeningTimed(s) ||
      _held.contains(s.id) ||
      _slicePlans.containsKey(s.id);

  /// [c]'s timing at the stretch [start]–[end], whose answer was [found]:
  /// the one it's shown with — while it drifts (its file retimed), the
  /// delay at the nearest point along it.
  ({double delay, double speed})? _timingAt(
      SubtitleTrackData c, double start, double end, SubtitleSyncResult found) {
    final points = _driftPoints[c.id];
    final overall = _subtitleTimings['drift:${c.id}'];
    if (_driftPaths.containsKey(c.id) &&
        overall != null &&
        points != null &&
        points.isNotEmpty) {
      final own = (start + end) / 2 - found.delay;
      var here = points.first;
      for (final p in points) {
        if ((p.at - own).abs() < (here.at - own).abs()) here = p;
      }
      return (delay: here.delay, speed: overall.speed);
    }
    if (_selectedSubtitle?.id == c.id) {
      return (delay: _subtitleDelaySeconds, speed: _subtitleSpeed);
    }
    return _subtitleTimings[c.id];
  }

  /// [c] (timed by listening) heard to fit from [start] to [end]: noted;
  /// once two such stretches are ten minutes apart its timing has held
  /// across the video — kept so (see TimingRivals). Whether it just did.
  bool _noteFits(SubtitleTrackData c, double start, double end) {
    // Not one followed piece by piece as it drifts (its timing there is
    // what was last heard there, so it always "fits"; one in slices is
    // settled already).
    if (_driftPaths.containsKey(c.id)) return false;
    final at = _agreedAt.putIfAbsent(c.id, () => []);
    if (!at.any((s) => s.start == start)) at.add((start: start, end: end));
    if (_held.contains(c.id) || !TimingRivals.heldAcross(at)) return false;
    _held.add(c.id);
    print('[sync] ${c.lang} ${c.id}: its timing holds across the video');
    // Kept so (not for one whose file carries the timing: drifting, or
    // retimed, kept another way).
    final timing = _subtitleTimings[c.id];
    if (timing != null &&
        !_driftPaths.containsKey(c.id) &&
        !_retimedPaths.containsKey(c.id)) {
      unawaited(SubtitleTimingStore()
          .remember(_timingKey(c), timing, held: true));
    }
    return true;
  }

  /// [c]'s timing ruled out where another copy fitted (see
  /// TimingRivals.outOfTime): forgotten here and on the other devices, and
  /// confirmed again only by stretches ten minutes apart (see
  /// _evidenceFor).
  void _dropTiming(SubtitleTrackData c, SubtitleSyncResult found) {
    print('[sync] ${c.lang} ${c.id}: ${found.delay.toStringAsFixed(2)} s '
        'here, where another copy fits; its timing '
        '(${_subtitleTimings[c.id]?.delay} s) is dropped');
    _autoSynced.remove(c.id);
    _subtitleTimings.remove(c.id);
    _subtitleTimings.remove('drift:${c.id}');
    _driftPoints.remove(c.id);
    _slicePlans.remove(c.id);
    final drifted = _driftPaths.remove(c.id);
    if (drifted != null) File(drifted).delete().ignore();
    _agreedAt.remove(c.id);
    _held.remove(c.id);
    _autoSyncTries.remove(c.id);
    _autoSyncSeen.remove(c.id);
    _unsteady.add(c.id);
    unawaited(SubtitleTimingStore().forget(_timingKey(c)));
    // Still the one shown (none other in time): untimed, as at the start,
    // and its file as it came.
    if (_selectedSubtitle?.id == c.id) {
      _updateState(() {
        _subtitleDelaySeconds = 0;
        _subtitleSpeed = 1;
      });
      unawaited(_applySubtitleTimingToMpv());
      if (drifted != null) unawaited(_applySubtitleTrackToPlayer(c));
    }
  }

  /// Whether [s] is known to be in time with the video playing: built into
  /// it, made for it, retimed against a subtitle that is, or confirmed by
  /// listening (or, shown, when this copy played before: see
  /// _selectSubtitle). Only these are shown; the rest wait behind glowing
  /// blocks while they're checked.
  bool _isTimed(SubtitleTrackData s) {
    final source = s.translatedFrom ?? s;
    if (source.isEmbedded || _autoSynced.contains(s.id)) return true;
    // Doubted by the viewer (see _resyncSubtitles): only listening says.
    if (_distrusted.contains(source.id)) return false;
    return _referenceTimed.contains(source.id) ||
        (source.matchesFile && !_subtitleSourceConflicts(source));
  }

  /// Whether [s] follows the title's English dub: English captions, or
  /// made for a dubbed version, of a title not made in English. (Captions
  /// in another language follow something else: the Japanese "[cc]" of an
  /// anime, its Japanese voices.)
  bool _followsDub(SubtitleTrackData s) =>
      AudioLanguageService.appliesTo(widget.details) &&
      _kindOf(s) == SubtitleKind.forDub &&
      _getLanguageName(s.lang) == 'English';

  /// For the subtitle menu: what [s] follows, when its name says and it's
  /// worth telling — the English dub, or the original voices.
  String? _subtitleFollows(SubtitleTrackData s) {
    if (_kindOf(s) != SubtitleKind.forDub) return null;
    if (_followsDub(s)) return 'Follows the English dub';
    if (AudioLanguageService.appliesTo(widget.details) &&
        _getLanguageName(s.lang) ==
            AudioLanguageService.originalOf(widget.details).name) {
      return 'Captions of the ${AudioLanguageService.originalOf(widget.details).name} voices';
    }
    return null;
  }

  /// The subtitles to pick for the viewer in [languageName], or null.
  SubtitleTrackData? _bestSubtitleIn(String languageName) {
    final pool = [
      ..._embeddedSubtitles
          .where((s) => _getLanguageName(s.lang) == languageName),
      ..._externalSubtitles.where((s) =>
          s.url.isNotEmpty &&
          !_rejectedSubtitles.contains(s.id) &&
          _getLanguageName(s.lang) == languageName),
    ];
    if (pool.isEmpty) return null;
    final position = {for (var i = 0; i < pool.length; i++) pool[i].id: i};
    pool.sort((a, b) {
      final byRank = _copyRank(a).compareTo(_copyRank(b));
      return byRank != 0 ? byRank : position[a.id]!.compareTo(position[b.id]!);
    });
    return pool.first;
  }

  /// For the subtitle menu: hearing a dub, with subtitles in its language
  /// shown that weren't written for it (none were found that were).
  String? get _subtitleFitNote {
    final track = _selectedSubtitle;
    if (track == null || !_hearingDub || track.translatedFrom != null) {
      return null;
    }
    final heard = AudioLanguageService().languageFor(widget.details).name;
    if (_getLanguageName(track.lang) != heard) return null;
    if (_followsDub(track)) return null;
    final original = AudioLanguageService.originalOf(widget.details).name;
    return 'No subtitles made for the $heard dub were found. These follow '
        'the $original voices, so the words may differ.';
  }

  /// The list changed (subtitles found, or found by the file's
  /// fingerprint): the subtitle shown retimed against references, if it
  /// couldn't be before for want of them (see _retimeFromReferences).
  void _retimeSelected() {
    final track = _selectedSubtitle;
    if (track != null && !track.isEmbedded) _retimeFromReferences(track);
  }

  Future<void> _applySubtitleTrackToPlayer(SubtitleTrackData? track) async {
    // One subtitle at a time: the subtitle view shows mpv's secondary
    // subtitle under the main one, and with one set the same line showed
    // twice (the video's own English track and the downloaded one).
    try {
      await (player.platform as NativePlayer)
          .setProperty('secondary-sid', 'no');
    } catch (_) {}
    // (Followed again after, if it's still wanted: _followBuiltInLines.)
    _lineRef = null;
    _lastRefLine = '';
    if (track?.id != _subtitleGiven) _subtitleGiven = null;
    if (track == null || track.url.isEmpty) {
      await player.setSubtitleTrack(SubtitleTrack.no());
    } else if (track.isEmbedded) {
      await player.setSubtitleTrack(
        SubtitleTrack(track.url, track.label, track.lang),
      );
    } else if (track.translatedFrom != null) {
      final sinhala = await _sinhalaFor(track);
      if (!mounted || _selectedSubtitle?.id != track.id) return;
      if (sinhala == null) {
        await player.setSubtitleTrack(SubtitleTrack.no());
      } else {
        // Read afresh: lines made while another subtitle was shown aren't
        // in the player's copy (only the one shown is reloaded as they
        // come: _onSinhalaUpdate). Back to Sinhala, it showed nothing for
        // minutes (The Mentalist S1E6, 24 Nov 2026).
        await _showSubtitleFile(sinhala.path, track.lang, reload: true);
      }
    } else {
      // Its retimed copy, when there is one (see _retimeFromReferences).
      var path = _retimedPaths[track.id] ?? _driftPaths[track.id];
      if (path == null) {
        _subtitleGiving = track.id;
        try {
          path = await _subtitleFileFor(track);
        } catch (e) {
          // Set aside: the next best is being picked (see
          // _onSubtitleDownloadsChanged).
          print('[subtitles] ${track.id} not downloaded: $e');
          if (_subtitleGiving == track.id) _subtitleGiving = null;
          return;
        }
        if (!mounted || _selectedSubtitle?.id != track.id) {
          if (_subtitleGiving == track.id) _subtitleGiving = null;
          return;
        }
        // (Retimed while it came.)
        path = _retimedPaths[track.id] ?? _driftPaths[track.id] ?? path;
      }
      await _showSubtitleFile(path, track.lang);
      if (_subtitleGiving == track.id) _subtitleGiving = null;
      if (mounted && _selectedSubtitle?.id == track.id) {
        _updateState(() => _subtitleGiven = track.id);
      }
    }
  }

  /// Shows the subtitle file at [url] (a download, or one written here) —
  /// read afresh ([reload]) if the player has it already and it may have
  /// changed since.
  Future<void> _showSubtitleFile(String url, String lang,
      {bool reload = false}) async {
    // Given to the player before (this video): pick that track again,
    // rather than adding the file another time.
    final added = await _addedSubtitleTracks();
    final id = added.entries
        .where((e) => e.value == url)
        .map((e) => e.key)
        .firstOrNull;
    if (id != null) {
      await player.setSubtitleTrack(
        SubtitleTrack(id, _getLanguageName(lang), lang),
      );
      if (reload) {
        try {
          await (player.platform as NativePlayer).command(['sub-reload', id]);
        } catch (e) {
          print('[sinhala] reload: $e');
        }
      }
    } else {
      await player.setSubtitleTrack(
        SubtitleTrack.uri(url, title: _getLanguageName(lang), language: lang),
      );
    }
  }

  /// The language [widget.details] was made in, by name ("Malayalam").
  String get _titleLanguage => AudioLanguageService.appliesTo(widget.details)
      ? AudioLanguageService.originalOf(widget.details).name
      : 'English';

  /// Sinhala made from downloaded subtitles, offered when there are some
  /// to make it from and none in Sinhala by people: from English ones
  /// first (the most common, and the most carefully made), else ones in
  /// the title's own language (a Japanese film's Japanese), else another
  /// widely used language, else whatever there is. In that language, the
  /// copy already in time with the video first (see _copyRank): its
  /// timing is the Sinhala's at once, where another copy had to be
  /// listened for, for minutes, over English already in time (owner,
  /// 24 Nov 2026). From the track it's being made from already, unless
  /// that isn't in time and another one is.
  SubtitleTrackData? _sinhalaTrack() {
    bool inSinhala(SubtitleTrackData s) =>
        _getLanguageName(s.lang) == 'Sinhala';
    if (_externalSubtitles.any(inSinhala) ||
        _embeddedSubtitles.any(inSinhala)) {
      return null;
    }
    final usable = [
      for (final s in _externalSubtitles)
        if (s.url.isNotEmpty) s,
    ];
    if (usable.isEmpty) return null;
    final own = _titleLanguage;
    int rank(SubtitleTrackData s) {
      final name = _getLanguageName(s.lang);
      if (name == 'English') return 0;
      if (name == own) return 1;
      final i = _PlayerScreenState._otherSources.indexOf(name);
      return i < 0 ? 100 : 2 + i;
    }

    // The best ranked language, then the copy in it most likely in time
    // (_copyRank); the list's own order (best match first) among equals.
    var best = usable.first;
    for (final s in usable) {
      final byLanguage = rank(s).compareTo(rank(best));
      if (byLanguage < 0 ||
          (byLanguage == 0 && _copyRank(s) < _copyRank(best))) {
        best = s;
      }
    }
    final current = usable.where((s) => s.id == _sinhalaFrom).firstOrNull;
    final from = current != null &&
            (_isTimed(current) || !_isTimed(best) || rank(best) > rank(current))
        ? current
        : best;
    if (current != null && from != current) {
      print('[sync] Sinhala now made from ${from.id}, which is in time');
    }
    return SubtitleTrackData(
      id: 'sinhala:${from.id}',
      url: 'sinhala:${from.id}',
      lang: 'sin',
      label: 'Auto-translated',
      translatedFrom: from,
    );
  }

  /// The text [from] has now: its retimed copy when there is one.
  Future<String> _englishFor(SubtitleTrackData from) async {
    final retimed = _retimedPaths[from.id];
    if (retimed != null) {
      try {
        return await File(retimed).readAsString();
      } catch (_) {}
    }
    return _subtitleText(from);
  }

  /// The Sinhala subtitles for [track], started if they aren't yet. Null
  /// without a Gemini key, or when they can't be made (said so).
  Future<SinhalaSubtitles?> _sinhalaFor(SubtitleTrackData track) {
    final from = track.translatedFrom!;
    final starting = _sinhalaStarting;
    if (_sinhalaFrom == from.id && starting != null) return starting;
    _stopSinhala();
    if (!GeminiKeyService().hasKey) return Future.value(null);
    _updateState(() => _sinhalaFrom = from.id);
    return _sinhalaStarting = () async {
      final url = _streamUrl;
      try {
        final english = await _englishFor(from);
        final episode = _currentSeason != null && _currentEpisode != null
            ? ' (S$_currentSeason E$_currentEpisode)'
            : '';
        final job = await SubtitleTranslator.start(
          english: english,
          title: '${widget.details.title}$episode',
          sourceLanguage: _getLanguageName(from.lang),
          titleLanguage: _titleLanguage,
          from: _currentPosition.inMilliseconds / 1000,
        );
        if (!mounted || _streamUrl != url || _sinhalaFrom != from.id) {
          job.stop();
          return null;
        }
        _updateState(() => _sinhala = job);
        job.updates.addListener(_onSinhalaUpdate);
        job.waitingForScene.addListener(_onSinhalaSceneChanged);
        job.problem.addListener(_onSinhalaProblem);
        // Retimed against references if it can be: the Sinhala follows.
        _retimeFromReferences(from);
        return job;
      } catch (e) {
        print('[sinhala] $e');
        if (mounted) {
          showAppMessage(
            context,
            e is TranslationStopped
                ? e.message
                : "Couldn't make Sinhala subtitles for this.",
            error: true,
          );
        }
        if (mounted && _streamUrl == url && _sinhalaFrom == from.id) {
          _updateState(() {
            _sinhalaStarting = null;
            _sinhalaFrom = null;
          });
        }
        return null;
      }
    }();
  }

  /// How much the subtitles' size is scaled: media_kit's own measure (the
  /// screen's area against a 1920 x 1080 one), but never under 55% — on a
  /// phone on its side that came to 42%, the lines small to read. With the
  /// size raised to 38 from 32: about 21 on a phone (13.5 before), 30 on a
  /// laptop (25.6), 38 on a big screen (32).
  ///
  /// On a TV, 40% bigger: it's watched from across the room, and the same
  /// share of the screen as a laptop's (about 3.5% of its height a line)
  /// read small from the sofa. About 5% of it, as TV apps' subtitles.
  TextScaler _subtitleScaler(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final area = size.width * size.height / (1920 * 1080);
    final scale = math.max(0.55, math.sqrt(area.clamp(0.0, 1.0)));
    return TextScaler.linear(TvDevice.isTv ? scale * 1.4 : scale);
  }

  /// The Sinhala row's "Add key": the Gemini key's steps and paste box
  /// (GeminiKeyForm) over the film, paused meanwhile. Saved, Sinhala
  /// subtitles start at once, and the film carries on.
  Future<void> _addGeminiKey() async {
    final wasPlaying = _isPlaying;
    if (wasPlaying) await player.pause();
    if (!mounted) return;
    await showGeminiKeyDialog(context, title: 'Sinhala subtitles');
    if (!mounted) return;
    if (GeminiKeyService().hasKey) {
      final sinhala = _sinhalaTrack();
      if (sinhala != null) await _selectSubtitle(sinhala);
    }
    if (wasPlaying && mounted) await player.play();
  }

  void _stopSinhala() {
    final job = _sinhala;
    if (job != null) {
      job.updates.removeListener(_onSinhalaUpdate);
      job.waitingForScene.removeListener(_onSinhalaSceneChanged);
      job.problem.removeListener(_onSinhalaProblem);
      job.stop();
      File(job.path).delete().ignore();
    }
    _sinhala = null;
    _sinhalaFrom = null;
    _sinhalaStarting = null;
  }

  Future<void> _applySubtitleTimingToMpv() async {
    final mpv = player.platform as NativePlayer;
    await mpv.setProperty(
        'sub-delay', _subtitleDelaySeconds.toStringAsFixed(2));
    await mpv.setProperty('sub-speed', _subtitleSpeed.toStringAsFixed(6));
  }

  /// [_autoSyncRecheck], for the video playing: a sixth of it, between 4
  /// and 8 minutes — a 22-minute episode was checked only twice after its
  /// first sync.
  Duration get _autoSyncRecheckEvery {
    if (_duration <= Duration.zero) return _PlayerScreenState._autoSyncRecheck;
    final sixth = _duration ~/ 6;
    if (sixth < const Duration(minutes: 4)) return const Duration(minutes: 4);
    return sixth > _PlayerScreenState._autoSyncRecheck
        ? _PlayerScreenState._autoSyncRecheck
        : sixth;
  }

  /// Whether subtitles whose lines are [cues] can be this video's at all,
  /// by their length: their last line well past the end, or their lines
  /// stopping before halfway, they're another film's or episode's. (Some
  /// leeway: subtitles for a 25 fps copy run 4% long.)
  bool _fitsLength(List<SubtitleCue> cues) {
    if (_duration <= Duration.zero) return true;
    final length = _duration.inMilliseconds / 1000;
    final last = cues.fold<double>(0, (m, c) => c.end > m ? c.end : m);
    return cues.isNotEmpty &&
        last <= length * 1.08 + 60 &&
        last >= length * 0.5;
  }

  /// Where [track]'s lines are kept (see _cuesOf): its retimed copy's,
  /// once retimed (see _retimeFromReferences), as that's what's shown.
  String _cueKey(SubtitleTrackData track) =>
      _retimedPaths[(track.translatedFrom ?? track).id] ?? track.url;

  /// [track]'s lines (when each is on screen) as shown — retimed, if it is
  /// — downloaded and read once; a download under way is shared.
  Future<List<SubtitleCue>> _cuesOf(SubtitleTrackData track) {
    final key = _cueKey(track);
    final done = _subtitleCues[key];
    if (done != null) return Future.value(done);
    return _cuesLoading[key] ??= () async {
      try {
        final text = track.translatedFrom != null
            ? await _subtitleText(track)
            : await _englishFor(track);
        // Off the screen's thread: a dozen files read at once held it up
        // (and the video with it) on a TV.
        final cues = await _parseCuesInBackground(text);
        _subtitleCues[key] = cues;
        _cuesFailed.remove(track.url);
        return cues;
      } catch (_) {
        _cuesFailed.add(track.url);
        rethrow;
      } finally {
        _cuesLoading.remove(key);
      }
    }();
  }

  /// The viewer pressed the subtitles' sync button: they look out of time
  /// here. What was decided about them is forgotten — made for the file or
  /// retimed, they're doubted too — and they, with the language's other
  /// copies (timed already or not), are tested afresh against the sound
  /// around where the viewer is: seconds a listen, as it's downloaded. Not
  /// against the sound heard before: that's what gave the timing they
  /// doubt, so it only gave it again (The Mentalist S4E23, 31 Dec 2026:
  /// copies of three cuts, 0, +5 and +12 s, all timed in its first minutes;
  /// pressing sync changed nothing). They stay on screen meanwhile.
  Future<void> _resyncSubtitles() async {
    final track = _selectedSubtitle;
    if (track != null && track.isEmbedded) {
      // The video's own: checked afresh at once (see _checkBuiltIn).
      if (_builtInResync != null) return;
      print("[sync] the viewer asked to check the video's own "
          '${track.lang} subtitles (${track.id})');
      _updateState(() {
        _builtInResync = track.id;
        _builtInResyncFrom = _builtInListens;
      });
      _builtInSeen.remove(track.id);
      // The stretches watched already (their lines noted) heard afresh:
      // an answer in moments, not minutes.
      _builtInHeard.clear();
      _builtInNextCheck = Duration.zero;
      return;
    }
    if (track == null || _resyncing != null) return;
    final source = track.translatedFrom ?? track;
    print('[sync] the viewer asked to sync ${track.lang} (${track.id}) again');
    final kept = _isTimed(track)
        ? (delay: _subtitleDelaySeconds, speed: _subtitleSpeed)
        : null;
    _updateState(() {
      _resyncing = track.id;
      _resyncKept = kept;
      _distrusted
        ..add(source.id)
        ..add(track.id);
      _autoSynced.remove(track.id);
      _autoSyncTries.remove(track.id);
      _held.remove(track.id);
      _agreedAt.remove(track.id);
      _slicePlans.remove(track.id);
      if (track.translatedFrom == null) _doubtRetiming(track);
      // Every copy heard afresh, around here (see _maybeAutoSync).
      _autoSyncSeen.clear();
      _testedOn.clear();
      _answers.clear();
      _heardStretches.clear();
      _listened.clear();
      _noFitLanguage = null;
      _nextListenAt = Duration.zero;
      _nextSyncLook = DateTime(0);
      // Checked against the video's own subtitles again too, if it has
      // them in this language (see _followBuiltInLines): surest of all.
      _lineTimed.remove(source.id);
      _lineMatches.remove(source.id);
    });
    unawaited(_followBuiltInLines());
    // Its lines first (read again, if it was retimed), then at once —
    // paused too, when the video's position doesn't tick.
    try {
      await _cuesOf(track);
    } catch (_) {}
    if (mounted && _resyncing == track.id) _maybeAutoSync(_currentPosition);
  }

  /// [track], retimed against other subtitles (see _retimeFromReferences),
  /// is doubted by the viewer: those may not fit this video either (all
  /// made for the same other cut). It's listened for from its own times
  /// again, like any copy — its retimed file, still on screen meanwhile,
  /// kept as a drifting one's is (_driftPaths), so a timing that's
  /// confirmed takes its place. As it was, a timing was only ever added on
  /// top of the retiming, and the copy went on counting as settled, ahead
  /// of ones heard to fit.
  void _doubtRetiming(SubtitleTrackData track) {
    _referenceTimed.remove(track.id);
    final path = _retimedPaths.remove(track.id);
    final map = _retimedMaps.remove(track.id);
    if (path == null || map == null) return;
    _driftPaths[track.id] = path;
    // Its timing as shown: the retiming, and any delay set on top of it.
    final points = [
      for (final p in map.points)
        (
          at: p.at * _subtitleSpeed,
          delay: p.delay * _subtitleSpeed + _subtitleDelaySeconds,
        ),
    ];
    _driftPoints[track.id] = points;
    _subtitleTimings['drift:${track.id}'] = (
      delay: points[points.length ~/ 2].delay,
      speed: map.speed * _subtitleSpeed,
    );
  }

  /// A sync the viewer asked for found nothing clearer — in a fight, or
  /// music, stretches can disagree — for subtitles that were in time
  /// before: they stay as they were, rather than being taken away.
  void _keepTimingAfterResync(SubtitleTrackData track) {
    final kept = _resyncKept;
    _resyncing = null;
    _resyncKept = null;
    if (kept == null) return;
    final source = track.translatedFrom ?? track;
    _distrusted
      ..remove(source.id)
      ..remove(track.id);
    if (!_isTimed(track)) {
      _autoSynced.add(track.id);
      _subtitleTimings[track.id] = kept;
    }
    _autoSyncTries[track.id] =
        (tries: 0, next: _currentPosition + _autoSyncRecheckEvery);
    print('[sync] nothing clearer found; the timing it had is kept');
  }

  /// The copies tested against each listen while [selected] isn't timed:
  /// the best few in its language (the app swaps to whichever fits) — and
  /// the best English and original-language ones, whose timing, once
  /// confirmed, the language's can borrow (see _retimeFromReferences).
  /// Sinhala made from English: itself (its lines are the English's).
  List<SubtitleTrackData> _copiesToTest(SubtitleTrackData selected) {
    if (selected.isEmbedded) return const [];
    if (selected.translatedFrom != null) return [selected];
    final language = _getLanguageName(selected.lang);
    // (Ones timed already — made for the file, retimed — need no listening;
    // one timed by listening is checked again on its own. The viewer having
    // pressed sync, those are weighed too: which of them fits here.)
    final again = _resyncing == selected.id;
    bool usable(SubtitleTrackData s) =>
        s.url.isNotEmpty &&
        !_rejectedSubtitles.contains(s.id) &&
        _kindOf(s) != SubtitleKind.signsOnly &&
        (!_isTimed(s) || (again && _listeningTimed(s)));
    final position = {
      for (var i = 0; i < _externalSubtitles.length; i++)
        _externalSubtitles[i].id: i,
    };
    final own = [
      for (final s in _externalSubtitles)
        if (usable(s) && _getLanguageName(s.lang) == language) s,
    ]..sort((a, b) {
        final byRank = _copyRank(a).compareTo(_copyRank(b));
        return byRank != 0
            ? byRank
            : position[a.id]!.compareTo(position[b.id]!);
      });
    final copies = own.take(_PlayerScreenState._copiesTested).toList();
    if (!copies.any((s) => s.id == selected.id) && usable(selected)) {
      copies.add(selected);
    }
    for (final other in {'English', _titleLanguage}..remove(language)) {
      final best = _bestSubtitleIn(other);
      if (best != null && !best.isEmbedded && usable(best)) copies.add(best);
    }
    return copies;
  }

  /// Whether a copy of [copies] is yet to be tested against some sound
  /// kept.
  bool _untested(List<SubtitleTrackData> copies) {
    for (final h in _heardStretches) {
      if (h.url != _streamUrl) continue;
      for (final c in copies) {
        if (!_testedOn.contains('${c.id}@${h.start}')) return true;
      }
    }
    return false;
  }

  /// The video's names, as subtitle releases are compared with.
  String get _videoNames => '${_currentStream.title}\n${_currentStream.name}';

  /// [shown] (timed) was made from another kind of video than the one
  /// playing (a TV broadcast's for a web copy): the language's copies made
  /// from the same kind as the video, not yet timed, to go on testing — one
  /// that's timed takes over (it comes first: see SubtitleService.rank).
  /// The Mentalist S3E8 (12 Dec 2026): a broadcast copy passed first, and
  /// the web copy that fitted the whole episode was never tried again.
  List<SubtitleTrackData> _betterCopiesToTest(SubtitleTrackData shown) {
    final source = shown.translatedFrom ?? shown;
    // One made for an early or hard-coded recording: any other copy is
    // better (see _copyRank).
    final early = _madeForEarly(source);
    if (source.isEmbedded ||
        (!early && !SubtitleService.fromOtherSource(source, _videoNames))) {
      return const [];
    }
    final video = SubtitleService.sourceOf(_videoNames);
    final language = _getLanguageName(source.lang);
    return [
      for (final s in _externalSubtitles)
        if (s.id != source.id &&
            s.url.isNotEmpty &&
            !_rejectedSubtitles.contains(s.id) &&
            !_unsteady.contains(s.id) &&
            _kindOf(s) != SubtitleKind.signsOnly &&
            !_isTimed(s) &&
            _getLanguageName(s.lang) == language &&
            (early
                ? !_madeForEarly(s)
                : SubtitleService.sourceOf(s.releaseName ?? '') == video))
          s,
    ].take(_PlayerScreenState._copiesTested).toList();
  }

  /// [shown] being timed: the copies still tested against each listen
  /// (with [shown] itself first, to weigh them against: TimingRivals), or
  /// none. Timed by listening but not yet held across the video: the
  /// language's other copies, timed or not, as before it was timed — a
  /// timing heard in one part only can be wrong in the rest (The Mentalist
  /// S3E18). Held, but made from another kind of video: the ones made from
  /// the video's kind (see _betterCopiesToTest), which take over once
  /// they've held too. Otherwise (and for Sinhala, built-in subtitles and
  /// copies made for the file or retimed) as _betterCopiesToTest says.
  List<SubtitleTrackData> _rivalsToTest(SubtitleTrackData shown) {
    if (!_listeningTimed(shown)) return _betterCopiesToTest(shown);
    final held = _steady(shown);
    // Made for an early or hard-coded recording: others weighed until one
    // takes over (see _copyRank), held or not.
    final early = _madeForEarly(shown);
    if (held &&
        !early &&
        !SubtitleService.fromOtherSource(shown, _videoNames)) {
      return const [];
    }
    final video = SubtitleService.sourceOf(_videoNames);
    final language = _getLanguageName(shown.lang);
    final position = {
      for (var i = 0; i < _externalSubtitles.length; i++)
        _externalSubtitles[i].id: i,
    };
    final rivals = [
      for (final s in _externalSubtitles)
        if (s.id != shown.id &&
            s.url.isNotEmpty &&
            !_rejectedSubtitles.contains(s.id) &&
            !_unsteady.contains(s.id) &&
            _kindOf(s) != SubtitleKind.signsOnly &&
            _getLanguageName(s.lang) == language &&
            // (Settled already: nothing to weigh.)
            !(_isTimed(s) && _steady(s)) &&
            (!held ||
                (early
                    ? !_madeForEarly(s)
                    : SubtitleService.sourceOf(s.releaseName ?? '') == video)))
          s,
    ]..sort((a, b) {
        final byRank = _copyRank(a).compareTo(_copyRank(b));
        return byRank != 0
            ? byRank
            : position[a.id]!.compareTo(position[b.id]!);
      });
    if (rivals.isEmpty) return const [];
    return [shown, ...rivals.take(_PlayerScreenState._copiesTested)];
  }

  /// Whether copies other than [track]'s own are still tested against each
  /// listen while it's shown timed (see _rivalsToTest).
  bool _hasRivals(SubtitleTrackData track) {
    final source = track.translatedFrom ?? track;
    return _rivalsToTest(track).any((c) => c.id != source.id);
  }

  /// The subtitles' timing, checked by listening while the video plays: a
  /// second, silent player decodes a stretch of the sound already
  /// downloaded (watched, or buffered ahead) — the one with the most
  /// dialogue — and every copy in the language is tested against it (see
  /// _testCopies). A copy is timed once two separate stretches agree; the
  /// app switches to it. Never given up: while nothing fits, it listens on
  /// through the film (less often once the panel says so), and once timed
  /// it checks again now and then (a copy can drift). Not for subtitles
  /// built into the file or made for it, which are in time already.
  void _maybeAutoSync(Duration pos) {
    _noteWatched(pos);
    final track = _selectedSubtitle;
    // The video's own subtitles: shown at once, and checked (_checkBuiltIn).
    if (track != null && track.isEmbedded) {
      _maybeCheckBuiltIn(track, pos);
      return;
    }
    if (track == null ||
        track.isEmbedded ||
        _autoSyncing ||
        _testingCopies ||
        _isMediaOpening ||
        _switchingQuality ||
        _duration <= Duration.zero) {
      return;
    }
    final source = track.translatedFrom ?? track;
    if (!_distrusted.contains(source.id) &&
        (_referenceTimed.contains(source.id) ||
            (source.matchesFile && !_subtitleSourceConflicts(source)))) {
      return;
    }
    // Not more than every couple of seconds: picking a stretch reads every
    // line, and a failed download isn't asked for again at once.
    final now = DateTime.now();
    if (now.isBefore(_nextSyncLook)) return;
    _nextSyncLook = now.add(const Duration(seconds: 2));
    final timed = _autoSynced.contains(track.id);
    // Shown timed, but not yet held across the video, or made from another
    // kind of video: other copies still tested (see _rivalsToTest),
    // listening as often as while none is timed.
    final rivals =
        timed ? _rivalsToTest(track) : const <SubtitleTrackData>[];
    // Sound already heard: the copies (a language just picked) against it,
    // at once.
    if (_heardStretches.any((h) => h.url == _streamUrl) &&
        (timed ? _untested(rivals) : _untested(_copiesToTest(track)))) {
      unawaited(_testCopies());
      return;
    }
    // The viewer pressed sync: heard around here, paused or not.
    final asked = _resyncing == track.id;
    if ((!_isPlaying && !asked) || _isBuffering) return;
    if (timed && rivals.isNotEmpty) {
      if (pos < _nextListenAt) return;
    } else if (timed) {
      final tried = _autoSyncTries[track.id];
      if (tried != null && pos < tried.next) return;
    } else if (pos < _nextListenAt) {
      return;
    }
    // Where the talking is, by this copy's lines — or, it not downloading,
    // another's (or none: then the first free stretch), so the language's
    // other copies are still tested.
    final own = _subtitleCues[_cueKey(track)];
    if (own == null && !_cuesFailed.contains(track.url)) {
      unawaited(_cuesOf(track).then((_) {}, onError: (Object e) {
        print('[sync] subtitles not downloaded: $e');
      }));
      return;
    }
    final cues = own ??
        _copiesToTest(track)
            .map((c) => _subtitleCues[_cueKey(c)])
            .nonNulls
            .firstOrNull ??
        const <SubtitleCue>[];
    final here = pos.inMilliseconds / 1000;
    ({double start, double end})? pick(
            List<({double start, double end})> available) =>
        SubtitleSync.bestStretch(
          cues: cues,
          available: available,
          length: _PlayerScreenState._listenLength.inMilliseconds / 1000,
          heard: _listened,
          // Two answers disagree: the next heard near the latest, to tell a
          // jump in the subtitle's timing from a stray answer (see
          // _applySlicedTiming).
          near: asked ? here : _autoSyncSeen[track.id]?.listenNear,
        );
    final downloaded = _downloadedRanges(pos);
    final stretch =
        (asked ? pick(SubtitleSync.around(downloaded, here)) : null) ??
            pick(downloaded);
    if (stretch == null) return;
    _autoSync(track, from: stretch.start, to: stretch.end);
  }

  /// The video's own subtitles shown: they're usually in time with it, so
  /// they show at once — but not always (The Mentalist S2E6's built-in
  /// English, TV captions, was 2–7 s early, 2 Dec 2026), so they're
  /// checked against the sound like any other (see _checkBuiltIn): once
  /// two minutes of them have been watched (their lines are noted as
  /// they're shown: _onShownBuiltInLine), then now and then, or at once
  /// when the viewer presses sync.
  void _maybeCheckBuiltIn(SubtitleTrackData track, Duration pos) {
    _builtInShown ??= player.stream.subtitle.listen(_onShownBuiltInLine);
    if (_autoSyncing ||
        _testingCopies ||
        _isMediaOpening ||
        _switchingQuality ||
        _duration <= Duration.zero ||
        !_isPlaying ||
        _isBuffering ||
        pos < _builtInNextCheck) {
      return;
    }
    final lines = _builtInLines[track.id];
    if (lines == null || lines.length < 8) return;
    final now = DateTime.now();
    if (now.isBefore(_nextSyncLook)) return;
    _nextSyncLook = now.add(const Duration(seconds: 2));
    // Watched (so its lines were noted), not heard yet, the most talk.
    final stretch = SubtitleSync.bestStretch(
      cues: lines,
      available: _watchedRanges,
      length: _PlayerScreenState._listenLength.inMilliseconds / 1000,
      heard: _builtInHeard,
    );
    if (stretch == null) return;
    final inIt = lines
        .where((c) => c.start >= stretch.start && c.end <= stretch.end)
        .length;
    if (inIt < 8) return;
    unawaited(_checkBuiltIn(track, stretch.start, stretch.end));
  }

  /// A line of the video's own subtitles came on screen (the track shown):
  /// noted with its times in the track — mpv's, unmoved by any delay the
  /// app has given it — for _checkBuiltIn. (Not by the silent player that
  /// decodes the sound: it races through, and its changes come too fast to
  /// follow — one line of some thirty in two minutes, on a PC.)
  Future<void> _onShownBuiltInLine(List<String> shown) async {
    final track = _selectedSubtitle;
    if (track == null || !track.isEmbedded || shown.isEmpty) return;
    if (shown[0].trim().isEmpty) return;
    final url = _streamUrl;
    double? start, end;
    try {
      final mpv = player.platform as NativePlayer;
      start = double.tryParse(await mpv.getProperty('sub-start'));
      end = double.tryParse(await mpv.getProperty('sub-end'));
    } catch (_) {}
    if (start == null || end == null || end <= start) return;
    if (!mounted || _streamUrl != url || _selectedSubtitle?.id != track.id) {
      return;
    }
    final lines = _builtInLines.putIfAbsent(track.id, () => []);
    if (lines.any((c) => (c.start - start!).abs() < 0.05)) return;
    // (With its words: matched to downloaded copies' lines, see
    // _checkBuiltIn.)
    lines.add(SubtitleCue(start, end, shown[0]));
  }

  /// [track], built into the video, against a stretch of its sound
  /// watched already: its lines noted there (_onShownBuiltInLine) lined up
  /// with the talking, as a downloaded copy's would be. Moved only when two
  /// separate stretches agree on a timing [_autoSyncMinChange] or more from
  /// the one it has — and then it's no longer used to time the downloaded
  /// copies (see _builtInRefFor).
  Future<void> _checkBuiltIn(
      SubtitleTrackData track, double from, double to) async {
    final url = _streamUrl;
    _autoSyncing = true;
    var settled = false;
    final lines = [
      for (final c in _builtInLines[track.id] ?? const <SubtitleCue>[])
        if (c.end > from - 60 && c.start < to + 60) c,
    ];
    try {
      final audio = player.state.track.audio.id;
      final centre = await _soundHasCentre();
      print("[sync] checking the video's own ${track.lang} subtitles "
          '(${track.id}): ${from.round()}–${to.round()} s');
      final took = Stopwatch()..start();
      final pcm = await SubtitleSync.decodeSound(
        url,
        start: from,
        end: to,
        audioTrack: audio == 'auto' || audio == 'no' ? null : audio,
        isCancelled: () => !mounted || _streamUrl != url,
        gentle: TvDevice.isTv || VisualEffectsService().isSlowDevice,
        centreOnly: centre,
      );
      if (!mounted || _streamUrl != url) return;
      if (pcm == null || pcm.length < 60 * SubtitleSync.sampleRate) {
        print("[sync] couldn't get the sound "
            '(${pcm == null ? 'none' : '${pcm.length ~/ SubtitleSync.sampleRate} s'}'
            ' in ${took.elapsedMilliseconds} ms)');
        return;
      }
      final end = from + pcm.length / SubtitleSync.sampleRate;
      _builtInHeard.add((start: from, end: end));
      _builtInListens++;
      print('[sync] heard ${from.round()}–${end.round()} s '
          '(${took.elapsedMilliseconds} ms)');
      if (_selectedSubtitle?.id != track.id) return;
      // The language's downloaded copies against the same sound: where
      // the track can't be timed by its own lines (TV captions, on screen
      // without a gap), a copy timed clearly lends its timing through the
      // lines the two share (SubtitleLineMatch.offsetBetween).
      final language = _getLanguageName(track.lang);
      final copies = <SubtitleTrackData, List<SubtitleCue>>{};
      for (final c in _externalSubtitles
          .where((s) =>
              s.url.isNotEmpty &&
              !_rejectedSubtitles.contains(s.id) &&
              _kindOf(s) != SubtitleKind.signsOnly &&
              _getLanguageName(s.lang) == language)
          .take(6)) {
        try {
          copies[c] = await _cuesOf(c);
        } catch (_) {}
      }
      if (!mounted || _streamUrl != url) return;
      final results =
          await _findTimingsInBackground(pcm, from, [lines, ...copies.values]);
      final direct = results.first;
      print("[sync] the video's own ${track.lang} "
          '${from.round()}–${end.round()} s: $direct');
      var result = direct;
      var i = 0;
      for (final entry in copies.entries) {
        final r = results[++i];
        // (Clear on its own: two minutes are never "sure".)
        if (r == null ||
            r.score < SubtitleTimingEvidence.minScore ||
            r.margin < 0.05 ||
            (r.speed - 1).abs() > 0.001) {
          continue;
        }
        final apart =
            SubtitleLineMatch.offsetBetween(lines, entry.value, from, end);
        if (apart == null) continue;
        final lent = SubtitleSyncResult(
            delay: r.delay - apart,
            speed: 1,
            score: r.score,
            margin: r.margin,
            sure: true);
        print('[sync]   by ${entry.key.id} ($r; its lines '
            '${apart.toStringAsFixed(2)} s apart): ${lent.delay.toStringAsFixed(2)} s');
        if (result == null || lent.margin > result.margin) result = lent;
      }
      if (result == null || !mounted || _streamUrl != url) return;
      final evidence =
          _builtInSeen.putIfAbsent(track.id, SubtitleTimingEvidence.new);
      if (!evidence.confirms(result, from, end)) return;
      settled = true;
      final delay = (result.delay * 100).round() / 100;
      final shown = _selectedSubtitle?.id == track.id;
      final now = shown
          ? (delay: _subtitleDelaySeconds, speed: _subtitleSpeed)
          : _subtitleTimings[track.id] ?? (delay: 0.0, speed: 1.0);
      if (_builtInResync == track.id) _updateState(() => _builtInResync = null);
      if ((now.delay - delay).abs() < _PlayerScreenState._autoSyncMinChange &&
          (now.speed - result.speed).abs() < 0.001) {
        print("[sync] the video's own subtitles are in time");
        return;
      }
      print("[sync] the video's own subtitles are out of time: moved "
          '${delay.toStringAsFixed(2)} s, '
          'speed ${result.speed.toStringAsFixed(4)}');
      _builtInOff.add(track.id);
      await _applyConfirmedTiming(track, (delay: delay, speed: result.speed),
          at: (from + end) / 2);
    } catch (e) {
      print("[sync] checking the video's own subtitles failed: $e");
    } finally {
      _autoSyncing = false;
      if (mounted && _streamUrl == url) {
        // Once settled, checked again now and then (a copy can drift);
        // till then, listened to again soon.
        // Three answers kept with no two agreeing: less often (as when no
        // copy fits).
        final unsettled = _builtInSeen[track.id]?.heard ?? 0;
        _builtInNextCheck = _currentPosition +
            (settled
                ? _autoSyncRecheckEvery
                : unsettled >= 3
                    ? _PlayerScreenState._builtInUnsettledGap
                    : _PlayerScreenState._listenGap);
        // The viewer's check: given up after four listens with no two
        // agreeing (a fight, music): the timing it had stays.
        if (_builtInResync == track.id &&
            _builtInListens - _builtInResyncFrom >= 4) {
          print('[sync] nothing clearer found; the timing it had is kept');
          _updateState(() => _builtInResync = null);
        }
      }
    }
  }

  /// Whether the sound being heard has a centre channel (5.1, 7.1): where
  /// films put the dialogue, listened to alone (see SubtitleSync.
  /// decodeSound). Asked of the player once per copy.
  Future<bool> _soundHasCentre() async {
    final url = _streamUrl;
    final known = _centreKnown;
    if (known != null && known.url == url) return known.centre;
    var centre = false;
    try {
      final raw =
          await (player.platform as NativePlayer).getProperty('track-list');
      final list = jsonDecode(raw);
      if (list is List) {
        for (final t in list) {
          if (t is Map && t['type'] == 'audio' && t['selected'] == true) {
            final n = t['demux-channel-count'];
            final layout = '${t['demux-channels'] ?? ''}';
            centre = (n is num && n >= 6) ||
                layout.contains('5.1') ||
                layout.contains('7.1');
          }
        }
      }
    } catch (_) {}
    _centreKnown = (url: url, centre: centre);
    return centre;
  }

  /// Watching moved on to [pos]: the stretch being watched grows, or (a
  /// jump) a new one starts.
  void _noteWatched(Duration pos) {
    final step = pos - _autoSyncLastPos;
    final was = _autoSyncLastPos;
    _autoSyncLastPos = pos;
    // A jump: the waits till the next listen (by position in the video)
    // carry on from the new spot — going back doesn't stop listening.
    if (step < Duration.zero || step > const Duration(seconds: 3)) {
      Duration moved(Duration next) =>
          pos + (next > was ? next - was : Duration.zero);
      _nextListenAt = moved(_nextListenAt);
      _autoSyncTries.updateAll((_, t) => (tries: t.tries, next: moved(t.next)));
    }
    final at = pos.inMilliseconds / 1000;
    final last = _watchedRanges.lastOrNull;
    if (last != null &&
        step >= Duration.zero &&
        step <= const Duration(seconds: 3) &&
        at >= last.end - 0.5) {
      _watchedRanges.last = (start: last.start, end: at);
    } else if (last == null || at != last.end) {
      _watchedRanges.add((start: at, end: at));
    }
  }

  /// The video downloaded here, in seconds: what's been watched, and what
  /// the player has buffered ahead of [pos] — listening there never waits
  /// for the download, nor competes with playback for it.
  List<({double start, double end})> _downloadedRanges(Duration pos) {
    final at = pos.inMilliseconds / 1000;
    final ahead = player.state.buffer.inMilliseconds / 1000;
    final downloaded = _downloadedAhead(at);
    final ranges = [
      ..._watchedRanges,
      if (ahead > at) (start: at, end: ahead),
      if (downloaded != null && downloaded > at) (start: at, end: downloaded),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final merged = <({double start, double end})>[];
    for (final r in ranges) {
      final last = merged.lastOrNull;
      if (last != null && r.start <= last.end + 1) {
        if (r.end > last.end) merged.last = (start: last.start, end: r.end);
      } else {
        merged.add(r);
      }
    }
    return merged;
  }

  /// How far into the video (seconds) the torrent has downloaded without a
  /// gap from where it's being read — often minutes past the player's own
  /// read-ahead (60 s at most) — so listening needn't wait for the viewer
  /// to reach a stretch: subtitles were timed only after some 4 minutes of
  /// watching (two separate 2-minute stretches), 5 on a tester's TV (Ant-
  /// Man and the Wasp, 2 Dec 2026). From the engine's report: how many
  /// bytes past its read position it has, which it gives as seconds by its
  /// own guess of the bitrate from the file's size (undone here, then
  /// turned into time by the real length), with a margin, as a video's
  /// bitrate varies. Null when it can't tell (not a torrent, or the player
  /// reading somewhere else: a file's index at its end).
  double? _downloadedAhead(double at) {
    final total = _duration.inMilliseconds / 1000;
    if (total <= 0) return null;
    final StreamInfo? info;
    try {
      info = LibtorrentFlutter.instance.getStreamInfo(_streamId);
    } catch (_) {
      return null;
    }
    if (info == null || info.fileSize <= 0 || info.bufferPieces <= 0) {
      return null;
    }
    final size = info.fileSize;
    // The engine's guess of the length, by size (torrent_bridge.cpp).
    final guess = size < 400 << 20
        ? 3600.0
        : size < 1 << 30
            ? 5400.0
            : size < 3 << 30
                ? 6600.0
                : size < 8 << 30
                    ? 7200.0
                    : 9000.0;
    final head = info.readHead / size * total;
    if (head < at - 30 || head > at + 300) return null;
    final end = math.min(total,
        (info.readHead + info.bufferSeconds * size / guess) / size * total);
    final safe = head + (end - head) * 0.85 - 10;
    return safe > head ? safe : null;
  }

  /// Listens to the sound from [from] to [to] seconds (a second, silent
  /// player: SubtitleSync.decodeSound) — kept, and every copy tested
  /// against it (_testCopies); or, [track] being timed already, checked
  /// against it again, and moved if two separate stretches agree on
  /// another timing.
  Future<void> _autoSync(
    SubtitleTrackData track, {
    required double from,
    required double to,
  }) async {
    final url = _streamUrl;
    final checking = !_autoSynced.contains(track.id);
    _autoSyncing = true;
    _listened.add((start: from, end: to));
    // The screen's frames meanwhile: how long the screen's thread (which
    // also shows the video) was held up, logged — a TV's video stuttered
    // while subtitles were synced.
    var frames = 0, late = 0;
    var worst = Duration.zero;
    void onFrames(List<FrameTiming> timings) {
      for (final t in timings) {
        frames++;
        final busy = t.buildDuration;
        if (busy > const Duration(milliseconds: 16)) late++;
        if (busy > worst) worst = busy;
      }
    }

    SchedulerBinding.instance.addTimingsCallback(onFrames);
    // And the video's own dropped frames (what a viewer sees as stutter).
    Future<int> dropped() async {
      try {
        final mpv = player.platform as NativePlayer;
        return int.tryParse(await mpv.getProperty('frame-drop-count')) ?? 0;
      } catch (_) {
        return 0;
      }
    }

    final droppedBefore = await dropped();
    final took = Stopwatch()..start();
    print('[sync] listening: ${from.round()}–${to.round()} s of the video'
        '${await _soundHasCentre() ? ' (centre channel)' : ''}, '
        'for ${track.lang} subtitles (${track.id})'
        '${checking ? '' : ', checking again'}');
    try {
      final audio = player.state.track.audio.id;
      final centre = await _soundHasCentre();
      final pcm = await SubtitleSync.decodeSound(
        url,
        start: from,
        end: to,
        audioTrack: audio == 'auto' || audio == 'no' ? null : audio,
        // Stop as soon as the player closes or the video changes.
        isCancelled: () => !mounted || _streamUrl != url,
        // Gently on a TV or a slow phone, where it made the video stutter.
        gentle: TvDevice.isTv || VisualEffectsService().isSlowDevice,
        centreOnly: centre,
      );
      if (!mounted || _streamUrl != url) return;
      if (pcm == null || pcm.length < 60 * SubtitleSync.sampleRate) {
        print("[sync] couldn't get the sound "
            '(${pcm == null ? 'none' : '${pcm.length ~/ SubtitleSync.sampleRate} s'}'
            ' in ${took.elapsedMilliseconds} ms)');
        return;
      }
      final end = from + pcm.length / SubtitleSync.sampleRate;
      print('[sync] heard ${from.round()}–${end.round()} s '
          '(${took.elapsedMilliseconds} ms)');
      _heardStretches.add((url: url, start: from, end: end, pcm: pcm));
      _noteHeard(from, end);
      if (_heardStretches.length > _PlayerScreenState._stretchesKept) {
        _heardStretches.removeAt(0);
      }
      if (!checking) {
        // Others still weighed against it (see _rivalsToTest): first, as
        // they may rule its timing out and switch to one that fits.
        if (_hasRivals(track)) await _testCopies();
        if (mounted &&
            _streamUrl == url &&
            _selectedSubtitle?.id == track.id &&
            _autoSynced.contains(track.id)) {
          await _recheckTiming(track, url, from, end, pcm);
        }
      }
    } catch (e) {
      print('[sync] failed: $e');
    } finally {
      _autoSyncing = false;
      if (mounted && _streamUrl == url) {
        if (checking) {
          _nextListenAt = _currentPosition +
              (_subtitleTiming == _SubtitleTiming.noFit
                  ? _PlayerScreenState._noFitGap
                  : _PlayerScreenState._listenGap);
        } else {
          _autoSyncTries[track.id] =
              (tries: 0, next: _currentPosition + _autoSyncRecheckEvery);
          _nextListenAt = _currentPosition + _PlayerScreenState._listenGap;
        }
        // The viewer's waiting (see _resyncSubtitles): the next at once.
        if (_resyncing != null) _nextListenAt = Duration.zero;
      }
    }
    if (mounted && _streamUrl == url && checking) await _testCopies();
    // Paused, the video's position doesn't tick: the next listen of a sync
    // the viewer asked for is started from here.
    if (mounted && _streamUrl == url && _resyncing != null && !_isPlaying) {
      Future<void>.delayed(const Duration(milliseconds: 2100), () {
        if (mounted &&
            _streamUrl == url &&
            _resyncing != null &&
            !_isPlaying) {
          _maybeAutoSync(_currentPosition);
        }
      });
    }
    SchedulerBinding.instance.removeTimingsCallback(onFrames);
    final droppedNow = mounted ? await dropped() - droppedBefore : 0;
    print('[frames] while listening: $frames frames, $late over 16 ms, '
        'the longest ${worst.inMilliseconds} ms; '
        '$droppedNow video frames dropped');
  }

  /// [track], timed already, against another stretch of the sound: moved
  /// only when two separate stretches agree on a timing [_autoSyncMinChange]
  /// or more from the one it has.
  Future<void> _recheckTiming(SubtitleTrackData track, String url, double start,
      double end, Int16List pcm) async {
    final cues = await _cuesOf(track);
    // (Worked out already when it was weighed against others: _testCopies.)
    final key = '${track.id}@$start';
    final result = _answers.containsKey(key)
        ? _answers[key]
        : (await _findTimingsInBackground(pcm, start, [cues])).single;
    _testedOn.add(key);
    print('[sync] ${track.lang} again ${start.round()}–${end.round()} s: '
        '$result');
    if (result == null || !mounted || _streamUrl != url) return;
    // Fits here: noted (see TimingRivals); once that's ten minutes from
    // another such stretch, its timing has held across the video.
    final here = _timingAt(track, start, end, result);
    if (_listeningTimed(track) &&
        here != null &&
        TimingRivals.agrees(result, here) &&
        _noteFits(track, start, end)) {
      await _rebuildAvailableSubtitles();
    }
    if (await _followDrift(track, result, (start + end) / 2)) return;
    final evidence =
        _autoSyncSeen.putIfAbsent(track.id, SubtitleTimingEvidence.new);
    if (!evidence.confirms(result, start, end)) return;
    // Off by different amounts in different parts: in slices.
    if (await _applySlicedTiming(track, evidence.slices(cues))) return;
    final delay = (result.delay * 100).round() / 100;
    final selected = _selectedSubtitle?.id == track.id;
    var now = selected
        ? (delay: _subtitleDelaySeconds, speed: _subtitleSpeed)
        : _subtitleTimings[track.id];
    // Its file carries the timing (in slices, or drifting): the timing
    // there, not the player's none.
    final points = _driftPoints[track.id];
    final overall = _subtitleTimings['drift:${track.id}'];
    if (_driftPaths.containsKey(track.id) &&
        overall != null &&
        points != null &&
        points.isNotEmpty) {
      final own = (start + end) / 2 - result.delay;
      var here = points.first;
      for (final p in points) {
        if ((p.at - own).abs() < (here.at - own).abs()) here = p;
      }
      now = (delay: here.delay, speed: overall.speed);
    }
    if (now != null &&
        (now.delay - delay).abs() < _PlayerScreenState._autoSyncMinChange &&
        (now.speed - result.speed).abs() < 0.001) {
      print('[sync] still in time');
      return;
    }
    print('[sync] moved: ${result.delay.toStringAsFixed(2)} s, '
        'speed ${result.speed.toStringAsFixed(4)}');
    await _applyConfirmedTiming(track, (delay: delay, speed: result.speed),
        at: (start + end) / 2, agreed: evidence.agreed);
  }

  /// A clear answer for [track] (timed already) at [at] seconds of the
  /// video, a little off from its timing there: the subtitles drift from
  /// this copy (made for a slightly different cut — Street Fighter's DONNY
  /// subtitle was 42.3 s early at 52 min, 47.1 s at 57 min), so they're
  /// retimed piece by piece (SubtitleRetime) to the delays found along
  /// the way, rather than one delay for the whole film. Only for a strong
  /// answer within [_driftReach] of the timing there; a bigger jump needs
  /// two stretches agreeing, as before. Whether it was taken.
  Future<bool> _followDrift(
      SubtitleTrackData track, SubtitleSyncResult result, double at) async {
    final points = _driftPoints[track.id];
    // Its overall timing (while drifting, the file carries the timing and
    // the player none: see below).
    final timing =
        _subtitleTimings['drift:${track.id}'] ?? _subtitleTimings[track.id];
    if (points == null || points.isEmpty || timing == null) return false;
    // Not for Sinhala (made from English as it comes), nor one retimed
    // against references already.
    if (track.translatedFrom != null || _retimedPaths.containsKey(track.id)) {
      return false;
    }
    final strong = result.score >= 0.15 && result.margin >= 0.05;
    if (!strong || (result.speed - timing.speed).abs() > 0.001) return false;
    // Points are along the subtitle's own time (as TimingMap reads them,
    // and slices' jumps are placed): the video's less the delay there.
    final own = at - result.delay;
    var here = points.first;
    for (final p in points) {
      if ((p.at - own).abs() < (here.at - own).abs()) here = p;
    }
    final off = (result.delay - here.delay).abs();
    if (off > _PlayerScreenState._driftReach) return false;
    points
      ..add((at: own, delay: (result.delay * 100).round() / 100))
      ..sort((a, b) => a.at.compareTo(b.at));
    if (points.length > 40) points.removeAt(0);
    if (off < _PlayerScreenState._autoSyncMinChange) {
      print('[sync] still in time here');
      return true;
    }
    final delays = points.map((p) => p.delay);
    final spread = delays.reduce(math.max) - delays.reduce(math.min);
    if (spread < _PlayerScreenState._autoSyncMinChange) return true;
    print('[sync] drifting: ${result.delay.toStringAsFixed(2)} s at '
        '${(at / 60).toStringAsFixed(1)} min (was ${here.delay} s there); '
        'retimed piece by piece');
    final url = _streamUrl;
    try {
      final text = await _subtitleText(track);
      final map = TimingMap(timing.speed, [
        for (final p in points) (at: p.at, delay: p.delay),
      ]);
      final retimed = SubtitleRetime.retime(text, map);
      final ext = _subtitleExtension(text);
      final temp = await getTemporaryDirectory();
      final file = File('${temp.path}${Platform.pathSeparator}'
          'popcorn_drift_${track.id}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await file.writeAsString(retimed);
      if (!mounted || _streamUrl != url) {
        await file.delete();
        return true;
      }
      final old = _driftPaths[track.id];
      _driftPaths[track.id] = file.path;
      if (old != null) File(old).delete().ignore();
      if (_selectedSubtitle?.id == track.id) {
        _updateState(() {
          _subtitleDelaySeconds = 0;
          _subtitleSpeed = 1;
        });
        await _applySubtitleTimingToMpv();
        await _applySubtitleTrackToPlayer(track);
      }
      // The file carries the timing now; [timing] stays as its overall one
      // (kept for next time, and for going back to it).
      _subtitleTimings[track.id] = (delay: 0.0, speed: 1.0);
      _subtitleTimings['drift:${track.id}'] = timing;
    } catch (e) {
      print('[sync] retiming for drift failed: $e');
    }
    return true;
  }

  /// [slices] for [track] — off by different amounts in different parts of
  /// the film, each part's timing confirmed by two separate stretches (see
  /// SubtitleSlicing) — taken: its file retimed slice by slice (the jumps
  /// at the longest pauses between lines), kept (with the delay of the
  /// slice playing, which is what older app versions and the Sinhala made
  /// from it go by), and shown if it's the one on screen. Later drift is
  /// followed within each slice (_followDrift). Whether it was taken: not
  /// for null (one timing), the same slices again, Sinhala made from
  /// English, or a copy retimed against references.
  Future<bool> _applySlicedTiming(
      SubtitleTrackData track, SubtitleSlices? slices,
      {bool remember = true}) async {
    if (slices == null ||
        track.translatedFrom != null ||
        _retimedPaths.containsKey(track.id)) {
      return false;
    }
    final had = _slicePlans[track.id];
    if (had != null && had.sameAs(slices)) return false;
    final url = _streamUrl;
    final here = (delay: slices.delayAt(_currentPosition.inMilliseconds / 1000),
        speed: slices.speed);
    print('[sync] ${track.lang} ${track.id} in slices: $slices');
    try {
      final text = await _subtitleText(track);
      final map = slices.map;
      final retimed = SubtitleRetime.retime(text, map);
      final ext = _subtitleExtension(text);
      final temp = await getTemporaryDirectory();
      final file = File('${temp.path}${Platform.pathSeparator}'
          'popcorn_slices_${track.id}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await file.writeAsString(retimed);
      if (!mounted || _streamUrl != url) {
        await file.delete();
        return true;
      }
      final old = _driftPaths[track.id];
      _driftPaths[track.id] = file.path;
      if (old != null) File(old).delete().ignore();
      _slicePlans[track.id] = slices;
      _autoSynced.add(track.id);
      // The file carries the timing; the player none (see _followDrift).
      _subtitleTimings[track.id] = (delay: 0.0, speed: 1.0);
      _subtitleTimings['drift:${track.id}'] = here;
      _driftPoints[track.id] = [...map.points];
      _autoSyncTries[track.id] =
          (tries: 0, next: _currentPosition + _autoSyncRecheckEvery);
      if (remember) {
        unawaited(SubtitleTimingStore()
            .remember(_timingKey(track), here, pieces: map.points));
      }
      if (_selectedSubtitle?.id == track.id) {
        _updateState(() {
          _subtitleDelaySeconds = 0;
          _subtitleSpeed = 1;
        });
        await _applySubtitleTimingToMpv();
        await _applySubtitleTrackToPlayer(track);
      } else if (_selectedSubtitle?.translatedFrom?.id == track.id) {
        // The Sinhala shown is made from it: the slice playing's timing.
        await _followSourceTiming();
      }
    } catch (e) {
      print('[sync] retiming in slices failed: $e');
      return false;
    }
    return true;
  }

  /// Series: where [s]'s timing carries over between episodes — the show,
  /// the video's release (group and kind of source) and the subtitle's.
  /// Null when either release is too vague to tell.
  String? _seriesTimingKey(SubtitleTrackData s) {
    if (widget.details.type != 'tv') return null;
    final videoName = _currentStream.title.split('\n').first;
    final videoGroup = _releaseGroupOf(videoName);
    final subGroup =
        s.releaseGroup?.toLowerCase() ?? _releaseGroupOf(s.releaseName ?? '');
    if (videoGroup == null || subGroup == null) return null;
    return '${widget.details.id}|$videoGroup|'
        '${SubtitleService.sourceOf(videoName)}|$subGroup|'
        '${SubtitleService.sourceOf(s.releaseName ?? '')}';
  }

  static final _releaseGroupPattern = RegExp(
      r'-([A-Za-z0-9]+)(?:\[[^\]]*\])?(?:\.(?:mkv|mp4|avi|srt|ass))?\s*$');

  /// The release group at the end of a release name ("…H264-NTb" → "ntb").
  static String? _releaseGroupOf(String name) =>
      _releaseGroupPattern.firstMatch(name.trim())?.group(1)?.toLowerCase();

  static const _seriesTimingsKey = 'subtitle_series_timings';

  /// The series timings (see _seriesTimingKey), read once.
  Future<void> _loadSeriesTimings() async {
    if (_seriesTimings != null) return;
    final prefs = await SharedPreferences.getInstance();
    final found = <String, ({double delay, double speed})>{};
    try {
      final raw = jsonDecode(prefs.getString(_seriesTimingsKey) ?? '{}');
      if (raw is Map) {
        for (final e in raw.entries) {
          final v = e.value;
          if (v is Map && v['d'] is num && v['s'] is num) {
            found['${e.key}'] = (
              delay: (v['d'] as num).toDouble(),
              speed: (v['s'] as num).toDouble(),
            );
          }
        }
      }
    } catch (_) {}
    _seriesTimings = found;
  }

  /// [s]'s timing confirmed: kept for the series' next episodes.
  Future<void> _rememberSeriesTiming(
      SubtitleTrackData s, ({double delay, double speed}) timing) async {
    final key = _seriesTimingKey(s);
    if (key == null || SubtitleTest.bad) return;
    (_seriesTimings ??= {})[key] = timing;
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> stored;
    try {
      stored = Map<String, dynamic>.from(
          jsonDecode(prefs.getString(_seriesTimingsKey) ?? '{}') as Map);
    } catch (_) {
      stored = {};
    }
    stored[key] = {
      'd': timing.delay,
      's': timing.speed,
      't': DateTime.now().millisecondsSinceEpoch,
    };
    // The 200 latest.
    if (stored.length > 200) {
      final byAge = stored.entries.toList()
        ..sort((a, b) => ((a.value as Map)['t'] as num? ?? 0)
            .compareTo((b.value as Map)['t'] as num? ?? 0));
      for (final e in byAge.take(stored.length - 200)) {
        stored.remove(e.key);
      }
    }
    await prefs.setString(_seriesTimingsKey, jsonEncode(stored));
  }

  /// What listening's found for [c] so far — on a series, starting from
  /// the timing its releases had in an earlier episode (see
  /// _seriesTimingKey), so one listen agreeing confirms it.
  SubtitleTimingEvidence _evidenceFor(SubtitleTrackData c) {
    // A TV broadcast's copy for a video that isn't (or the reverse): two
    // stretches far apart, as its timing can change at each ad break; and
    // not from an earlier episode, cut at other places. So too a copy
    // whose timing was ruled out where another fitted (see _dropTiming).
    final broadcast = !c.isEmbedded &&
        (SubtitleService.broadcastMismatch(c, _videoNames) ||
            _unsteady.contains(c.id));
    final evidence = SubtitleTimingEvidence(
        minApart: broadcast ? _PlayerScreenState._broadcastApart : 0);
    // Nor when the viewer pressed sync: this episode's own doubted timing
    // is among those kept for the series.
    final key =
        broadcast || _resyncing != null ? null : _seriesTimingKey(c);
    final known =
        key == null || SubtitleTest.bad ? null : _seriesTimings?[key];
    if (known != null) {
      evidence.seed(known.delay, known.speed);
      print('[sync] ${c.id}: starting from the earlier episode\'s timing '
          '(${known.delay} s)');
    }
    return evidence;
  }

  /// [track]'s timing confirmed: kept (for this copy, next time too), and
  /// put on screen if it's the one shown. [agreed]: the stretches that
  /// confirmed it (see TimingRivals).
  Future<void> _applyConfirmedTiming(
      SubtitleTrackData track, ({double delay, double speed}) timing,
      {double? at,
      List<({double start, double end})> agreed = const []}) async {
    _autoSynced.add(track.id);
    _subtitleTimings[track.id] = timing;
    // A new timing: where it's been heard to fit starts afresh.
    _held.remove(track.id);
    _agreedAt[track.id] = [...agreed];
    final held = TimingRivals.heldAcross(agreed);
    if (held) _held.add(track.id);
    _subtitleTimings.remove('drift:${track.id}');
    _slicePlans.remove(track.id);
    // One timing for the film again: points along it start afresh.
    _driftPoints[track.id] = [
      if (at != null) (at: at - timing.delay, delay: timing.delay),
    ];
    final drifted = _driftPaths.remove(track.id);
    if (drifted != null) File(drifted).delete().ignore();
    unawaited(_rememberSeriesTiming(track, timing));
    _autoSyncTries[track.id] =
        (tries: 0, next: _currentPosition + _autoSyncRecheckEvery);
    // (Not for one shown retimed: the timing's on top of its retimed copy,
    // which next time may not be.)
    if (!_retimedPaths.containsKey((track.translatedFrom ?? track).id)) {
      unawaited(_rememberTiming(track, timing: timing, held: held));
    }
    if (_selectedSubtitle?.id == track.id) {
      _updateState(() {
        _subtitleDelaySeconds = timing.delay;
        _subtitleSpeed = timing.speed;
      });
      await _applySubtitleTimingToMpv();
      if (drifted != null) await _applySubtitleTrackToPlayer(track);
    } else if (_selectedSubtitle?.translatedFrom?.id == track.id) {
      // The Sinhala shown is made from it: in time too.
      await _followSourceTiming();
    } else if (_selectedSubtitle case final shown?
        when shown.translatedFrom != null && !_isTimed(shown)) {
      // The Sinhala shown is made from a copy not yet in time, and this
      // one is: made from this one instead (see _sinhalaTrack).
      unawaited(_rebuildAvailableSubtitles());
    }
  }

  /// Notes the video's sound from [from] to [to] seconds as heard (see
  /// _heardEnough), merged with what was heard before.
  void _noteHeard(double from, double to) {
    final ranges = [..._heardRanges, (start: from, end: to)]
      ..sort((a, b) => a.start.compareTo(b.start));
    _heardRanges.clear();
    for (final r in ranges) {
      final last = _heardRanges.lastOrNull;
      if (last != null && r.start <= last.end) {
        if (r.end > last.end) {
          _heardRanges.last = (start: last.start, end: r.end);
        }
      } else {
        _heardRanges.add(r);
      }
    }
  }

  /// Whether enough of the video has been heard, in all, to say none of a
  /// language's subtitles fit ([_PlayerScreenState._noFitHeard]).
  bool get _heardEnough =>
      _heardRanges.fold<double>(0, (sum, r) => sum + (r.end - r.start)) >=
      _PlayerScreenState._noFitHeard.inSeconds;

  /// Every copy to test (_copiesToTest) against every stretch of sound kept
  /// it hasn't been yet: a fraction of a second each, off the screen's
  /// thread. Copies whose length rules them out are left out for good. A
  /// copy two separate stretches agree on is timed — and switched to, if
  /// it's in the language being watched; another language's lends its
  /// timing (see _retimeFromReferences). After [_noFitAfter] stretches with
  /// none of the language's fitting, the panel says so.
  Future<void> _testCopies() async {
    final track = _selectedSubtitle;
    if (_testingCopies || track == null) return;
    // Timed already: the copies still weighed against it (see
    // _rivalsToTest), itself among them.
    final rivals = _isTimed(track) ? _rivalsToTest(track) : null;
    if (rivals != null && rivals.isEmpty) return;
    final url = _streamUrl;
    final copies = rivals ?? _copiesToTest(track);
    if (copies.isEmpty) return;
    _testingCopies = true;
    final confirmed = <SubtitleTrackData>[];
    var rejected = false;
    var reranked = false;
    try {
      final cues = <String, List<SubtitleCue>>{};
      await Future.wait(copies.map((c) async {
        try {
          cues[c.id] = await _cuesOf(c);
        } catch (e) {
          print('[sync] ${c.id} not downloaded: $e');
        }
      }));
      if (!mounted || _streamUrl != url) return;
      for (final c in copies) {
        final lines = cues[c.id];
        if (lines == null || c.translatedFrom != null || _fitsLength(lines)) {
          continue;
        }
        final last = lines.fold<double>(0, (m, l) => l.end > m ? l.end : m);
        print("[subtitles] ${c.id} doesn't fit: last line at ${last.round()} "
            's, video ${_duration.inSeconds} s long');
        _rejectedSubtitles.add(c.id);
        cues.remove(c.id);
        rejected = true;
      }
      for (final h in [..._heardStretches]) {
        // (Let go meanwhile: the viewer pressed sync.)
        if (h.url != url || !_heardStretches.contains(h)) continue;
        final batch = [
          for (final c in copies)
            if (!_testedOn.contains('${c.id}@${h.start}')) c,
        ];
        // Not downloadable, or ruled out: not tried again on this sound.
        for (final c in batch) {
          if (cues[c.id] == null) _testedOn.add('${c.id}@${h.start}');
        }
        batch.removeWhere((c) => cues[c.id] == null);
        if (batch.isEmpty) continue;
        final took = Stopwatch()..start();
        final List<SubtitleSyncResult?> results;
        try {
          results = await _findTimingsInBackground(
              h.pcm, h.start, [for (final c in batch) cues[c.id]!]);
        } catch (e) {
          // Not tried again on this sound (it would fail again).
          print('[sync] testing failed: $e');
          for (final c in batch) {
            _testedOn.add('${c.id}@${h.start}');
          }
          continue;
        }
        if (!mounted || _streamUrl != url) return;
        if (!_heardStretches.contains(h)) continue;
        print('[sync] ${batch.length} subtitles against '
            '${h.start.round()}–${h.end.round()} s '
            '(${took.elapsedMilliseconds} ms):');
        // Copies timed by listening, weighed against each other here (see
        // TimingRivals): where each fits, and which this stretch rules out.
        final timedHere = <String,
            ({SubtitleSyncResult answer, ({double delay, double speed}) timing})>{};
        for (var i = 0; i < batch.length; i++) {
          final c = batch[i];
          final r = results[i];
          _answers['${c.id}@${h.start}'] = r;
          if (r == null || !_listeningTimed(c)) continue;
          final timing = _timingAt(c, h.start, h.end, r);
          if (timing == null) continue;
          timedHere[c.id] = (answer: r, timing: timing);
          if (TimingRivals.agrees(r, timing) && _noteFits(c, h.start, h.end)) {
            reranked = true;
          }
        }
        // (The viewer having pressed sync, none is spared: one that held
        // before but is out here, where another fits, goes.)
        final out = TimingRivals.outOfTime(timedHere, {
          if (_resyncing == null)
            for (final c in batch)
              if (_steady(c)) c.id,
        });
        for (var i = 0; i < batch.length; i++) {
          final c = batch[i];
          final r = results[i];
          _testedOn.add('${c.id}@${h.start}');
          print('[sync]   ${c.lang} ${c.id}: $r');
          if (r != null && out.contains(c.id)) {
            _dropTiming(c, r);
            reranked = true;
            continue;
          }
          // One timed by listening, not shown (the one shown is checked by
          // _recheckTiming): moved when two separate stretches agree on
          // another timing, as the one shown is — timed in the noisy first
          // minutes, it was never moved again (The Mentalist S3E18's DVD
          // copy: -0.9 s there, -0.3 s through the next ten).
          final timing = timedHere[c.id]?.timing;
          if (r != null &&
              timing != null &&
              _selectedSubtitle?.id != c.id &&
              !_driftPaths.containsKey(c.id)) {
            final evidence =
                _autoSyncSeen.putIfAbsent(c.id, () => _evidenceFor(c));
            if (evidence.confirms(r, h.start, h.end) &&
                ((r.delay - timing.delay).abs() >=
                        _PlayerScreenState._autoSyncMinChange ||
                    (r.speed - timing.speed).abs() >= 0.001)) {
              print('[sync] ${c.lang} ${c.id} moved: two stretches agree on '
                  '${r.delay.toStringAsFixed(2)} s');
              await _applyConfirmedTiming(
                  c, (delay: (r.delay * 100).round() / 100, speed: r.speed),
                  at: (h.start + h.end) / 2, agreed: evidence.agreed);
              reranked = true;
              if (!mounted || _streamUrl != url) return;
            }
            continue;
          }
          if (r == null || _autoSynced.contains(c.id)) continue;
          final evidence =
              _autoSyncSeen.putIfAbsent(c.id, () => _evidenceFor(c));
          if (!evidence.confirms(r, h.start, h.end)) continue;
          if (await _applySlicedTiming(c, evidence.slices(cues[c.id]!))) {
            confirmed.add(c);
            if (!mounted || _streamUrl != url) return;
            continue;
          }
          print('[sync] ${c.lang} ${c.id} timed: two stretches agree on '
              '${r.delay.toStringAsFixed(2)} s');
          await _applyConfirmedTiming(
              c, (delay: (r.delay * 100).round() / 100, speed: r.speed),
              at: (h.start + h.end) / 2, agreed: evidence.agreed);
          confirmed.add(c);
          if (!mounted || _streamUrl != url) return;
        }
      }
    } catch (e) {
      print('[sync] testing failed: $e');
    } finally {
      _testingCopies = false;
    }
    if (!mounted || _streamUrl != url) return;
    final language = _getLanguageName(track.lang);
    if (confirmed.isNotEmpty || rejected || reranked) {
      // A timed copy of the language now comes first: switched to (or one
      // whose timing held, or the next, the shown one's ruled out). One of
      // another language: the language's retimed against it.
      if (confirmed.isNotEmpty) _noFitLanguage = null;
      await _rebuildAvailableSubtitles();
      _retimeSelected();
    }
    final shown = _selectedSubtitle;
    if (shown != null &&
        !_isTimed(shown) &&
        _resyncing != shown.id &&
        _getLanguageName(shown.lang) == language &&
        _noFitLanguage != language) {
      // Every copy of the language tested against enough separate
      // stretches (or ruled out by its length), and none fits: said so
      // (listening goes on).
      final own = [
        for (final c in _copiesToTest(shown))
          if (_getLanguageName(c.lang) == language) c,
      ];
      // (And not before enough of the video's been heard: see
      // _PlayerScreenState._noFitHeard.)
      final heardEnough = _heardEnough &&
          (own.isEmpty ||
              own.every((c) =>
                  _testedOn.where((k) => k.startsWith('${c.id}@')).length >=
                  _PlayerScreenState._noFitAfter));
      if (heardEnough) {
        print('[sync] none of the $language subtitles fit so far; '
            'listening on');
        _noFitLanguage = language;
      }
    }
    // A sync the viewer asked for: done once the subtitles shown are timed
    // (theirs, or another copy switched to) — or, every copy heard enough
    // and none fitting, the panel says so.
    final asked = _resyncing;
    if (asked != null &&
        shown != null &&
        shown.id == asked &&
        !_isTimed(shown)) {
      final own = [
        for (final c in _copiesToTest(shown))
          if (_getLanguageName(c.lang) == language) c,
      ];
      if (own.isEmpty ||
          own.every((c) =>
              _testedOn.where((k) => k.startsWith('${c.id}@')).length >=
              _PlayerScreenState._noFitAfter)) {
        if (_resyncKept != null) {
          _keepTimingAfterResync(shown);
        } else {
          print('[sync] none of the $language subtitles fit so far');
          _resyncing = null;
          _noFitLanguage = language;
        }
      }
    } else if (asked != null) {
      _resyncing = null;
      _resyncKept = null;
    }
    if (mounted) _updateState(() {});
  }

  /// [track]'s text (an SRT, VTT or ASS file), downloaded once.
  Future<String> _subtitleText(SubtitleTrackData track) async {
    // Sinhala made from English: the English's lines, at the same times.
    if (track.translatedFrom != null) return _englishFor(track.translatedFrom!);
    if (SubtitleDownloads.onWeb(track.url)) {
      return _subtitleDownloads.text(track.url);
    }
    // A copy kept on the device (the copy's own, SubtitleTest).
    return _subtitleTexts[track.url] ??= await File(track.url).readAsString();
  }

  /// [track] retimed against reference subtitles, in any language — what's
  /// compared is when lines are on screen — piece by piece along the video
  /// (SubtitleRetime). One known to fit this very copy is enough on its
  /// own: made for this file, or timed by listening (two stretches agreed;
  /// its timing applied first). Otherwise two made for a copy like this
  /// one (its kind of source: Blu-ray, web, TV), from different release
  /// groups, have to agree. Instant beside listening, which needs minutes
  /// of sound — and right where a subtitle drifts from the copy: Ghosts
  /// S1E8's web-rip English one is 2.6 s off its Blu-ray copy at the start
  /// and 5.6 s by the end, in steps at the ad breaks, which no one delay
  /// fits. Tried again whenever the references change (a subtitle made for
  /// the file found late, another timed by listening); meanwhile listening
  /// goes on.
  Future<void> _retimeFromReferences(SubtitleTrackData track) async {
    if (!mounted || _closing) return;
    // Sinhala made from English: the English is retimed, and the Sinhala
    // follows it (see below).
    if (track.translatedFrom != null) {
      return _retimeFromReferences(track.translatedFrom!);
    }
    // (Timed by listening: kept — its own sound's say beats another
    // subtitle's.)
    if (track.isEmbedded ||
        _retimedPaths.containsKey(track.id) ||
        _referenceTimed.contains(track.id) ||
        _autoSynced.contains(track.id) ||
        // Doubted by the viewer: only listening says.
        _distrusted.contains(track.id) ||
        (track.matchesFile && !_subtitleSourceConflicts(track))) {
      return;
    }
    // The video has its own subtitles in its language: timed by their
    // lines instead (_followBuiltInLines), in seconds and exactly. Other
    // languages' subtitles shifted The Mentalist S1E6's 1.2 s out
    // (24 Nov 2026).
    if (_builtInRefFor(track) != null) return;
    final stream = _currentStream;
    final video = '${stream.title}\n${stream.name}';
    bool usable(SubtitleTrackData s) =>
        s.id != track.id &&
        s.url.isNotEmpty &&
        !_rejectedSubtitles.contains(s.id) &&
        _kindOf(s) != SubtitleKind.signsOnly;
    // Known to fit this copy: made for the file, or timed by listening.
    final fitting = [
      for (final s in _externalSubtitles)
        if (usable(s) &&
            ((s.matchesFile && !_subtitleSourceConflicts(s)) ||
                (_autoSynced.contains(s.id) && _subtitleTimings[s.id] != null)))
          s,
    ];
    // Made for a copy like it: two that agree. (Not for one made for this
    // release, as in time as they are.)
    final alike = SubtitleTest.bad ||
            SubtitleService.sourceOf(video) == null ||
            SubtitleService.likeness(track, video) >= 4
        ? <SubtitleTrackData>[]
        : ([
            for (final s in _externalSubtitles)
              if (usable(s) &&
                  !fitting.contains(s) &&
                  SubtitleService.likeness(s, video) >= 2)
                s,
          ]..sort((a, b) => SubtitleService.likeness(b, video)
            .compareTo(SubtitleService.likeness(a, video))));
    if (fitting.isEmpty && alike.length < 2) return;
    // (Ones that can't be downloaded for now aren't waited for.)
    bool there(SubtitleTrackData s) => !_subtitleDownloads.isAway(s.url);
    final picked = [
      ...fitting.where(there).take(2),
      ...alike.where(there).take(4),
    ];
    if (picked.isEmpty || !there(track)) return;
    // The same references as last time: no use trying again.
    final signature = picked.map((r) => r.id).join(',');
    if (_retimedWith[track.id] == signature) return;
    _retimedWith[track.id] = signature;
    final url = _streamUrl;
    final took = Stopwatch()..start();
    try {
      final text = await _subtitleText(track);
      final refTexts = await Future.wait(picked.map(_subtitleText));
      final map = await _retimeMapInBackground(
        text,
        refTexts,
        [
          for (final r in picked)
            (r.releaseGroup ?? r.releaseName ?? r.id).toLowerCase(),
        ],
        [for (final r in picked) fitting.contains(r)],
        [
          for (final r in picked) r.matchesFile ? null : _subtitleTimings[r.id],
        ],
      );
      if (!mounted || _streamUrl != url) return;
      if (map == null) {
        print('[sync] references (${picked.map((r) => r.lang).join(', ')}) '
            "don't line up; listening on");
        return;
      }
      final ext = _subtitleExtension(text);
      final temp = await getTemporaryDirectory();
      if (!mounted || _streamUrl != url) return;
      final file = File('${temp.path}${Platform.pathSeparator}'
          'popcorn_sub_${track.id}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      final retimed = SubtitleRetime.retime(text, map);
      await file.writeAsString(retimed);
      if (!mounted ||
          _streamUrl != url ||
          _distrusted.contains(track.id)) {
        await file.delete();
        return;
      }
      _retimedPaths[track.id] = file.path;
      _retimedMaps[track.id] = map;
      // Sinhala made from it: its lines move with it.
      if (_sinhalaFrom == track.id) await _sinhala?.retime(retimed);
      if (!mounted || _streamUrl != url) return;
      // A timing kept from listening was for the file as it came.
      final key = _timingKey(track);
      unawaited(SubtitleTimingStore().forget(key));
      _autoSynced.remove(track.id);
      print('[sync] retimed by references '
          '(${picked.map((r) => '${r.lang}${fitting.contains(r) ? ', fits' : ''}').join('; ')}) in '
          '${took.elapsedMilliseconds} ms: $map');
      _subtitleTimings[track.id] = (delay: 0.0, speed: 1.0);
      _updateState(() => _referenceTimed.add(track.id));
      final shown = _selectedSubtitle;
      if (shown != null &&
          (shown.id == track.id || shown.translatedFrom?.id == track.id)) {
        _updateState(() {
          _subtitleDelaySeconds = 0;
          _subtitleSpeed = 1;
        });
        await _applySubtitleTimingToMpv();
        await _applySubtitleTrackToPlayer(shown);
      } else {
        // Timed now: the language's pick, if it's the language watched.
        await _rebuildAvailableSubtitles();
      }
    } catch (e) {
      // One of them didn't download: tried again with those that do.
      if (_retimedWith[track.id] == signature) _retimedWith.remove(track.id);
      print('[sync] retiming failed: $e');
    }
  }

  /// _retimeMap, off the screen's thread. (Static: nothing of the screen
  /// goes with it.)
  static Future<TimingMap?> _retimeMapInBackground(
    String text,
    List<String> refTexts,
    List<String> groups,
    List<bool> fits,
    List<({double delay, double speed})?> timings,
  ) =>
      Isolate.run(() => _retimeMap(text, refTexts, groups, fits, timings));

  /// [text]'s timing map against the references [refTexts] (each shown at
  /// its [timings], if any): one known to fit this copy ([fits]) alone,
  /// otherwise two from different release [groups] that agree, averaged.
  /// Null if none do.
  static TimingMap? _retimeMap(
    String text,
    List<String> refTexts,
    List<String> groups,
    List<bool> fits,
    List<({double delay, double speed})?> timings,
  ) {
    final cues = SubtitleSync.parseCues(text);
    final maps = [
      for (var i = 0; i < refTexts.length; i++)
        SubtitleRetime.mapAgainst(cues, [
          for (final c in SubtitleSync.parseCues(refTexts[i]))
            if (timings[i] case final t?)
              SubtitleCue(
                  c.start * t.speed + t.delay, c.end * t.speed + t.delay)
            else
              c,
        ]),
    ];
    for (var i = 0; i < maps.length; i++) {
      if (fits[i] && maps[i] != null) return maps[i];
    }
    for (var i = 0; i < maps.length; i++) {
      for (var j = i + 1; j < maps.length; j++) {
        final a = maps[i], b = maps[j];
        if (a == null || b == null || fits[i] || fits[j]) continue;
        if (groups[i] == groups[j]) continue;
        if (a.agreesWith(b)) return a.averagedWith(b);
      }
    }
    return null;
  }

  /// The subtitles are being synced: the sync button in the Subtitles
  /// button turns.
  bool get _subtitlesSyncing =>
      _resyncing != null ||
      _builtInResync != null ||
      _subtitleAwaited ||
      _subtitleTiming == _SubtitleTiming.checking;

  /// The shown subtitles' timing (see _SubtitleTiming).
  _SubtitleTiming? get _subtitleTiming {
    final track = _selectedSubtitle;
    if (track == null) return null;
    if (_isTimed(track) || _resyncing == track.id) {
      return _SubtitleTiming.ready;
    }
    return _noFitLanguage == _getLanguageName(track.lang)
        ? _SubtitleTiming.noFit
        : _SubtitleTiming.checking;
  }

  /// What the quiet bar in the subtitles' place says (see
  /// _buildSubtitleActivity), or null when there's none: Sinhala being made
  /// for the scene (said in Sinhala), or the timing being checked — also
  /// once none of the language's copies fit so far, as listening goes on:
  /// the bar went then, and the subtitles were just missing, with no word
  /// why on the screen (owner, 3 Dec 2026: keep the bar).
  String? _subtitleActivityLabel(_SubtitleTiming? timing) {
    final source = _selectedSubtitle?.translatedFrom;
    if (source != null &&
        source.id == _sinhalaFrom &&
        (_sinhala?.waitingForScene.value ?? _sinhalaStarting != null)) {
      return 'සිංහල උපසිරැසි සකසමින්…';
    }
    // (Also while they aren't here yet: the library not answering, or their
    // download failed and being tried again.)
    return timing == _SubtitleTiming.checking ||
            timing == _SubtitleTiming.noFit ||
            _subtitleAwaited ||
            (_selectedSubtitle == null &&
                _subtitleListAwaited &&
                !_userPickedSubtitleForThisVideo)
        ? 'Syncing subtitles…'
        : null;
  }

  /// The subtitle panel's word on the timing, or null. (While it's being
  /// checked, the subtitles' sync button turns instead.)
  String? get _subtitleSyncNote => switch (_subtitleTiming) {
        _SubtitleTiming.noFit =>
          'None of the ${_getLanguageName(_selectedSubtitle!.lang)} '
              'subtitles found match this video so far. Popcorn keeps '
              'checking.',
        _ => null,
      };

  /// Where [track]'s timing for the copy playing is kept between visits.
  String _timingKey(SubtitleTrackData track) =>
      'subtitle_timing2_${_currentStream.infoHash.toLowerCase()}_${track.id}';

  /// Keeps [track]'s timing ([timing], or the one set now) for the next
  /// time this copy plays with it — using its confirmation marker.
  Future<void> _rememberTiming(
    SubtitleTrackData track, {
    ({double delay, double speed})? timing,
    bool held = false,
  }) async {
    final t = timing ?? (delay: _subtitleDelaySeconds, speed: _subtitleSpeed);
    await SubtitleTimingStore().remember(_timingKey(track), t, held: held);
  }

  /// [track]'s timing kept from an earlier visit (see _rememberTiming).
  Future<({double delay, double speed})?> _savedTiming(
    SubtitleTrackData track,
  ) =>
      SubtitleTimingStore().timingOf(_timingKey(track));

  /// SubtitleSync.parseCues, off the screen's thread. (Static: a closure
  /// made in the screen's methods would carry the screen along, which an
  /// isolate can't be sent.)
  static Future<List<SubtitleCue>> _parseCuesInBackground(String text) =>
      Isolate.run(() => SubtitleSync.parseCues(text));

  /// SubtitleSync.findAll, off the screen's thread: a few hundred
  /// milliseconds' sums on a phone for the sound, a fraction of a second
  /// for each copy. (Static: nothing of the screen goes with it.)
  ///
  /// The sound is measured by the speech detector (SpeechDetector) in the
  /// same background isolate; where it won't load or run, by the loudness
  /// of the voice's band as before, and the detector is left off for the
  /// rest of the run.
  static Future<List<SubtitleSyncResult?>> _findTimingsInBackground(
    Int16List pcm,
    double start,
    List<List<SubtitleCue>> cueSets,
  ) async {
    final model = SpeechDetector.usable ? await SpeechDetector.model() : null;
    final library = SpeechDetector.library;
    // TVs and slow phones: the detector rests as long as it works, as the
    // listening player does, so the video keeps its processor.
    final gentle = TvDevice.isTv || VisualEffectsService().isSlowDevice;
    final found = await Isolate.run(() {
      Float32List? speech;
      String? failed;
      var took = 0;
      if (model != null) {
        final clock = Stopwatch()..start();
        try {
          speech = SpeechDetector.every10ms(
              SpeechDetector.chances(model, library, pcm, gentle: gentle),
              pcm.length ~/ (SubtitleSync.sampleRate ~/ 100));
        } catch (e) {
          failed = '$e';
        }
        took = clock.elapsedMilliseconds;
      }
      return (
        results: SubtitleSync.findAll(pcm,
            windowStart: start, cueSets: cueSets, speech: speech),
        detected: speech != null,
        failed: failed,
        took: took,
      );
    });
    if (found.failed != null) SpeechDetector.failed(found.failed!);
    if (found.detected) {
      print('[speech] ${(pcm.length / SubtitleSync.sampleRate).round()} s '
          'from ${start.round()} s measured by the detector in '
          '${found.took} ms${gentle ? ' (gently)' : ''}');
    }
    return found.results;
  }

  /// Sinhala made from English: the English's lines at the very same
  /// times, so the English's timing, once known (by listening, or kept from
  /// an earlier visit or another device), is the Sinhala's too. Returns it
  /// if [track] has just taken it; null otherwise.
  ({double delay, double speed})? _takeSourceTiming(SubtitleTrackData track) {
    final source = track.translatedFrom;
    if (source == null ||
        _autoSynced.contains(track.id) ||
        !_autoSynced.contains(source.id)) {
      return null;
    }
    final known =
        _subtitleTimings['drift:${source.id}'] ?? _subtitleTimings[source.id];
    if (known == null) return null;
    _autoSynced.add(track.id);
    _subtitleTimings[track.id] = known;
    print('[sync] Sinhala takes the English timing '
        '(${known.delay} s, speed ${known.speed})');
    return known;
  }

  /// The Sinhala shown takes its English's timing if that's become known
  /// since it was picked (confirmed by listening meanwhile, or read from
  /// an earlier visit afterwards). Before, it waited on "Syncing
  /// subtitles…" over English already in time (The Mentalist, 24 Nov 2026).
  Future<void> _followSourceTiming() async {
    final shown = _selectedSubtitle;
    if (shown == null || !mounted) return;
    final known = _takeSourceTiming(shown);
    if (known == null) return;
    _updateState(() {
      _subtitleDelaySeconds = known.delay;
      _subtitleSpeed = known.speed;
    });
    await _applySubtitleTimingToMpv();
  }

  /// Shows [track] (null = subtitles off). A choice the viewer made
  /// ([remember]) becomes their preference for every video after this
  /// one — see _loadSubtitles.
  Future<void> _selectSubtitle(
    SubtitleTrackData? track, {
    bool remember = true,
  }) async {
    final request = ++_subtitleSelectionRequest;
    if (remember) {
      _userPickedSubtitleForThisVideo = true;
    }
    final old = _selectedSubtitle;
    if (old != null) {
      _subtitleTimings[old.id] =
          (delay: _subtitleDelaySeconds, speed: _subtitleSpeed);
    }
    var timing = track == null ? null : _subtitleTimings[track.id];
    if (track != null && timing == null) {
      final url = _streamUrl;
      // Confirmed when this copy was played before.
      final saved = await _savedTiming(track);
      if (!mounted || _streamUrl != url || request != _subtitleSelectionRequest) {
        return;
      }
      if (saved != null) {
        timing = (delay: saved.delay, speed: saved.speed);
        _autoSynced.add(track.id);
        // Held across the video when it was kept: settled. Otherwise (kept
        // by older versions too) checked against the other copies as they
        // play (see _rivalsToTest).
        if (SubtitleTimingStore().heldOf(_timingKey(track))) {
          _held.add(track.id);
        }
        // Kept in slices: shown at the slice's delay meanwhile, then its
        // file retimed to them.
        final pieces = SubtitleTimingStore().piecesOf(_timingKey(track));
        if (pieces != null) {
          Future<void>.delayed(
              Duration.zero,
              () => _applySlicedTiming(
                  track, SubtitleSlices.fromPoints(saved.speed, pieces),
                  remember: false));
        }
      }
    }
    // Sinhala made from English: the English's lines at the very same
    // times — so the English's timing, once that's known (by listening, or
    // kept from an earlier visit), is the Sinhala's too, at once. It was
    // listened for afresh: "Syncing subtitles…" for minutes over English
    // already in time.
    if (track != null) {
      final known = _takeSourceTiming(track);
      if (known != null) timing = known;
    }
    final retime = (timing?.delay ?? 0.0) != _subtitleDelaySeconds ||
        (timing?.speed ?? 1.0) != _subtitleSpeed;
    if (!mounted) return; // Closed while the saved timing was read.
    _updateState(() {
      if (track?.id != _resyncing) {
        _resyncing = null;
        _resyncKept = null;
      }
      _selectedSubtitle = track;
      _subtitleDelaySeconds = timing?.delay ?? 0.0;
      _subtitleSpeed = timing?.speed ?? 1.0;
    });
    if (retime) await _applySubtitleTimingToMpv();
    if (!mounted) return;
    if (remember) {
      final lang = track?.lang ?? '';
      SharedPreferences.getInstance().then((prefs) async {
        // The same choice again isn't a change to sync.
        if (prefs.getString(_PlayerScreenState._subtitleLangPrefKey) == lang) {
          return;
        }
        SyncLedger().touch('settings', _PlayerScreenState._subtitleLangPrefKey);
        await prefs.setString(_PlayerScreenState._subtitleLangPrefKey, lang);
      });
    }
    await _applySubtitleTrackToPlayer(track);
    if (track != null) _retimeFromReferences(track);
    unawaited(_followBuiltInLines());
  }

  /// While the subtitles shown aren't in time yet and the video has its own
  /// in their language (built in, so in time with it): follows those quietly
  /// as mpv's secondary subtitles — never drawn (the player draws only the
  /// main ones: _OwnSubtitleView) — and times the downloaded copies in that
  /// language by their lines (SubtitleLineMatch): seconds where listening
  /// takes minutes, with nothing more to download. (The Mentalist S1E5, 24
  /// Nov 2026: its English was built in; the Sinhala made from a downloaded
  /// English copy waited on "Syncing subtitles…", and listening couldn't
  /// get the sound over a stalled download.) Stops once they're timed by
  /// it — not before, even if listening or other languages' subtitles
  /// timed them first: this is surer than both (The Mentalist S1E6, 24 Nov
  /// 2026: Sinhala shifted 1.2 s by Portuguese and Bosnian subtitles, then
  /// 0.2 s more by listening, "not sure", came out of time over the video's
  /// own English, which was never asked).
  Future<void> _followBuiltInLines() async {
    if (!mounted) return;
    final shown = _selectedSubtitle;
    final source = shown?.translatedFrom ?? shown;
    final ref = shown == null ||
            shown.isEmbedded ||
            source == null ||
            _lineTimed.contains(source.id)
        ? null
        : _builtInRefFor(source);
    if (ref?.id == _lineRef?.id) return;
    _lineRef = ref;
    _lastRefLine = '';
    try {
      await (player.platform as NativePlayer)
          .setProperty('secondary-sid', ref?.url ?? 'no');
    } catch (_) {}
    if (ref == null || shown == null) return;
    print("[sync] following the video's own ${ref.lang} subtitles "
        '(${ref.url}) to time ${shown.id}');
    _refLines ??= player.stream.subtitle.listen(_onBuiltInLine);
  }

  /// The video's own subtitles in [source]'s language (not forced or signs
  /// only), which are in time with it: the reference that times downloaded
  /// copies in that language by their lines. Null when it has none.
  SubtitleTrackData? _builtInRefFor(SubtitleTrackData source) {
    if (source.isEmbedded) return null;
    final language = _getLanguageName(source.lang);
    return _embeddedSubtitles.where((e) {
      final label = (e.label ?? '').toLowerCase();
      // (Not one found out of time by listening: see _checkBuiltIn.)
      return !_builtInOff.contains(e.id) &&
          _getLanguageName(e.lang) == language &&
          !label.contains('forced') &&
          !label.contains('sign');
    }).firstOrNull;
  }

  /// A line of the video's own subtitles followed (see _followBuiltInLines)
  /// came on: matched against the downloaded copies in its language — the
  /// one the shown subtitles are made from first — and a copy whose timing
  /// two lines agree on is in time (_applyConfirmedTiming: kept, shared with
  /// the other devices, and the Sinhala made from it takes it too).
  Future<void> _onBuiltInLine(List<String> lines) async {
    final ref = _lineRef;
    if (ref == null || lines.length < 2) return;
    final text = lines[1].trim();
    if (text.isEmpty || text == _lastRefLine) return;
    _lastRefLine = text;
    final url = _streamUrl;
    // When the line starts in the video: mpv's, exactly; failing that,
    // now (it has only just come on).
    double? start;
    try {
      start = double.tryParse(await (player.platform as NativePlayer)
          .getProperty('secondary-sub-start'));
    } catch (_) {}
    start ??= _currentPosition.inMilliseconds / 1000;
    if (!mounted || _streamUrl != url || _lineRef?.id != ref.id) return;
    final shown = _selectedSubtitle;
    if (shown == null) return;
    final language = _getLanguageName(ref.lang);
    final source = shown.translatedFrom ?? shown;
    final copies = [
      if (!source.isEmbedded) source,
      ..._externalSubtitles.where((s) =>
          s.id != source.id &&
          s.url.isNotEmpty &&
          !_rejectedSubtitles.contains(s.id) &&
          _getLanguageName(s.lang) == language),
    ].take(6);
    for (final copy in copies) {
      // (One shown retimed: its file's times aren't the download's. One
      // timed some other way is checked all the same: this is surer.)
      if (_retimedPaths.containsKey(copy.id) || _lineTimed.contains(copy.id)) {
        continue;
      }
      if (!_lineMatches.containsKey(copy.id)) {
        _lineMatches[copy.id] = null; // Being read.
        try {
          final cues = await _parseCuesInBackground(await _subtitleText(copy));
          if (!mounted || _streamUrl != url) return;
          _lineMatches[copy.id] = SubtitleLineMatch(cues);
        } catch (_) {
          continue;
        }
      }
      final timing = _lineMatches[copy.id]?.add(text, start);
      if (timing == null || _lineTimed.contains(copy.id)) continue;
      print("[sync] ${copy.id}: in time by the video's own subtitles "
          '(${timing.delay.toStringAsFixed(2)} s, '
          'speed ${timing.speed.toStringAsFixed(4)})');
      _lineTimed.add(copy.id);
      // The Sinhala shown made from it takes this timing, even over one
      // it had (see _takeSourceTiming); and the viewer's doubt is settled.
      _distrusted.remove(copy.id);
      if (_selectedSubtitle case final s?
          when s.translatedFrom?.id == copy.id) {
        _autoSynced.remove(s.id);
        _distrusted.remove(s.id);
      }
      // A sync the viewer asked for: done, by this.
      if (_selectedSubtitle case final s?
          when s.id == _resyncing && (s.translatedFrom ?? s).id == copy.id) {
        _updateState(() {
          _resyncing = null;
          _resyncKept = null;
        });
      }
      await _applyConfirmedTiming(copy, timing, at: start);
      if (!mounted) return;
    }
    // In time now: no need to follow any longer.
    unawaited(_followBuiltInLines());
  }
}
