import 'dart:async';
import 'dart:math' as math;
import '../widgets/smooth_scroll_controller.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;

import '../enums/app_mode.dart';
import '../models/movie.dart';
import '../services/ai_service.dart';
import '../services/ask_suggestions.dart';
import '../services/tv_device.dart';
import '../services/gemini_key_service.dart';
import '../widgets/gemini_key_form.dart';
import '../services/movie_tab_service.dart';
import '../widgets/ask_orb.dart';
import '../widgets/floating_bottom_nav_bar.dart';
import '../widgets/glass_blur.dart';
import '../widgets/glass_text_bar.dart';
import '../widgets/keyboard_away.dart';
import '../services/app_mode_service.dart';
import '../widgets/movie_poster.dart';
import '../widgets/screen_scaffold.dart';
import 'details_screen.dart';
import '../widgets/pixel_snap.dart';

/// One question asked on [AskScreen], and its answer once it's in.
class _Turn {
  final String request;
  // Its bubble, to bring into view once it's answered.
  final bubbleKey = GlobalKey();
  AiAnswer? answer;
  String? error;
  // Whether a slow model's answering (see AiService.slowFrom).
  bool slow = false;
  DateTime? answeredAt;
  // What the shimmer says while it's answered (see _AskScreenState.
  // _lookingLines).
  final String looking;

  _Turn(this.request, this.looking);

  bool get waiting => answer == null && error == null;

  /// Whether its answer is just in, and should make its entrance — the
  /// words one by one, then the posters. Not when scrolled back to later,
  /// its posters rebuilt as they come back into view.
  bool get entering =>
      answeredAt != null &&
      DateTime.now().difference(answeredAt!) < const Duration(seconds: 4);

  /// How long its line about the picks takes to appear, word by word.
  Duration get revealTime {
    final words = answer?.message.split(RegExp(r'\s+')).length ?? 0;
    return _WordReveal.perWord * math.min(words, 45);
  }
}

/// Ask: describe what you're in the mood for, get movies and shows that
/// fit (see AiService), as a chat — each request a bubble, under it a line
/// or two about the picks and their posters, each opening its page.
/// Follow-ups ("something lighter") carry on from the questions before.
class AskScreen extends StatefulWidget {
  /// Whose Ask: Popcorn's, or Ramen's (anime only).
  final AppMode mode;

  const AskScreen({super.key, this.mode = AppMode.movies});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  // On a TV, the bar round the field: what the remote selects.
  final _fieldBar = FocusNode(debugLabel: 'Ask bar');
  final _scroll = SmoothScrollController();

  final List<_Turn> _turns = [];

  bool get _asking => _turns.isNotEmpty && _turns.last.waiting;

  static const _examples = [
    'A feel-good movie for a rainy Sunday',
    'A short, mind-bending sci-fi series',
    'A Malayalam thriller with a big twist',
    'Something like Money Heist',
  ];

  // Ramen's.
  static const _animeExamples = [
    'A cosy slice of life anime',
    'A short anime with a great ending',
    'Something like Attack on Titan',
    'A Studio Ghibli film for tonight',
  ];

  // The day's four from Gemini (AskSuggestions), read each time the page
  // is opened: one already open keeps what it showed. Null: the fixed
  // four above (no key, or none made yet).
  List<String>? _daily;

  List<String> get _examplesHere =>
      _daily ?? (widget.mode == AppMode.anime ? _animeExamples : _examples);

  // What the shimmer says while a question's answered: a different one
  // from the last each time.
  static const _lookingLines = [
    "Finding something you'll love…",
    'Raiding the film shelves…',
    'Asking the projectionist…',
    'Digging through the classics…',
    'Popping a fresh batch of ideas…',
    'Rewinding through the reels…',
    'Saving you the best seat…',
    'Lining up a double feature…',
  ];
  final _random = math.Random();
  int _lastLooking = -1;

  String _nextLooking() {
    var i = _random.nextInt(_lookingLines.length);
    if (i == _lastLooking) i = (i + 1) % _lookingLines.length;
    _lastLooking = i;
    return _lookingLines[i];
  }

  // Ask's entrance, the first time it's opened after the app starts: the
  // glow blooms, the welcome rises in and the field comes up. It's built
  // unseen with the other tabs at launch, so its own entrances had long
  // played by then.
  bool _presented = false;

  @override
  void initState() {
    super.initState();
    MovieTabService().currentTab.addListener(_onTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTab());
  }

