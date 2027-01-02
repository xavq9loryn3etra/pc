import 'package:flutter_client/services/torrent/upload_easing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool look(UploadEasing e, double ahead,
          {bool waiting = false, double left = 5000}) =>
      e.look(waiting: waiting, ahead: ahead, left: left);

  test('a normal start or a skip never eases uploading', () {
    final e = UploadEasing();
    expect(look(e, 0, waiting: true), isFalse);
    expect(look(e, 20), isFalse);
    expect(look(e, 60), isFalse);
    expect(look(e, 0, waiting: true), isFalse);
    expect(look(e, 50), isFalse);
  });

  test('a slow start, a film waiting for data or little in ahead eases it', () {
    for (final waiting in [true, false]) {
      final e = UploadEasing();
      expect(look(e, 3, waiting: waiting), isFalse);
      expect(look(e, 3, waiting: waiting), isTrue);
    }
  });

  test('as usual again only once it has stayed well ahead', () {
    final e = UploadEasing();
    look(e, 0, waiting: true);
    expect(look(e, 0, waiting: true), isTrue);
    for (var i = 0; i < 10; i++) {
      expect(look(e, 30), isTrue); // Better, not well.
    }
    expect([for (var i = 0; i < 3; i++) look(e, 45)], everyElement(isTrue));
    expect(look(e, 30), isTrue); // Starts counting again.
    expect([for (var i = 0; i < 3; i++) look(e, 45)], everyElement(isTrue));
    expect(look(e, 45), isFalse);
  });

  test('near the end with the rest in is not struggling', () {
    final e = UploadEasing();
    for (var i = 0; i < 5; i++) {
      expect(look(e, 8, left: 10), isFalse);
    }
  });
}
