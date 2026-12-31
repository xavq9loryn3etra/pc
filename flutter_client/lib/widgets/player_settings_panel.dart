import 'package:flutter/material.dart';
import 'floating_bottom_nav_bar.dart' show playerIsWide;
import 'glass_blur.dart';
import '../services/torrent/torrent_index_service.dart';
import '../services/torrent/stream_resolver.dart';
import 'quality_option_list.dart';
import 'tv_focus.dart';
import '../services/subtitle_service.dart';
import '../models/movie.dart';
import '../services/audio_language_service.dart';
import '../services/gemini_key_service.dart';

/// How the video is scaled to the screen.
enum VideoFit {
  fit(BoxFit.contain, 'Fit', 'Whole picture, with black bars',
      Icons.fit_screen_rounded),
  fill(BoxFit.cover, 'Fill', 'Fill the screen, cropping the edges',
      Icons.crop_free_rounded);

  final BoxFit boxFit;
  final String label;
  final String description;
  final IconData icon;

  const VideoFit(this.boxFit, this.label, this.description, this.icon);
}

/// A premium, sliding right-side panel for unified player settings (Quality,
/// Audio, Subtitles and Video size).
///
/// Provides a sleek settings-menu style interface with sliding animated transitions
/// and a high-end semi-transparent glassmorphic look.
class PlayerSettingsPanel extends StatefulWidget {
  final List<SubtitleTrackData> availableSubtitles;
  final SubtitleTrackData? selectedSubtitle;
  final bool isLoadingSubtitles;
  final ValueChanged<SubtitleTrackData?> onSubtitleSelected;

  /// The subtitles shown are being synced (their sync button turns), and
  /// what pressing it does — check their timing again now — or null with
  /// subtitles off. The button's on the Subtitles row of the main menu (a
  /// phone's Settings); a wide player has it in its Subtitles button
  /// instead (see _buildPlayerActions).
  final bool subtitleSyncing;
  final VoidCallback? onResyncSubtitles;
  final String Function(String) getLanguageName;

  /// How far Sinhala made from English has got (0 to 1), and why it
  /// stopped if it did; null when none's being made.
  final double? sinhalaProgress;
  final String? sinhalaProblem;

  /// The Sinhala row's "Add key" pill, without a Gemini key yet: the key's
  /// steps over the film (see PlayerScreen).
  final VoidCallback? onAddGeminiKey;

  final List<TorrentStream> availableStreams;
  final TorrentStream currentStream;
  final ValueChanged<TorrentStream> onStreamSelected;

  final VideoFit videoFit;
  final ValueChanged<VideoFit> onVideoFitSelected;

  /// The title playing, when it gets a choice of audio language (one not
  /// made in English — see AudioLanguageService); null hides Audio.
  final Movie? audioTitle;
  final ValueChanged<AudioLanguage>? onAudioLanguageSelected;

  /// A change of audio language is being carried out: no other meanwhile.
  final bool audioChanging;

  /// Audio languages with no copy of this title (or episode): greyed out,
  /// as on the details page's picker (it never plays in another).
  final Set<AudioLanguage> unavailableAudio;

  /// A quiet word under the subtitles on their timing ("Checking the
  /// timing…"), or null — see PlayerScreen._subtitleSyncNote.
  final String? subtitleSyncNote;

  /// Under the subtitles: why those shown may not match what's heard (a
  /// dub, with none written for it found) — PlayerScreen._subtitleFitNote.
  final String? subtitleFitNote;

  /// What a subtitle track follows, when worth telling ("Follows the
  /// English dub") — PlayerScreen._subtitleFollows.
  final String? Function(SubtitleTrackData track)? subtitleFollows;

  final double? anchorCenterX;

  final VoidCallback onClose;
  final String
      initialView; // 'main', 'subtitles', 'quality', 'audio', 'videoSize'

  /// Closes the popup (animated) each time it notifies — the player's way
  /// to close it: its menu button pressed again, or Esc.
  final Listenable? closeRequests;

  /// The popup's TapRegion group. The player's menu buttons join it, so a
  /// click on one isn't "outside" the popup: the button decides (closes its
  /// own menu, or opens another in its place).
  static const Object tapGroup = #playerSettingsMenu;