  // The entrance on Ask's first opening. Selecting the field, and the
  // line round it, are the bar's own (see GlassTextBar).
  void _onTab() {
    if (!mounted) return;
    if (MovieTabService().currentTab.value != BottomNavTab.ai) return;
    if (AppModeService().currentMode.value != widget.mode) return;
    final daily = AskSuggestions().forMode(widget.mode);
    if (_presented && listEquals(daily, _daily)) return;
    setState(() {
      _presented = true;
      _daily = daily;
    });
  }

  // How far down the screen the content starts, under the title.
  // Where the conversation starts: below the app bar, or near the top in
  // the side column, where the title's left out (ScreenScaffold).
  double get _top =>
      ScreenScaffold.contentTop(context) +
      (_fieldOnTop ? _fieldHeight + 20 : 0);

  // On a TV the field's at the top, under the nav bar: the keyboard comes
  // up over the bottom of the screen, and hid it there.
  bool get _fieldOnTop => TvDevice.isTv && SideColumnScope.inColumn(context);

  // The newest question, held just under the title while it's answered:
  // its answer then comes in below it. And the room left under the
  // conversation for it to get there, when there's too little below it.
  _Turn? _pinned;
  double _room = 0;

  // The room the list was last laid out with. Its scroll extent includes
  // that one, not [_room] if that's changed since: two fits in one frame
  // each read the extent against a room it didn't have yet, and fought,
  // the room swinging every frame and the question never reaching the top
  // (4.7.5, owner, 2 Dec 2026).
  double _laidRoom = 0;

  // The newest question, for the room: after the answer is in, and after
  // the user's finger has let go of it (_pinned is null then), the room
  // still follows the conversation's height, so it never leaves more than
  // that question needs to reach the top. It was left as it was before
  // the answer came in, and then the answer sat above a screenful of
  // nothing (owner's screenshot, 2 Dec 2026).
  _Turn? _roomFor;

  // No new question till the last answer's in and has made its entrance
  // (the words, then the posters); then [_unlock] rebuilds.
  DateTime _lockedUntil = DateTime(0);
  Timer? _unlock;
  bool get _locked => _asking || DateTime.now().isBefore(_lockedUntil);

  // As the keyboard opens or closes, the conversation keeps its place
  // from the bottom: what was just above the field stays just above it,
  // as in a chat app, rather than going behind the keyboard. Taken from
  // where it was as the keyboard starts to move — wherever it had been
  // scrolled to. While a question's held at the top, it stays there.
  double? _fromBottom;
  double _lastKeyboard = 0;
  DateTime _keyboardMovedAt = DateTime(0);

  void _keepFromBottom(double keyboard) {
    if (keyboard == _lastKeyboard) return;
    _lastKeyboard = keyboard;
    if (_pinned != null) {
      _queueHold(animate: false);
      return;
    }
    final now = DateTime.now();
    // The first frame of a move: the list is still where it was, as the
    // layout for the new keyboard height hasn't happened yet.
    final starting =
        now.difference(_keyboardMovedAt) > const Duration(milliseconds: 400);
    _keyboardMovedAt = now;
    if (starting && _scroll.hasClients) {
      final position = _scroll.position;
      _fromBottom = position.maxScrollExtent - position.pixels;
    }
    final fromBottom = _fromBottom;
    if (fromBottom == null) return;
    _afterLayout(() {
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo((max - fromBottom).clamp(0.0, max));
    });
  }

  /// Where the list is scrolled with [turn]'s question just under the
  /// title, or null before it's laid out.
  double? _topOf(_Turn turn) {
    final bubble = turn.bubbleKey.currentContext?.findRenderObject();
    if (bubble == null) return null;
    final viewport = RenderAbstractViewport.maybeOf(bubble);
    if (viewport == null) return null;
    return viewport.getOffsetToReveal(bubble, 0).offset - _top - _bubbleGap;
  }

  // Above each question. The first one, held at the top, stays just where
  // it is: the page isn't scrolled, and the title has no island yet.
  static const _bubbleGap = 8.0;

  // One [_hold] at a time, after the next layout. Several at once — one a
  // frame as the keyboard closed after sending — each read a list not yet
  // laid out with the others' room, and fought: the room swung between
  // nothing and thousands, and the question stayed down where it was.
  bool _holdQueued = false;
  bool _holdAnimate = false;
  bool _holdScroll = false;

