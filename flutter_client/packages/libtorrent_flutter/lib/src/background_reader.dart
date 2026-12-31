// BackgroundReader — asks something that may be slow to answer, again and
// again, without the asking thread ever waiting for it.

import 'dart:async';
import 'dart:isolate';

/// What a [BackgroundReader] runs, made inside its isolate: [read] each
/// time it's asked, [close] once at the end.
abstract class Reading<T> {
  T read();
  void close();
}

/// Runs a [Reading] in an isolate of its own, kept between reads.
///
/// The engine's status calls each wait for its network thread. Made on the
/// UI thread, as they were, every one of them (each 600 ms) froze the whole
/// app for as long as that thread was busy: 4 to 15 s on a tester's iPhone
/// (Sentry POPCORN-A, POPCORN-J, December 2026).
class BackgroundReader<T> {
  /// [open] makes the reading, inside the isolate: it's sent there, so it
  /// may only hold plain values (make it in a top-level function).
  BackgroundReader(this._open);

  final Reading<T> Function() _open;

  SendPort? _asks;
  Future<void>? _starting;
  Completer<void>? _ended;
  Completer<T?>? _answer;
  bool _closed = false;

  /// One read. Null when the one before hasn't been answered yet (they
  /// never queue up behind a busy engine), when it failed, or once closed.
  Future<T?> read() async {
    if (_closed || _answer != null) return null;
    final answer = _answer = Completer<T?>();
    try {
      if (_asks == null) await (_starting ??= _start());
      final asks = _asks;
      if (_closed || asks == null) {
        _finish(null);
      } else {
        asks.send(true);
      }
    } catch (_) {
      // The isolate didn't start: tried again at the next read.
      _finish(null);
    }
    return answer.future;
  }

  /// Ends the isolate, once a read under way has been answered: after
  /// this, nothing it was reading from is in use.
  Future<void> close() async {
    _closed = true;
    try {
      await _starting;
    } catch (_) {}
    final ended = _ended;
    if (ended == null) return;
    _asks?.send(false);
    await ended.future;
  }

  void _finish(T? value) {
    final answer = _answer;
    _answer = null;
    answer?.complete(value);
  }

  Future<void> _start() async {
    final port = ReceivePort();
    final ready = Completer<void>();
    final ended = Completer<void>();
    port.listen((message) {
      if (message is SendPort) {
        _asks = message;
        ready.complete();
      } else if (message is (T?,)) {
        _finish(message.$1);
      } else {
        // The isolate's gone (onExit): closed, or it failed — then a new
        // one's started at the next read.
        port.close();
        _asks = null;
        _starting = null;
        _ended = null;
        _finish(null);
        if (!ready.isCompleted) ready.completeError(StateError('ended'));
        ended.complete();
      }
    });
    _ended = ended;
    try {
      await Isolate.spawn(_run<T>, (port.sendPort, _open),
          onExit: port.sendPort, debugName: 'BackgroundReader');
    } catch (_) {
      port.close();
      _starting = null;
      _ended = null;
      rethrow;
    }
    await ready.future;
  }

  static void _run<T>((SendPort, Reading<T> Function()) start) {
    final (answers, open) = start;
    final reading = open();
    final asks = ReceivePort();
    answers.send(asks.sendPort);
    asks.listen((again) {
      if (again != true) {
        reading.close();
        asks.close();
        return;
      }
      T? value;
      try {
        value = reading.read();
      } catch (_) {}
      answers.send((value,));
    });
  }
}
