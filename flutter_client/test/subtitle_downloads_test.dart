import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_client/services/subtitle_downloads.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const a = 'https://x/a', b = 'https://x/b', c = 'https://x/c';

  test('a download that never answers is given up on, and set aside', () {
    fakeAsync((time) {
      var told = 0;
      final d = SubtitleDownloads(
          fetch: (_) => Completer<String>().future, onChanged: () => told++);
      Object? error;
      d.text(a).then((_) {}, onError: (Object e) {
        error = e;
      });
      time.elapse(const Duration(seconds: 5));
      expect(d.isAway(a), isFalse);
      time.elapse(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
      expect(d.isAway(a), isTrue);
      expect(d.isAway(b), isFalse, reason: 'one failure is that file\'s');
      expect(told, 1);
      d.dispose();
    });
  });

  test('two in a row: the library is away, files on the device are not', () {
    fakeAsync((time) {
      final d = SubtitleDownloads(
          fetch: (url) async => url == c ? 'had' : throw 'no', onChanged: () {});
      d.text(c);
      d.text(a).ignore();
      d.text(b).ignore();
      time.flushMicrotasks();
      expect(d.isAway('https://x/other'), isTrue);
      expect(d.isAway(c), isFalse, reason: 'already had');
      expect(d.isAway(r'C:\temp\popcorn_sub.srt'), isFalse);
      expect(d.isAway('/data/popcorn_sub.srt'), isFalse);
      d.dispose();
    });
  });

  test('comes back by itself once it answers', () {
    fakeAsync((time) {
      var up = false, told = 0;
      final d = SubtitleDownloads(
          fetch: (url) async => up ? 'text of $url' : throw 'no',
          onChanged: () => told++);
      d.text(a).ignore();
      d.text(b).ignore();
      time.elapse(const Duration(seconds: 50));
      expect(d.isAway(a), isTrue);
      up = true;
      final before = told;
      time.elapse(const Duration(seconds: 21));
      expect(d.isAway(a), isFalse);
      expect(d.isAway('https://x/other'), isFalse);
      expect(told, greaterThan(before));
      String? text;
      d.text(a).then((t) => text = t);
      time.flushMicrotasks();
      expect(text, 'text of $a');
      d.dispose();
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('asked twice at once, downloaded once', () {
    fakeAsync((time) {
      var asked = 0;
      final d = SubtitleDownloads(
          fetch: (_) async {
            asked++;
            return 'text';
          },
          onChanged: () {});
      d.text(a);
      d.text(a);
      time.flushMicrotasks();
      d.text(a);
      time.flushMicrotasks();
      expect(asked, 1);
      d.dispose();
    });
  });
}