  void _queueHold({required bool animate, bool scroll = true}) {
    // Animated only if every request was; scrolled if any asked.
    _holdAnimate = _holdQueued ? _holdAnimate && animate : animate;
    _holdScroll = _holdQueued ? _holdScroll || scroll : scroll;
    if (_holdQueued) return;
    _holdQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _holdQueued = false;
      if (mounted && _scroll.hasClients) {
        _hold(animate: _holdAnimate, scroll: _holdScroll);
      }
    });
  }

  /// Makes just the room needed under the conversation for the [_roomFor]
  /// question to reach the top; true if it changed (the list is laid out
  /// again with it).
  bool _fitRoom() {
    final turn = _roomFor;
    if (turn == null) return false;
    final top = _topOf(turn);
    if (top == null) return false;
    final position = _scroll.position;
    final room = math.max(0.0, top - (position.maxScrollExtent - _laidRoom));
    if ((room - _room).abs() <= 1) return false;
    setState(() => _room = room);
    return true;
  }

  // One [_fitRoom] after the next layout, whenever the conversation's
  // height changed. Separate from [_queueHold], so it never turns a held
  // question's glide to the top into a jump.
  bool _fitQueued = false;

  void _queueFitRoom() {
    if (_roomFor == null || _fitQueued) return;
    _fitQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitQueued = false;
      if (mounted && _scroll.hasClients) _fitRoom();
    });
  }

  /// Makes just the room needed under the conversation for the [_pinned]
  /// question to reach the top, then — unless [scroll] is false — takes it
  /// there, once the list's laid out with that room.
  void _hold({required bool animate, bool scroll = true}) {
    final turn = _pinned;
    if (turn == null) return;
    if (_fitRoom()) {
      if (scroll) _queueHold(animate: animate);
      return;
    }
    if (!scroll) return;
    final top = _topOf(turn);
    if (top == null) return;
    final position = _scroll.position;
    final to = top.clamp(0.0, position.maxScrollExtent);
    animate
        ? _scroll.animateTo(
            to,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          )
        : _scroll.jumpTo(to);
  }

  // Whether more of the conversation is out of sight below: the arrow down
  // to it shows (see _toEnd). The room under the latest answer is empty
  // space, not more to see.
  final _awayFromEnd = ValueNotifier(false);

  void _updateAway() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _awayFromEnd.value = _turns.isNotEmpty &&
        position.pixels < position.maxScrollExtent - _laidRoom - 120;
  }

  // Down to the end of the conversation, just above the field.
  void _toEnd() {
    final position = _scroll.position;
    _scroll.animateTo(
      math.max(0.0, position.maxScrollExtent - _laidRoom),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  // The list moved: by the user's finger, it's theirs from then on — the
  // question being answered is no longer held at the top (see _hold), as
  // in ChatGPT, rather than being pulled back there under their thumb.
  bool _onListScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _pinned = null;
    }
    _updateAway();
    return false;
  }

  @override
  void dispose() {
    _awayFromEnd.dispose();
    MovieTabService().currentTab.removeListener(_onTab);
    _unlock?.cancel();
    _controller.dispose();
    _focus.dispose();
    _fieldBar.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _ask([String? text]) async {
    final request = (text ?? _controller.text).trim();
    if (request.isEmpty || _locked) return;
    // Ask runs on their own free Gemini key: added here first if there's
    // none yet, then the question goes on as asked.
    if (!AiService().available) {
      await showGeminiKeyDialog(context, title: 'Popcorn Ask');
      if (!mounted || !AiService().available) return;
    }
    // Earlier questions that got an answer, for follow-ups.
    final history = [
      for (final t in _turns)
        if (t.answer != null) (t.request, t.answer!),
    ];
    final turn = _Turn(request, _nextLooking());
    _controller.clear();
    _focus.unfocus();
    // On a TV the remote goes back to the field's bar (see TvTextField):
    // up from it to the answer, OK on it for a follow-up.
    if (TvDevice.isTv) _fieldBar.requestFocus();
    setState(() {
      _turns.add(turn);
      _pinned = turn;
      _roomFor = turn;
    });
    // Up to the top, the shimmer saying it's looking under it.
    _queueHold(animate: true);

    try {
      final answer = await AiService().suggest(
        request,
        history: history,
        mode: widget.mode,
        onModel: (model) {
          if (mounted && model >= AiService.slowFrom && !turn.slow) {
            setState(() => turn.slow = true);
          }
        },
      );
      turn.answer = answer;
      // Picks that couldn't be found: its line about them would be about
      // nothing. A reply with no picks at all is just shown.
      if (answer.noneFound || answer.message.isEmpty) {
        turn.error =
            "Couldn't find those titles. Try describing it another way.";
      }
    } on AiUnavailable catch (e) {
      turn.error = e.message;
    } catch (_) {
      turn.error =
          "Couldn't reach the AI. Check your connection and try again.";
    }
    // Gone if a new chat was started meanwhile: its answer goes too.
    if (!mounted || !_turns.contains(turn)) return;
    final entrance = turn.revealTime +
        Duration(
            milliseconds: (turn.answer?.titles.length ?? 0) * 50 +
                80 +
                _Appear.duration.inMilliseconds);
    _lockedUntil = DateTime.now().add(entrance);
    _unlock?.cancel();
    _unlock = Timer(entrance, () {
      if (mounted) setState(() {});
    });
    setState(() => turn.answeredAt = DateTime.now());
    // The answer comes in below the question, where it is; the room under
    // it shrinks to what's still needed. Then it's let go of.
    _afterLayout(() {
      _fitRoom();
      _pinned = null;
    });
  }

  /// Starts over: the conversation cleared, and with it what follow-ups
  /// would carry on from (see AiService.suggest's history). An answer
  /// still on its way is dropped when it comes.
  void _newChat() {
    _unlock?.cancel();
    _controller.clear();
    _focus.unfocus();
    setState(() {
      _turns.clear();
      _pinned = null;
      _roomFor = null;
      _room = 0;
      _lockedUntil = DateTime(0);
      _fromBottom = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _afterLayout(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) action();
    });
  }

  void _open(Movie movie) => Navigator.push(
        context,
        SlidingPageRoute(builder: (_) => DetailsScreen(movie: movie)),
      );

  // The field's height, measured after each layout (it grows with longer
  // requests), so the content below the posters always clears it.
  final _fieldKey = GlobalKey();
  double _fieldHeight = 48;

  void _measureField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final height = _fieldKey.currentContext?.size?.height;
      if (height != null && (height - _fieldHeight).abs() > 0.5) {
        setState(() => _fieldHeight = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The room the list is about to be laid out with: what its scroll
    // extent includes from the next layout on (see _fitRoom).
    _laidRoom = _room;
    // The keyboard covers the bottom nav bar, which isn't moved up with
    // this tab's content; the field then sits just above the keyboard.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = keyboard > 0;
    _keepFromBottom(keyboard);
    _measureField();
    return ScreenScaffold(
      bottomNavTab: BottomNavTab.ai,
      // The website's Ask logo (the filled app icon and "ask"), plain
      // white.
      title: Semantics(
        label: 'Popcorn Ask',
        image: true,
        child: SvgPicture.asset('assets/ask-logo.svg', height: 30),
      ),
      body: (context, isDesktop, padding) {
        final side = isDesktop ? 60.0 : 16.0;
        // The field where Search's is. In a wide window's side column, on
        // its foot, but a phone's margin in from its sides: right against
        // them, the column cut off the trace's glow, which spills some
        // 14px past the glass.
        final fieldSide = side;
        // Just above the bottom nav bar's buttons: padding.bottom keeps clear
        // of its whole fade, taller than the buttons themselves. With no bar
        // at the foot (a wide window's, at the top; the side column),
        // padding.bottom is just the safe area, and the field sits above it.
        final barAtFoot =
            !navBarAtTop(context) && !SideColumnScope.inColumn(context);
        final fieldBottom = keyboardOpen
            ? 8.0
            : barAtFoot
                ? padding.bottom - 34
                // 16px up, in the side column too: on its foot, the
                // column cut off the trace's glow below the field. Search's
                // bar sits the same.
                : padding.bottom + 16;
        // Room for the field, and a gap so a poster's title isn't right
        // against it.
        final contentBottom =
            _fieldOnTop ? padding.bottom + 16 : fieldBottom + _fieldHeight + 24;
        return Stack(
          children: [
            // The glow across the top, behind everything — on a TV, up
            // from the foot, the whole tab being the other way up there.
            Positioned(
              top: _fieldOnTop ? null : 0,
              bottom: _fieldOnTop ? 0 : null,
              left: 0,
              right: 0,
              height: MediaQuery.sizeOf(context).height * 0.55,
              // Blooming down from the top on Ask's entrance (up from the
              // foot on a TV).
              child: _Entrance(
                shown: _presented,
                duration: const Duration(milliseconds: 1400),
                builder: (t, child) => Opacity(
                  opacity: t,
                  child: Transform.scale(
                    scaleY: 0.5 + 0.5 * t,
                    alignment: _fieldOnTop
                        ? Alignment.bottomCenter
                        : Alignment.topCenter,
                    child: child,
                  ),
                ),
                child: IgnorePointer(
                  child: Transform.flip(
                    flipY: _fieldOnTop,
                    child: _Glow(thinking: _asking),
                  ),
                ),
              ),
            ),
            Positioned.fill(child: _content(side, isDesktop, contentBottom)),
            // Down to the latest, while it's out of sight, as in ChatGPT.
            // Scaled in and out: glass can't fade.
            Positioned(
              left: 0,
              right: 0,
              bottom: _fieldOnTop
                  ? padding.bottom + 16
                  : fieldBottom + _fieldHeight + 12,
              child: Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _awayFromEnd,
                  builder: (context, away, button) => IgnorePointer(
                    ignoring: !away,
                    child: AnimatedScale(
                      scale: away ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: away ? Curves.easeOutBack : Curves.easeInCubic,
                      child: button,
                    ),
                  ),
                  child: Tooltip(
                    message: 'Go to the latest',
                    child: GlassCircleButton(
                      icon: Icons.arrow_downward_rounded,
                      onPressed: _toEnd,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: fieldSide,
              right: fieldSide,
              top: _fieldOnTop ? ScreenScaffold.contentTop(context) : null,
              bottom: _fieldOnTop ? null : fieldBottom,
              // Coming up into place on Ask's entrance, after the glow's
              // begun.
              child: _Entrance(
                shown: _presented,
                duration: const Duration(milliseconds: 900),
                delay: 0.35,
                builder: (t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, (1 - t) * 28),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(key: _fieldKey, child: _field()),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _content(double side, bool isDesktop, double bottom) {
    final grid = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: isDesktop ? 200 : 150,
      childAspectRatio: isDesktop ? (200 / 340) : 0.58,
      crossAxisSpacing: isDesktop ? 16 : 12,
      mainAxisSpacing: isDesktop ? 16 : 12,
    );
    return GestureDetector(
      onTap: _focus.unfocus,
      behavior: HitTestBehavior.translucent,
      child: NotificationListener<ScrollMetricsNotification>(
        // The conversation grew or shrank under a still list.
        onNotification: (_) {
          _queueFitRoom();
          _updateAway();
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _onListScroll,
          child: KeyboardAway(
            focusNode: _focus,
            child: CustomScrollView(
              controller: _scroll,
              // No stretch at the ends, which read as a bump: the list just
              // stops, as in ChatGPT.
              scrollBehavior:
                  ScrollConfiguration.of(context).copyWith(overscroll: false),
              // On phones a drag puts the keyboard away (KeyboardAway, round
              // this list), so the tab buttons show again (owner, 2 Dec 2026:
              // an iPhone has no Back button to close it).
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: _top)),
                // On a TV, at the foot of the screen, the other way up (the
                // field's at the top there).
                if (_turns.isEmpty && _fieldOnTop)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 0, side, bottom),
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: KeyedSubtree(
                          key: ValueKey(_presented),
                          child: _intro(upsideDown: true),
                        ),
                      ),
                    ),
                  )
                else if (_turns.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    // Anew on Ask's entrance, so it rises in then.
                    sliver: SliverToBoxAdapter(
                      child: KeyedSubtree(
                        key: ValueKey(_presented),
                        child: _intro(),
                      ),
                    ),
                  ),
                for (final turn in _turns) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, _bubbleGap, side, 14),
                    sliver: SliverToBoxAdapter(
                        child: _Appear(child: _bubble(turn))),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 16),
                    sliver: SliverToBoxAdapter(
                      // Anew when the answer replaces "Finding picks…".
                      child: _Appear(
                        key: ValueKey(turn.waiting),
                        child: _reply(turn),
                      ),
                    ),
                  ),
                  if (turn.answer?.titles.isNotEmpty ?? false)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 0, side, 28),
                      sliver: SliverGrid.builder(
                        gridDelegate: grid,
                        itemCount: turn.answer!.titles.length,
                        itemBuilder: (context, i) {
                          final movie = turn.answer!.titles[i];
                          // One after another, after the line about them.
                          return _Appear(
                            animate: turn.entering,
                            delay: turn.revealTime +
                                Duration(milliseconds: 80 + 50 * i),
                            child: MoviePoster(
                              movie: movie,
                              showTitle: true,
                              width: double.infinity,
                              height: double.infinity,
                              onTap: () => _open(movie),
                            ),
                          );
                        },
                      ),
                    ),
                ],
                // Under the latest answer, once it's in.
                // Not under "couldn't reach the AI" and the like.
                if (_turns.isNotEmpty &&
                    _turns.last.answer != null &&
                    _turns.last.error == null)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                    sliver: SliverToBoxAdapter(
                      child: _Appear(
                        key: ValueKey(_turns.length),
                        animate: _turns.last.entering,
                        delay: _turns.last.revealTime +
                            Duration(
                                milliseconds: 200 +
                                    50 *
                                        (_turns.last.answer?.titles.length ??
                                            0)),
                        child: _disclaimer(),
                      ),
                    ),
                  ),
                if (!(_turns.isEmpty && _fieldOnTop))
                  SliverToBoxAdapter(child: SizedBox(height: bottom + _room)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // A quiet word that answers can be wrong, after Ask's own logo (the
  // popcorn and "ask", as on the page's title and the Ask button), on
  // nothing (owner, 2 Dec 2026: no badge behind it).
  Widget _disclaimer() {
    return Row(
      children: [
        SvgPicture.asset(
          'assets/ask-logo.svg',
          height: 14,
          colorFilter: const ColorFilter.mode(Colors.white70, BlendMode.srcIn),
        ),
        const SizedBox(width: 6),
        const Flexible(
          child: Text(
            'is AI and can make mistakes.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ),
      ],
    );
  }

  // The request, as a chat bubble on the right.
  Widget _bubble(_Turn turn) {
    return Align(
      key: turn.bubbleKey,
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        // A soft pill, its light tint letting the glow show through.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Text(
              turn.request,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                height: 1.35,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // What came back for [turn]: still looking, the AI's line about its
  // picks, or what went wrong.
  Widget _reply(_Turn turn) {
    if (turn.waiting) return _status(turn);
    if (turn.error != null) return _note(turn.error!);
    final answer = turn.answer!;
    final leftOut = answer.leftOut;
    // As the user typed it, "netflix" maybe: capitalised.
    final named = answer.service ?? '';
    final service =
        named.isEmpty ? named : named[0].toUpperCase() + named.substring(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (answer.message.isNotEmpty)
          _WordReveal(
            text: answer.message,
            animate: turn.entering,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              height: 1.4,
            ),
          ),
        if (leftOut > 0 || answer.noneOnService) ...[
          const SizedBox(height: 6),
          Text(
            answer.noneOnService
                ? "These aren't on $service in your country right now, but "
                    'you can still watch them here.'
                : leftOut == 1
                    ? "I found 1 more, but it isn't on $service in your "
                        "country right now, so I've left it out."
                    : "I found $leftOut more, but they aren't on $service in "
                        "your country right now, so I've left them out.",
            style: const TextStyle(color: Colors.white38, fontSize: 13),
          ),
        ],
      ],
    );
  }

  // New chat and the field, one piece of frosted glass (see GlassTextBar,
  // Search's too): the field closed to typing with no Gemini key yet, and
  // "Add key" in send's place.
  Widget _field() => ValueListenableBuilder<String?>(
        valueListenable: GeminiKeyService().key,
        builder: (context, key, _) {
          final hasKey = key != null;
          return GlassTextBar(
            controller: _controller,
            focusNode: _focus,
            barFocus: _fieldBar,
            enabled: hasKey,
            hintText: hasKey ? "What's up?" : 'Add a key to ask',
            maxLines: 4,
            maxLength: 300,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _ask(),
            // Faded and untappable while the chat's already new.
            leadingIcon: Icons.add_rounded,
            leadingTooltip: 'New chat',
            onLeadingPressed: _turns.isNotEmpty ? _newChat : null,
            traceColors: _traceColors,
            tab: BottomNavTab.ai,
            mode: widget.mode,
            // After its entrance (the first opening).
            traceDelay: const Duration(milliseconds: 650),
            trailing: !hasKey
                ? TextButton.icon(
                    onPressed: () =>
                        showGeminiKeyDialog(context, title: 'Popcorn Ask'),
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text(
                      'Add key',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      fixedSize: const Size.fromHeight(38),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      shape: const StadiumBorder(),
                    ),
                  )
                // Faded and untappable until something's typed.
                : ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _controller,
                    builder: (context, value, icon) => IconButton(
                      onPressed: _locked || value.text.trim().isEmpty
                          ? null
                          : () => _ask(),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                      style: IconButton.styleFrom(
                        fixedSize: const Size(38, 38),
                        minimumSize: const Size(38, 38),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor: Colors.white24,
                      ),
                    ),
                  ),
          );
        },
      );

  // The line run round the field on Ask's first opening: the app icon's
  // pastels (see AppIridescence), head to tail cream, pink, tan.
  static const _traceColors = [
    Color(0xFFFBEFB8),
    Color(0xFFF8B4CB),
    Color(0xFFF4CDA6),
  ];

  /// [upsideDown]: on a TV, the other way up — the examples first and
  /// the title last, at the foot of the screen (see _content).
  Widget _intro({bool upsideDown = false}) {
    final parts = <Widget>[
      // One after another, as the glow blooms.
      const _Appear(
        delay: Duration(milliseconds: 150),
        child: Text(
          'What are we watching?',
          style: TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
      ),
      const SizedBox(height: 8),
      const _Appear(
        delay: Duration(milliseconds: 260),
        child: Text(
          "Tell me the vibe, the occasion or a show you loved, and I'll "
          'find you something great.',
          style: TextStyle(color: Colors.white60, fontSize: 15, height: 1.4),
        ),
      ),
      const SizedBox(height: 22),
      // One under the other, each as wide as its words.
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, example) in _examplesHere.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            _Appear(
              delay: Duration(milliseconds: 380 + 70 * i),
              child: _ExamplePill(text: example, onTap: () => _ask(example)),
            ),
          ],
        ],
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: upsideDown ? parts.reversed.toList() : parts,
    );
  }

  Widget _status(_Turn turn) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _Thinking(text: turn.looking),
        ),
        if (turn.slow)
          const Text(
            'Still looking. This can take up to a minute right now…',
            style: TextStyle(color: Colors.white54, fontSize: 14),
          ),
      ],
    );
  }

  Widget _note(String text, {bool strong = false}) {
    return Text(
      text,
      style: TextStyle(
        color: strong ? Colors.white : Colors.white70,
        fontSize: 15,
        height: 1.4,
      ),
    );
  }
}

