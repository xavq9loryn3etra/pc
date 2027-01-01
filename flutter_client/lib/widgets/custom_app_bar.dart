import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'glass_blur.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:vector_graphics/vector_graphics_compat.dart'
    show RenderingStrategy;
import '../theme/app_theme.dart';
import '../enums/app_mode.dart';
import '../services/app_mode_service.dart';
import '../screens/search_screen.dart';
import '../screens/favorites_screen.dart';
import 'mode_switcher_dialog.dart';
import 'picture_brightness.dart';
import 'floating_bottom_nav_bar.dart';

class CustomAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title;
  final Widget? leading;
  final List<Widget>? actions;
  final double scrollOffset;
  final double? forceOpacity;
  final VoidCallback? onSearchTap;
  final VoidCallback? onFavoritesTap;
  final VoidCallback? onModeSwitchTap;
  final VoidCallback? onLogoLongPress;
  final bool showActions;
  final bool showModeSwitch;
  final bool automaticallyImplyLeading;
  final bool centerTitle;
  final double? titleSpacing;
  final double? leadingWidth;

  /// The home's scroll: the logo scrolls away with the page (ScrollsAway).
  final ScrollController? logoScroll;

  /// The home's: how strongly its logo needs a shadow over the picture
  /// under it.
  final LogoShade? logoShade;

  const CustomAppBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.scrollOffset = 0.0,
    this.forceOpacity,
    this.onSearchTap,
    this.onFavoritesTap,
    this.onModeSwitchTap,
    this.onLogoLongPress,
    this.showActions = true,
    this.showModeSwitch = true,
    this.automaticallyImplyLeading = true,
    this.centerTitle = false,
    this.titleSpacing,
    this.leadingWidth,
    this.logoScroll,
    this.logoShade,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(_isWide ? wideToolbarHeight : kToolbarHeight);

  /// On a wide window the bar is taller, its row in line with the tab
  /// buttons at its top right (see FloatingBottomNavBar), which it keeps
  /// clear. preferredSize is read without a context, so this goes by the
  /// app's window.
  static const double wideToolbarHeight = 80;
  static bool get _isWide {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null) return false;
    return view.physicalSize.width / view.devicePixelRatio > kTopNavBreakpoint;
  }

  static const double _logoHeight = 32;
  static const double homeLogoLeft = 24;

  /// Where the phone home's logo is on the screen, before it's scrolled.
  static Rect homeLogoRect(BuildContext context) => Rect.fromLTWH(
      homeLogoLeft,
      MediaQuery.viewPaddingOf(context).top +
          (kToolbarHeight - _logoHeight) / 2,
      _logoHeight * 2, // about what both logos are
      _logoHeight);

  /// Renders the brand wordmark with a drop shadow shaped like the actual
  /// letterforms, not a rectangular box — a plain BoxShadow only shadows a
  /// widget's rectangular bounds, which would paint a visible box behind
  /// the mostly-transparent svg and does nothing useful against a light
  /// hero image behind it (this sits directly over the Home hero backdrop
  /// before the scroll-fade kicks in). Instead the same asset is rendered
  /// twice — once in translucent black, offset slightly behind the real,
  /// brand-colored one — so the shadow traces the letters.
  ///
  /// Both drawn as pictures made once (RenderingStrategy.raster), tinted
  /// as they're drawn, and the shadow unblurred: tinting a vector drawing,
  /// fading it and blurring it each took a layer of its own on every
  /// frame — four of them, still drawn under a details page sliding in.
  ///
  /// Popcorn's in cream; Ramen's in its own colours (its shadow still
  /// one shape).
  Widget _buildDefaultLogo() {
    final ramen = AppModeService().currentMode.value == AppMode.anime;
    Widget logo({Color? shadowTint}) => SvgPicture.asset(
          ramen ? AppMode.anime.logoAsset : 'assets/logo.svg',
          height: _logoHeight,
          renderingStrategy: RenderingStrategy.raster,
          colorFilter: ramen && shadowTint == null
              ? null
              : ColorFilter.mode(
                  shadowTint ?? AppTheme.primaryColor,
                  BlendMode.srcIn,
                ),
        );

    return Stack(
      // Stack's own bounds are set by the plain logo (the only non-Positioned
      // child), sized tight — Stack's default Clip.hardEdge would crop the
      // shadow where its offset pushes it past them. Let it show.
      clipBehavior: Clip.none,
      children: [
        if (logoShade != null)
          Positioned.fill(
            child: LogoShadow(
              asset: ramen ? AppMode.anime.logoAsset : 'assets/logo.svg',
              height: _logoHeight,
              strength: logoShade!,
            ),
          ),
        Positioned(
          top: 1.5,
          left: 0.5,
          child: logo(shadowTint: Colors.black.withValues(alpha: 0.35)),
        ),
        logo(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Gradual opacity calculation (divisor 200)
    final double opacity = forceOpacity ?? (scrollOffset / 200).clamp(0.0, 1.0);
    final wide = navBarAtTop(context);

    final inColumn = SideColumnScope.inColumn(context);

    final bar = AppBar(
      // In the side column, 76: its 44 back button 16 from the top, as
      // from the side (80 lines a wide window's bar up with the tab
      // buttons, which the column sits below).
      toolbarHeight: inColumn
          ? wideToolbarHeight - 4
          : (wide ? wideToolbarHeight : null),
      elevation: 0,
      scrolledUnderElevation: 0,
      // The home's logo scrolling away: whole under the phone's status bar
      // as it goes, as the page under it is. The bar's own clip cut it
      // off at the status bar's edge (owner's S25, 24 Nov 2026).
      clipBehavior: logoScroll != null ? Clip.none : null,
      automaticallyImplyLeading: automaticallyImplyLeading,
      leading: leading,
      centerTitle: centerTitle,
      titleSpacing: titleSpacing,
      leadingWidth: leadingWidth,
      title: GestureDetector(
        onLongPress: onLogoLongPress,
        child: title ??
            (logoScroll == null
                ? _buildDefaultLogo()
                : ScrollsAway(
                    scroll: logoScroll!, child: _buildDefaultLogo())),
      ),
      backgroundColor: Colors.transparent,
      flexibleSpace: opacity > 0.01
          ? ClipRect(
              child: GlassBlur(
                // Lower peak sigma than the original 20 — this blur is live
                // while scrolling (recomputed every frame), the single
                // highest-frequency backdrop blur in the app, so its cost
                // matters most. See mode_switcher_dialog.dart's comment.
                // Grouped with the floating nav bar's glass (they never
                // overlap). Its own tint is all it needs: 90% black, and
                // solid black where the glass is plain — nothing shows
                // through it then.
                sigma: 10 * opacity,
                grouped: true,
                reducedTint: Colors.transparent,
                child: Container(
                  color: Colors.black.withValues(
                      alpha: opacity *
                          (PlainGlassScope.of(context) ? 1.0 : 0.9)),
                ),
              ),
            )
          : const SizedBox.shrink(),
      actions: [
        ..._actions(context),
        // Room for the tab buttons, which sit here on a wide window.
        if (wide) SizedBox(width: topNavWidth(context) + kTopNavRight + 8),
      ],
    );
    // See-through on Home: the picture under it says whether the phone's
    // clock is dark, where an AppBar always says so itself.
    return logoScroll == null ? bar : ClockFromBelow(child: bar);
  }

  List<Widget> _actions(BuildContext context) {
    return actions ??
        [
          if (showActions) ...[
            IconButton(
              icon: const Icon(Icons.search_rounded, size: 28),
              onPressed: onSearchTap ??
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SearchScreen()),
                    );
                  },
            ),
            IconButton(
              icon: const Icon(Icons.favorite_border_rounded, size: 28),
              onPressed: onFavoritesTap ??
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const FavoritesScreen()),
                    );
                  },
            ),
          ],
          // App Mode Switcher (Mobile Only)
          if (showModeSwitch)
            IconButton(
              icon: const Icon(Icons.grid_view_rounded, size: 28),
              onPressed:
                  onModeSwitchTap ?? () => showModeSwitcherDialog(context),
            ),
          const SizedBox(width: 16),
        ];
  }
}