  /// Where the popup's bottom sits, up from the screen's: on a computer's
  /// wide window, just above the whole bottom bar (seek bar and all), level
  /// with the episode panel's foot. Null: just over the bar's buttons.
  final double? bottom;

  const PlayerSettingsPanel({
    super.key,
    required this.availableSubtitles,
    required this.selectedSubtitle,
    required this.isLoadingSubtitles,
    required this.onSubtitleSelected,
    this.subtitleSyncing = false,
    this.onResyncSubtitles,
    required this.getLanguageName,
    this.sinhalaProgress,
    this.sinhalaProblem,
    this.onAddGeminiKey,
    required this.availableStreams,
    required this.currentStream,
    required this.onStreamSelected,
    required this.videoFit,
    required this.onVideoFitSelected,
    this.audioTitle,
    this.onAudioLanguageSelected,
    this.audioChanging = false,
    this.unavailableAudio = const {},
    this.subtitleSyncNote,
    this.subtitleFitNote,
    this.subtitleFollows,
    this.anchorCenterX,
    required this.onClose,
    this.initialView = 'main',
    this.closeRequests,
    this.bottom,
  });

  @override
  State<PlayerSettingsPanel> createState() => _PlayerSettingsPanelState();
}

class _PlayerSettingsPanelState extends State<PlayerSettingsPanel>
    with SingleTickerProviderStateMixin {
  /// The subtitle language listed first, under Off. (Later, a setting:
  /// the viewer's own language, Sinhala here — see AGENTS.md's to-do.)
  static const _firstLanguage = 'Sinhala';

  late final AnimationController _slideController;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late String _currentView;

  /// The view last built: the subtitles list, each time it's opened,
  /// scrolls to the chosen language's row (owner, 12 Dec 2026: it was
  /// further down than the list shows, and had to be looked for).
  String? _builtView;
  final GlobalKey _chosenSubtitleKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _currentView = widget.initialView;

    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _scaleAnimation = Tween<double>(
      begin: 0.94,
      end: 1.0,
    ).animate(_fadeAnimation);

    _slideController.forward();
    widget.closeRequests?.addListener(_close);
  }

  @override
  void didUpdateWidget(covariant PlayerSettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialView != widget.initialView) {
      _currentView = widget.initialView;
    }
    if (oldWidget.closeRequests != widget.closeRequests) {
      oldWidget.closeRequests?.removeListener(_close);
      widget.closeRequests?.addListener(_close);
    }
  }

  @override
  void dispose() {
    widget.closeRequests?.removeListener(_close);
    _slideController.dispose();
    super.dispose();
  }

  bool _closing = false;

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    _slideController.reverse().then((_) {
      if (mounted) widget.onClose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final wide = playerIsWide(context);
    final double panelWidth =
        wide ? 340.0 : (size.width * 0.42).clamp(280.0, 330.0);
    final double maxPanelHeight =
        (size.height * (wide ? 0.62 : 0.72)).clamp(220.0, 480.0);
    final double minLeft = (wide ? 32 : 24) + safe.left;
    final double maxLeft =
        (size.width - (wide ? 32 : 24) - safe.right - panelWidth)
            .clamp(minLeft, size.width);
    final double? anchoredLeft = widget.anchorCenterX != null
        ? (widget.anchorCenterX! - panelWidth / 2).clamp(minLeft, maxLeft)
        : null;

    return Stack(
      children: [
        // No backdrop: a tap or click anywhere outside the popup closes it
        // (TapRegion below) and still lands where it was aimed — Episodes,
        // Next, the seek bar work in one click, not one to close the popup
        // and another. (On the video itself the player ignores it while
        // the popup's open, so it doesn't also pause.) Nothing dims the
        // controls either, or the open menu's lit-up button.
        // Compact floating popup anchored directly above the clicked button
        Positioned(
          left: anchoredLeft,
          right: anchoredLeft == null ? (wide ? 32 : 24) + safe.right : null,
          bottom: widget.bottom ?? (wide ? 88 : 72) + safe.bottom,
          child: TapRegion(
            groupId: PlayerSettingsPanel.tapGroup,
            onTapOutside: (_) => _close(),
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: ScaleTransition(
                scale: _scaleAnimation,
                alignment: anchoredLeft != null
                    ? Alignment.bottomCenter
                    : Alignment.bottomRight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  // Its own 72% tint (glassSheetTint): solid black, as
                  // what's under it, when the blur is off.
                  child: GlassBlur(
                    sigma: 16,
                    reducedTint: Colors.black,
                    child: Container(
                      width: panelWidth,
                      constraints: BoxConstraints(maxHeight: maxPanelHeight),
                      decoration: BoxDecoration(
                        color: glassSheetTint(context),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: kGlassEdge, width: 0.5),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeader(),
                          const Divider(color: Colors.white12, height: 1),
                          Flexible(
                            child: AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                transitionBuilder: (child, animation) {
                                  return FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  );
                                },
                                // On a TV, the remote on the menu's first
                                // row as it opens, and on each page's.
                                // Its rows ringed as rows, not pills.
                                child: TvRingRadius(
                                  key: ValueKey('tv-$_currentView'),
                                  radius: 12,
                                  child: TvAutoSelect(
                                    child: _buildCurrentView(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    String title = 'Player Settings';
    if (_currentView == 'subtitles') {
      title = 'Subtitles';
    } else if (_currentView == 'quality') {
      title = 'Quality';
    } else if (_currentView == 'videoSize') {
      title = 'Video Size';
    } else if (_currentView == 'audio') {
      title = 'Audio';
    }

    final Widget? leftButton =
        widget.initialView == 'main' && _currentView != 'main'
            ? IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: Colors.white70, size: 16),
                onPressed: () => setState(() => _currentView = 'main'),
              )
            : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          if (leftButton != null) ...[
            leftButton,
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded,
                color: Colors.white60, size: 20),
            onPressed: _close,
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentView() {
    if (_builtView != _currentView) {
      _builtView = _currentView;
      if (_currentView == 'subtitles') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final row = _chosenSubtitleKey.currentContext;
          if (!mounted || row == null) return;
          Scrollable.ensureVisible(row, alignment: 0.4);
        });
      }
    }
    switch (_currentView) {
      case 'subtitles':
        return _buildSubtitlesView();
      case 'quality':
        return _buildQualityView();
      case 'videoSize':
        return _buildVideoSizeView();
      case 'audio':
        return _buildAudioView();
      case 'main':
      default:
        return _buildMainMenuView();
    }
  }

  Widget _buildMainMenuView() {
    final activeSubtitleLabel = widget.selectedSubtitle != null
        ? widget.getLanguageName(widget.selectedSubtitle!.lang)
        : (widget.isLoadingSubtitles ? 'Loading…' : 'Off');
    const chevron =
        Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 20);

    return ListView(
      key: const ValueKey('main-settings'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        _buildGroup([
          _buildRow(
            icon: Icons.hd_rounded,
            title: 'Quality',
            subtitle: QualityOption(
              StreamResolver.tierOf(widget.currentStream),
              [widget.currentStream],
            ).name,
            trailing: chevron,
            onTap: () => setState(() => _currentView = 'quality'),
          ),
          if (widget.audioTitle != null)
            _buildRow(
              icon: Icons.record_voice_over_rounded,
              title: 'Audio',
              subtitle:
                  AudioLanguageService().languageFor(widget.audioTitle!).name,
              trailing: chevron,
              onTap: () => setState(() => _currentView = 'audio'),
            ),
          _buildRow(
            icon: Icons.subtitles_rounded,
            title: 'Subtitles',
            subtitle: activeSubtitleLabel,
            action: widget.onResyncSubtitles == null
                ? null
                : SubtitleSyncButton(
                    syncing: widget.subtitleSyncing,
                    onPressed: widget.onResyncSubtitles!,
                  ),
            trailing: chevron,
            onTap: () => setState(() => _currentView = 'subtitles'),
          ),
          _buildRow(
            icon: widget.videoFit.icon,
            title: 'Video Size',
            subtitle: widget.videoFit.label,
            trailing: chevron,
            onTap: () => setState(() => _currentView = 'videoSize'),
          ),
        ]),
      ],
    );
  }

  /// English or the original soundtrack — saved for the whole series.
  Widget _buildAudioView() {
    final title = widget.audioTitle;
    if (title == null) return const SizedBox.shrink();
    final current = AudioLanguageService().of(title);
    final original = AudioLanguageService.originalOf(title);
    Widget row(AudioLanguage choice, String name, String description) =>
        _buildRow(
          title: name,
          subtitle: widget.unavailableAudio.contains(choice)
              ? 'Not available for this title'
              : description,
          enabled: !widget.unavailableAudio.contains(choice),
          trailing: choice == current
              ? (widget.audioChanging
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white70),
                    )
                  : _check)
              : null,
          onTap: () {
            if (widget.audioChanging || choice == current) return;
            widget.onAudioLanguageSelected?.call(choice);
          },
        );
    return ListView(
      key: const ValueKey('audio-settings'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        _buildGroup([
          row(AudioLanguage.original, original.name, 'Original soundtrack'),
          row(AudioLanguage.english, 'English', 'Dubbed, where available'),
        ]),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            'Kept for the whole series.',
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ),
      ],
    );
  }

  Widget _buildVideoSizeView() {
    return ListView(
      key: const ValueKey('video-size-settings'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        _buildGroup([
          for (final fit in VideoFit.values)
            _buildRow(
              title: fit.label,
              subtitle: fit.description,
              trailing: fit == widget.videoFit ? _check : null,
              // Stays open, like Subtitles, so the change can be seen
              // behind the panel.
              onTap: () => widget.onVideoFitSelected(fit),
            ),
        ]),
      ],
    );
  }

  static const _check =
      Icon(Icons.check_rounded, color: Colors.white, size: 20);
  static const _groupRadius = BorderRadius.all(Radius.circular(16));

  /// The panel's lists, in the quality list's style (see
  /// QualityOptionList): one rounded panel with a faint edge, its rows
  /// split by hairlines.
  Widget _buildGroup(List<Widget> rows) {
    return ClipRRect(
      borderRadius: _groupRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: _groupRadius,
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Container(
                    height: 0.5,
                    margin: const EdgeInsets.only(left: 16),
                    color: Colors.white.withValues(alpha: 0.1),
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRow({
    IconData? icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    Widget? action,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    final row = InkWell(
      mouseCursor:
          enabled ? WidgetStateMouseCursor.clickable : SystemMouseCursors.basic,
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white70, size: 20),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: 8),
              action,
            ],
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing,
            ],
          ],
        ),
      ),
    );
    final shown = enabled ? row : Opacity(opacity: 0.4, child: row);
    // On a TV, a list opens on what's chosen (its tick), not its first row.
    return identical(trailing, _check) ? TvAutoSelect(child: shown) : shown;
  }

  Widget _buildSubtitlesView() {
    final selected = widget.selectedSubtitle;
    final languages = <String, SubtitleTrackData>{};
    for (final track in widget.availableSubtitles) {
      final language = widget.getLanguageName(track.lang);
      if (track.id == selected?.id) {
        languages[language] = track;
      } else {
        languages.putIfAbsent(language, () => track);
      }
    }
    // Off, then Sinhala (its own subtitles, or made from English), then
    // the rest in alphabetical order (owner, 3 Dec 2026).
    final names = languages.keys.toList()
      ..sort((a, b) {
        if (a == _firstLanguage) return -1;
        if (b == _firstLanguage) return 1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    final rows = [
      _buildRow(
        title: 'Off',
        trailing: selected == null ? _check : null,
        onTap: () => widget.onSubtitleSelected(null),
      ),
      for (final name in names)
        if (languages[name]!.id == selected?.id)
          KeyedSubtree(
            key: _chosenSubtitleKey,
            child: _subtitleRow(languages[name]!, name),
          )
        else
          _subtitleRow(languages[name]!, name),
    ];
    return ListView(
      key: const ValueKey('subtitles'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      children: [
        _buildGroup(rows),
        if (languages.isEmpty)
          _subtitleNote(widget.isLoadingSubtitles
              ? 'Looking for subtitles…'
              : 'No subtitles found'),
        if (widget.subtitleSyncNote case final note?) _subtitleNote(note),
        if (widget.subtitleFitNote case final note?) _subtitleNote(note),
      ],
    );
  }

  Widget _subtitleNote(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Text(text, style: const TextStyle(color: Colors.white70)),
      );

  Widget _subtitleRow(SubtitleTrackData track, String name) {
    final chosen = widget.selectedSubtitle?.id == track.id;
    // Sinhala made from English with the viewer's Gemini key: greyed out
    // until there's a key.
    if (track.translatedFrom != null) {
      final hasKey = GeminiKeyService().hasKey;
      // No key yet: added right here, over the film.
      if (!hasKey) {
        return _buildRow(
          title: name,
          subtitle: 'Add your Gemini key in Settings',
          enabled: false,
          trailing: widget.onAddGeminiKey == null
              ? null
              : TextButton(
                  onPressed: widget.onAddGeminiKey,
                  child: const Text('Add key')),
          onTap: () {},
        );
      }
      final progress = widget.sinhalaProgress;
      final String note;
      if (chosen && widget.sinhalaProblem != null) {
        note = widget.sinhalaProblem!;
      } else if (chosen && progress != null && progress < 1) {
        note = 'Translating… ${(progress * 100).floor()}%';
      } else {
        note = 'Auto-translated from '
            '${widget.getLanguageName(track.translatedFrom!.lang)}';
      }
      return _buildRow(
        title: name,
        subtitle: note,
        trailing: chosen ? _check : null,
        onTap: () => widget.onSubtitleSelected(track),
      );
    }

    final note = SubtitleService.kindOf(track) == SubtitleKind.signsOnly
        ? 'Signs and songs only'
        : widget.subtitleFollows?.call(track);
    return _buildRow(
      title: name,
      subtitle: note,
      trailing: chosen ? _check : null,
      onTap: () => widget.onSubtitleSelected(track),
    );
  }

  Widget _buildQualityView() {
    final options = StreamResolver.qualityOptions(
      widget.availableStreams,
      preferHash: widget.currentStream.infoHash,
    );
    final currentTier = StreamResolver.tierOf(widget.currentStream);

    if (options.isEmpty) {
      return const Padding(
        key: ValueKey('quality-settings-empty'),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 28),
        child: Center(
          child: Text(
            'No other qualities available',
            style: TextStyle(color: Colors.white38, fontSize: 13),
          ),
        ),
      );
    }

    return ListView(
      key: const ValueKey('quality-settings'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      children: [
        QualityOptionList(
          options: options,
          compact: true,
          isCurrent: (option) => option.tier == currentTier,
          tagFor: (option) => option.tier == currentTier ? 'Playing' : null,
          onSelected: (option) {
            // Picking the quality that's already playing just
            // closes the menu instead of restarting the video.
            if (option.tier != currentTier) {
              widget.onStreamSelected(option.best);
            }
            _close();
          },
        ),
      ],
    );
  }
}

/// The subtitles' sync button, in the player's Subtitles button (or on the
/// Subtitles row of a phone's Settings: owner, 31 Dec 2026; it was beside
/// the chosen language): pressed if they look out of time, its arrows turn
/// while they're being synced.
class SubtitleSyncButton extends StatefulWidget {
  final bool syncing;
  final VoidCallback onPressed;

  /// Its arrows' size and their colour while still: smaller and white in
  /// the Subtitles button's circle (see GlassPillButton.action).
  final double iconSize;
  final Color idleColor;

  const SubtitleSyncButton({
    super.key,
    required this.syncing,
    required this.onPressed,
    this.iconSize = 20,
    this.idleColor = Colors.white70,
  });

  @override
  State<SubtitleSyncButton> createState() => _SubtitleSyncButtonState();
}

class _SubtitleSyncButtonState extends State<SubtitleSyncButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(SubtitleSyncButton old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _update() {
    if (widget.syncing) {
      if (!_turn.isAnimating) _turn.repeat();
    } else if (_turn.isAnimating) {
      // Finishes the turn it's on, rather than stopping askew.
      _turn.forward().then((_) {
        if (mounted && !widget.syncing) _turn.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: widget.syncing ? 'Syncing subtitles' : 'Sync subtitles',
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      style: const ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      // (Still a button while it turns, doing nothing: off, a TV remote's
      // selection would jump away from it.)
      onPressed: () {
        if (!widget.syncing) widget.onPressed();
      },
      icon: RotationTransition(
        turns: _turn,
        child: Icon(
          Icons.sync_rounded,
          size: widget.iconSize,
          color: widget.syncing ? Colors.white : widget.idleColor,
        ),
      ),
    );
  }
}