/// [child] made to enter through [builder] (0 to 1) once [shown], and
/// hidden (0) till then: Ask's entrance. [delay] is the share of
/// [duration] waited first.
class _Entrance extends StatelessWidget {
  final bool shown;
  final Duration duration;
  final double delay;
  final Widget Function(double t, Widget child) builder;
  final Widget child;

  const _Entrance({
    required this.shown,
    required this.duration,
    this.delay = 0,
    required this.builder,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: duration,
      curve: Interval(delay, 1, curve: Curves.easeOutCubic),
      child: child,
      // Always through [builder], even at 1 (its Opacity and Transform then
      // cost nothing), so [child] is never rebuilt anew.
      builder: (context, t, child) => builder(t, child!),
    );
  }
}

/// [child] fading in and rising a little into place, after [delay] — once,
/// when it's first built.
class _Appear extends StatelessWidget {
  final Widget child;
  final Duration delay;

  /// Whether to make the entrance at all, rather than just show [child].
  final bool animate;

  const _Appear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.animate = true,
  });

  static const duration = Duration(milliseconds: 380);

  @override
  Widget build(BuildContext context) {
    if (!animate) return child;
    final total = delay + duration;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      ),
    );
  }
}

// The app's colours, as on Ask's button (see FloatingBottomNavBar):
// Popcorn's cream, Library's tan and Groovy's pink.
const _cream = Color(0xFFFDEDAD);
const _tan = Color(0xFFD4A574);
const _pink = Color(0xFFE91E63);