/// A soft dark shadow in the shape of [asset]'s letters, [strength] (0 to
/// 1) of it showing, easing as that changes: for a logo over a bright
/// picture. Drawn once, when it's first needed, and kept as a picture: a
/// live blur would cost on every frame.
class LogoShadow extends StatefulWidget {
  final String asset;
  final double height;
  final ValueListenable<double> strength;

  const LogoShadow({
    super.key,
    required this.asset,
    required this.height,
    required this.strength,
  });

  @override
  State<LogoShadow> createState() => _LogoShadowState();
}

class _LogoShadowState extends State<LogoShadow>
    with SingleTickerProviderStateMixin {
  // Room round the letters for the blur.
  static const _room = 36.0;

  late final _opacity = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));
  ui.Image? _shadow;
  String? _drawn;

  @override
  void initState() {
    super.initState();
    widget.strength.addListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(LogoShadow old) {
    super.didUpdateWidget(old);
    if (old.strength != widget.strength) {
      old.strength.removeListener(_update);
      widget.strength.addListener(_update);
    }
    _update();
  }

  @override
  void dispose() {
    widget.strength.removeListener(_update);
    _opacity.dispose();
    _shadow?.dispose();
    super.dispose();
  }

  void _update() {
    final strength = widget.strength.value;
    if (strength > 0 && _drawn != widget.asset) _draw();
    _opacity.animateTo(strength, curve: Curves.easeOut);
  }

  Future<void> _draw() async {
    final asset = _drawn = widget.asset;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final ui.Image image;
    try {
      final logo = await vg.loadPicture(SvgAssetLoader(asset), null);
      final scale = widget.height / logo.size.height;
      final size = Size(logo.size.width * scale + _room * 2,
          widget.height + _room * 2);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(dpr);
      // A wide, faint one for the picture round the letters and a close,
      // darker one for their edges.
      for (final (blur, dark) in const [(9.0, 0.8), (2.5, 0.6)]) {
        canvas.saveLayer(
          Offset.zero & size,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
                sigmaX: blur, sigmaY: blur, tileMode: TileMode.decal)
            ..colorFilter = ColorFilter.mode(
                Colors.black.withValues(alpha: dark), BlendMode.srcIn),
        );
        canvas
          ..translate(_room, _room + 1)
          ..scale(scale)
          ..drawPicture(logo.picture)
          ..restore();
      }
      final picture = recorder.endRecording();
      image = await picture.toImage(
          (size.width * dpr).ceil(), (size.height * dpr).ceil());
      picture.dispose();
      logo.picture.dispose();
    } catch (_) {
      return; // The logo has its thin shadow all the same.
    }
    if (!mounted || asset != widget.asset) {
      image.dispose();
      return;
    }
    setState(() {
      _shadow?.dispose();
      _shadow = image;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shadow = _shadow;
    if (shadow == null) return const SizedBox.shrink();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -_room,
          top: -_room,
          right: -_room,
          bottom: -_room,
          child: RawImage(image: shadow, fit: BoxFit.fill, opacity: _opacity),
        ),
      ],
    );
  }
}

/// The home's logo, scrolling up and away with the page under it, as part
/// of it rather than staying at the top (owner, 24 Nov 2026; it sat on a
/// frosted island once scrolled before). Moved as it's drawn: only the
/// logo repaints as the page scrolls.
class ScrollsAway extends StatelessWidget {
  final ScrollController scroll;
  final Widget child;

  const ScrollsAway({super.key, required this.scroll, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: scroll,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: Offset(
            0, scroll.hasClients && scroll.position.hasPixels ? -scroll.offset : 0),
        child: child,
      ),
    );
  }
}
