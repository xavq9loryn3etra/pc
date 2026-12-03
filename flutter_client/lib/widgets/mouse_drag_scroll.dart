import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A mouse drags a list as a finger swipes it (how a row scrolls sideways
/// on a computer without a bar to pull), but only once it has moved as far
/// as a finger must (kTouchSlop, 18 px).
///
/// Flutter's own lists take a mouse drag after 1 px: a click whose mouse
/// or touchpad slipped a pixel while pressed became the start of a drag,
/// and the click was lost — it took a second one (the Windows app, owner,
/// 3 Dec 2026). So the lists no longer take a mouse themselves (see the
/// app's scroll behaviour), and this one recogniser, around the whole app,
/// does it for them: in the gesture arena with every button and card under
/// the pointer, it claims a drag only past the distance a click is allowed
/// to wander (by then the click's already given up), and anything that
/// takes a mouse drag itself (a slider, selecting text) wins first. It
/// moves the innermost list under where the drag began that scrolls that
/// way, exactly as a finger would (ScrollPosition.drag: the same
/// notifications, page snapping and flinging).
class MouseDragScroll extends StatelessWidget {
  const MouseDragScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        gestures: {
          _MouseDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_MouseDragRecognizer>(
            _MouseDragRecognizer.new,
            (_) {},
          ),
        },
        child: child,
      );
}

class _MouseDragRecognizer extends OneSequenceGestureRecognizer {
  _MouseDragRecognizer()
      : super(supportedDevices: const {PointerDeviceKind.mouse});

  int? _pointer;
  int _view = 0;
  Offset _start = Offset.zero;
  Offset _last = Offset.zero;
  bool _accepted = false;
  Axis _axis = Axis.vertical;
  Drag? _drag;
  VelocityTracker? _tracker;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      event.buttons == kPrimaryButton && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _view = event.viewId;
    _start = event.position;
    _last = event.position;
    _accepted = false;
    _tracker = VelocityTracker.withKind(PointerDeviceKind.mouse)
      ..addPosition(event.timeStamp, event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _tracker?.addPosition(event.timeStamp, event.position);
      if (_drag != null) {
        _update(event.position - _last, event);
        _last = event.position;
        return;
      }
      final moved = event.position - _start;
      if (moved.distance <= kTouchSlop) return;
      _axis = moved.dx.abs() > moved.dy.abs() ? Axis.horizontal : Axis.vertical;
      final position = _scrollableAt(_start, _axis);
      if (position == null) {
        resolve(GestureDisposition.rejected);
        return;
      }
      resolve(GestureDisposition.accepted);
      if (!_accepted) return;
      _drag = position.drag(
        DragStartDetails(
          globalPosition: _start,
          sourceTimeStamp: event.timeStamp,
          kind: PointerDeviceKind.mouse,
        ),
        () => _drag = null,
      );
      // The way already come, at once: the list catches up with the mouse.
      _update(moved, event);
      _last = event.position;
    } else if (event is PointerUpEvent) {
      _end();
      _finish(event.pointer);
    } else if (event is PointerCancelEvent) {
      _drag?.cancel();
      _drag = null;
      _finish(event.pointer);
    }
  }

  void _update(Offset delta, PointerEvent event) {
    final along = _axis == Axis.vertical ? delta.dy : delta.dx;
    _drag?.update(DragUpdateDetails(
      globalPosition: event.position,
      localPosition: event.localPosition,
      sourceTimeStamp: event.timeStamp,
      delta: _axis == Axis.vertical ? Offset(0, along) : Offset(along, 0),
      primaryDelta: along,
    ));
  }

  /// Let go: a fling if the mouse was moving fast enough, as a finger's.
  void _end() {
    final drag = _drag;
    if (drag == null) return;
    _drag = null;
    final estimate = _tracker?.getVelocityEstimate();
    var speed = 0.0;
    if (estimate != null) {
      final v = _axis == Axis.vertical
          ? estimate.pixelsPerSecond.dy
          : estimate.pixelsPerSecond.dx;
      if (v.abs() > kMinFlingVelocity) {
        speed = v.clamp(-kMaxFlingVelocity, kMaxFlingVelocity);
      }
    }
    drag.end(DragEndDetails(
      velocity: Velocity(
        pixelsPerSecond:
            _axis == Axis.vertical ? Offset(0, speed) : Offset(speed, 0),
      ),
      primaryVelocity: speed,
    ));
  }

  void _finish(int pointer) {
    // Never a drag: the click (or whatever else) has the pointer.
    if (!_accepted) resolve(GestureDisposition.rejected);
    stopTrackingPointer(pointer);
  }

  /// The innermost list under [global] that scrolls along [axis] and can
  /// be scrolled now. None over text (dragging there selects it).
  ScrollPosition? _scrollableAt(Offset global, Axis axis) {
    final result = HitTestResult();
    GestureBinding.instance.hitTestInView(result, global, _view);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderEditable) return null;
      if (target is! RenderObject) continue;
      // A list's own viewport is hit only where something in it is: on
      // an empty spot (between cards, a page's bare background) it's the
      // list's gesture detector above it that's hit.
      final viewport = _viewportFrom(target);
      if (viewport == null || viewport.axis != axis) continue;
      if (!identical(viewport, target) && !_contains(viewport, global)) {
        continue;
      }
      final offset = viewport.offset;
      if (offset is ScrollPosition &&
          offset.hasContentDimensions &&
          offset.maxScrollExtent > offset.minScrollExtent &&
          offset.physics.shouldAcceptUserOffset(offset)) {
        return offset;
      }
    }
    return null;
  }

  /// [o] if it's a viewport, else the viewport straight below it (through
  /// render objects with one child each, as a Scrollable's are), if any.
  static RenderViewportBase? _viewportFrom(RenderObject o) {
    RenderObject? at = o;
    for (var depth = 0; at != null && depth < 12; depth++) {
      if (at is RenderViewportBase) return at;
      if (at is! RenderObjectWithChildMixin<RenderObject>) return null;
      at = at.child;
    }
    return null;
  }

  static bool _contains(RenderBox box, Offset global) {
    if (!box.hasSize) return false;
    final toGlobal = box.getTransformTo(null);
    final inverse = Matrix4.tryInvert(toGlobal);
    if (inverse == null) return false;
    return (Offset.zero & box.size)
        .contains(MatrixUtils.transformPoint(inverse, global));
  }

  @override
  void acceptGesture(int pointer) {
    _accepted = true;
  }

  @override
  void rejectGesture(int pointer) {
    _drag?.cancel();
    _drag = null;
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    _accepted = false;
    _tracker = null;
  }

  @override
  void dispose() {
    _drag?.cancel();
    _drag = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'mouse drag scroll';
}