/// The soft glow across the top of Ask, after Gemini's: the app's
/// colours fading down into black, drifting slowly about (on AskClock,
/// with the orbs), and breathing while [thinking]. Plain gradients, drawn
/// straight — no layers.
class _Glow extends StatefulWidget {
  final bool thinking;

  const _Glow({required this.thinking});

  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  final _clock = AskClockSubscription();

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.update(context);
  }

  @override
  void didUpdateWidget(_Glow old) {
    super.didUpdateWidget(old);
    if (old.thinking != widget.thinking) _follow();
  }

  void _follow() {
    if (widget.thinking) {
      _breath.repeat(reverse: true);
    } else {
      _breath.animateBack(0, duration: const Duration(milliseconds: 600));
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: _GlowPainter(_breath, AskClock.time), size: Size.infinite);
}

class _GlowPainter extends CustomPainter {
  final Animation<double> breath;
  final ValueListenable<double> time;

  _GlowPainter(this.breath, this.time)
      : super(repaint: Listenable.merge([breath, time]));

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final t = Curves.easeInOut.transform(breath.value);
    // Brighter, and reaching a little further, on each breath in.
    final strength = 0.75 + 0.35 * t;
    final seconds = time.value;
    for (final (i, (color, alpha, x, reach)) in [
      (_pink, 0.30, 0.15, 0.95),
      (_tan, 0.30, 0.6, 1.0),
      (_cream, 0.16, 0.95, 0.85),
    ].indexed) {
      // Each drifting slowly side to side and swelling a little, on its
      // own pace (a sway every 20–30 seconds).
      final a = seconds * 2 * math.pi / (20 + 5 * i) + i * 2.1;
      final centre = Offset(
          w * (x + 0.12 * math.sin(a)), -h * (0.12 + 0.04 * math.cos(a)));
      final radius = h * reach * (1 + 0.08 * t + 0.06 * math.sin(a * 0.8));
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [
            color.withValues(alpha: alpha * strength),
            color.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.breath != breath;
}

/// "Finding something you'll love…", with a soft band of the app's
/// colours sweeping slowly across it: the AI thinking. Painted straight
/// into the letters (a shader on the text's paint) — no layer.
class _Thinking extends StatefulWidget {
  final String text;

  const _Thinking({required this.text});

  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth, 280.0);
        return AnimatedBuilder(
          animation: _sweep,
          builder: (context, _) {
            // The band crossing from just off the left to just off the
            // right, eased so it lingers less at the ends.
            final x =
                -width + 2 * width * Curves.easeInOut.transform(_sweep.value);
            return Text(
              widget.text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                foreground: Paint()
                  ..shader = const LinearGradient(
                    // The icon's pastels (see AppIridescence), softened:
                    // a gentle sheen rather than a flash of colour.
                    colors: [
                      Colors.white38,
                      Color(0xB3FBEFB8),
                      Color(0xA6F8B4CB),
                      Color(0xB3F4CDA6),
                      Colors.white38,
                    ],
                    stops: [0.1, 0.35, 0.5, 0.65, 0.9],
                  ).createShader(Rect.fromLTWH(x, 0, width, 20)),
              ),
            );
          },
        );
      },
    );
  }
}

