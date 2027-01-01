import 'package:flutter_client/services/picture_treatment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  PictureVerdict? look(PictureJudge j, double ms,
          {int frames = 48, int dropped = 0}) =>
      j.hear(frames: frames, milliseconds: ms, dropped: dropped);
  // Past the first look, which is never counted.
  PictureJudge judge(PictureKnown known) {
    final j = PictureJudge(known);
    expect(look(j, 90), isNull);
    return j;
  }

  test('a film starts plain, and sharper once there is time to spare', () {
    final j = judge(PictureKnown.nothing);
    expect(j.sharp, isFalse);
    expect(look(j, 3), isNull);
    expect(look(j, 3), PictureVerdict.tryIt);
    expect(j.sharp, isTrue);
  });

  test('a computer slow with the plain picture is never tried', () {
    final j = judge(PictureKnown.nothing);
    for (var i = 0; i < 50; i++) {
      expect(look(j, 9), isNull);
    }
    expect(j.sharp, isFalse);
  });

  test('back to plain within seconds when it is too much, for good', () {
    final j = judge(PictureKnown.strong);
    expect(j.sharp, isTrue);
    expect(look(j, 15), isNull);
    expect(look(j, 15), PictureVerdict.tooMuch);
    expect(j.sharp, isFalse);
    // Quick again, being plain: not tried over and over; nor in another film.
    for (var i = 0; i < 20; i++) {
      expect(look(j, 2), isNull);
    }
    j.startAfresh();
    expect(look(j, 2), isNull);
    expect(look(j, 2), isNull);
    expect(look(j, 2), isNull);
    expect(j.sharp, isFalse);
  });

  test('far too much: at once', () {
    final j = judge(PictureKnown.strong);
    expect(look(j, 40), PictureVerdict.tooMuch);
  });

  test('so slow that hardly a frame is drawn: not taken for paused', () {
    final j = judge(PictureKnown.strong);
    expect(look(j, 30, frames: 1, dropped: 47), PictureVerdict.tooMuch);
    final k = judge(PictureKnown.strong);
    expect(look(k, 0, frames: 0, dropped: 47), isNull);
    expect(look(k, 0, frames: 0, dropped: 47), PictureVerdict.tooMuch);
  });

  test('one slow look, or frames the download dropped, change nothing', () {
    final j = judge(PictureKnown.strong);
    expect(look(j, 15), isNull);
    expect(look(j, 4), isNull);
    expect(look(j, 15), isNull);
    expect(look(j, 4, dropped: 20), isNull);
    expect(look(j, 4, dropped: 20), isNull);
    // Paused, or loading.
    expect(look(j, 90, frames: 3), isNull);
    expect(j.sharp, isTrue);
  });

  test('frames dropped while drawing is slowish are the picture\'s doing', () {
    final j = judge(PictureKnown.strong);
    expect(look(j, 9, dropped: 5), isNull);
    expect(look(j, 9, dropped: 5), PictureVerdict.tooMuch);
  });

  test('kept up for half a minute: remembered, told once', () {
    final j = judge(PictureKnown.nothing);
    look(j, 3);
    look(j, 3);
    look(j, 200); // Getting ready: not counted.
    final told = [for (var i = 0; i < 40; i++) look(j, 5)].nonNulls;
    expect(told, [PictureVerdict.keepsUp]);
  });

  test(
      'a computer known to be weak stays plain, and is tried again after a '
      'month', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await PictureMemory.read(), PictureKnown.nothing);
    await PictureMemory.write(PictureKnown.weak);
    expect(await PictureMemory.read(), PictureKnown.weak);
    final j = judge(PictureKnown.weak);
    look(j, 2);
    expect(look(j, 2), isNull);
    await PictureMemory.write(PictureKnown.strong);
    expect(await PictureMemory.read(), PictureKnown.strong);
    final old = DateTime.now().subtract(const Duration(days: 31));
    SharedPreferences.setMockInitialValues({
      'picture_computer': ['weak', '${old.millisecondsSinceEpoch}'],
    });
    expect(await PictureMemory.read(), PictureKnown.nothing);
  });
}
