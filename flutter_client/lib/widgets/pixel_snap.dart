import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Paints [child] on whole screen pixels sideways. A page sliding in or out
/// passes through parts of a pixel, and the phone's drawing engine keeps each
/// letter per quarter of a pixel: every letter on both pages was drawn again
/// and sent to the graphics chip mid-slide (5-12 ms a time on a Galaxy S10+).
/// Put it directly inside what slides, with no fade between.
class PixelSnap extends SingleChildRenderObjectWidget {
  const PixelSnap({super.key, required Widget super.child});

  @override
  RenderPixelSnap createRenderObject(BuildContext context) =>
      RenderPixelSnap(MediaQuery.devicePixelRatioOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderPixelSnap renderObject) {
    renderObject.pixelRatio = MediaQuery.devicePixelRatioOf(context);
  }
}

class RenderPixelSnap extends RenderProxyBox {
  RenderPixelSnap(this._pixelRatio);

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  /// [dx] on the nearest whole pixel of a screen with [pixelRatio].
  static double snap(double dx, double pixelRatio) =>
      pixelRatio > 0 ? (dx * pixelRatio).roundToDouble() / pixelRatio : dx;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, Offset(snap(offset.dx, _pixelRatio), offset.dy));
  }
}

/// [CupertinoPageRoute], its slide on whole pixels (see [PixelSnap]).
class SlidingPageRoute<T> extends CupertinoPageRoute<T> {
  SlidingPageRoute({required super.builder, super.settings});

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      super.buildTransitions(
          context, animation, secondaryAnimation, PixelSnap(child: child));
}