/// [text] appearing a word at a time, each fading in, as replies do in
/// chat apps. The whole text is laid out from the start, unseen words
/// clear, so lines don't reflow as it fills in.
class _WordReveal extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool animate;

  const _WordReveal({
    required this.text,
    required this.style,
    this.animate = true,
  });

  static const perWord = Duration(milliseconds: 38);

  @override
  State<_WordReveal> createState() => _WordRevealState();
}

class _WordRevealState extends State<_WordReveal>
    with SingleTickerProviderStateMixin {
  late final List<String> _words =
      widget.text.split(RegExp(r'(?<=\s)')); // Each keeps its space.

  // A spoiler's headings ("1. The Pen Pal Beginning") and its "Spoiler
  // ahead!": lines of their own, shown bold.
  static final _heading = RegExp(r'^(\d{1,2}\.\s+\S.{0,70}|Spoiler ahead!)$');
  late final Set<int> _bold = () {
    final bold = <int>{};
    var lineStart = 0;
    final line = StringBuffer();
    for (var i = 0; i < _words.length; i++) {
      line.write(_words[i]);
      if (_words[i].contains('\n') || i == _words.length - 1) {
        if (_heading.hasMatch(line.toString().trim())) {
          for (var j = lineStart; j <= i; j++) {
            bold.add(j);
          }
        }
        lineStart = i + 1;
        line.clear();
      }
    }
    return bold;
  }();
  late final _shown = AnimationController(
    vsync: this,
    // Each word takes [perWord]; a few more' time to fade in the last. A
    // long reply (a full spoiler) comes in faster, in under 5 s all told.
    duration: _WordReveal.perWord * math.min(_words.length + 4, 120),
  );

  @override
  void initState() {
    super.initState();
    widget.animate ? _shown.forward() : _shown.value = 1;
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.style.color ?? Colors.white;
    return AnimatedBuilder(
      animation: _shown,
      builder: (context, _) {
        // How many words are in, the last of them partly faded in.
        final shown = _shown.value * (_words.length + 4) - 1;
        return Text.rich(
          TextSpan(
            style: widget.style,
            children: [
              for (final (i, word) in _words.indexed)
                TextSpan(
                  text: word,
                  style: TextStyle(
                    color: color.withValues(
                        alpha: color.a * ((shown - i) / 4).clamp(0.0, 1.0)),
                    fontWeight: _bold.contains(i) ? FontWeight.w700 : null,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// An idea to start from on Ask's empty screen: a pill of the app's
/// frosted glass (as the bottom nav bar's buttons), the glow behind
/// showing softly through. Grouped with the other glass: none overlap.
class _ExamplePill extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _ExamplePill({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder();
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(100)),
      child: GlassBlur(
        grouped: true,
        reducedTint: Colors.black,
        child: Material(
          color: glassTint(context),
          shape: shape.copyWith(side: BorderSide(color: kGlassEdge)),
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: onTap,
            customBorder: shape,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
