import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../services/tv_device.dart';
import '../services/window_full_screen.dart';

/// Phones and tablets: a tap on [child], or a finger dragged up or down on
/// it (a list scrolled, or a page with nothing to scroll yet), puts the
/// keyboard away ([focusNode] lets go), as in Apple's own apps. Search and
/// Ask open with the keyboard up, and it covers the tab buttons; an iPhone
/// has no Back button to close it (owner, 2 Dec 2026). Computers and TVs
/// are left as they were.
class KeyboardAway extends StatefulWidget {
  final FocusNode focusNode;
  final Widget child;

  const KeyboardAway({super.key, required this.focusNode, required this.child});

  @override
  State<KeyboardAway> createState() => _KeyboardAwayState();
}

class _KeyboardAwayState extends State<KeyboardAway> {
  static bool get _applies =>
      !TvDevice.isTv &&
      !WindowFullScreen.isMac && // A Mac: a computer, as Windows.
      (Platform.isAndroid || Platform.isIOS);

  // Where each finger went down, until it's moved far enough to count.
  final Map<int, Offset> _downAt = {};

  // How far a finger goes up or down before it counts as a drag.
  static const _dragAfter = 18.0;

  @override
  Widget build(BuildContext context) {
    if (!_applies) return widget.child;
    // A Listener, not a drag recogniser: it watches the finger without
    // taking the drag from the list under it.
    return Listener(
      // Empty parts of the page too, not just what's drawn on it.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _downAt[e.pointer] = e.position,
      onPointerMove: (e) {
        final start = _downAt[e.pointer];
        if (start == null) return;
        final d = e.position - start;
        if (d.dy.abs() > _dragAfter && d.dy.abs() > d.dx.abs()) {
          _downAt.remove(e.pointer);
          widget.focusNode.unfocus();
        }
      },
      onPointerUp: (e) => _downAt.remove(e.pointer),
      onPointerCancel: (e) => _downAt.remove(e.pointer),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.focusNode.unfocus,
        child: widget.child,
      ),
    );
  }
}
