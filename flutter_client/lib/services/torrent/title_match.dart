/// Whether a copy's name has a film's title in it — or one of the titles
/// it goes by elsewhere — for StreamResolver to leave out copies of other
/// films the finders file under it, without losing genuine ones named in
/// another language ("Missione.Salvare.il.Natale.2026…" is The Man with
/// the Bag).
class TitleMatch {
  /// Whether [name] (a release's name, its file's too for a pack) has one
  /// of [titles] in it, for a film out in [year]. As release names are
  /// written: case, accents, punctuation, "the"/"a"/"and"/"part" and
  /// "II"/"2"/"two" don't matter, nor whether words are joined
  /// ("Spiderman"). Also passing:
  ///  - all of a title's words, in another order or with others between
  ///    ("Thor 4 Love and Thunder")
  ///  - the part before a colon, dash or bracket, with the film's year
  ///    ("Birds of Prey 2020")
  ///  - a title's first two words or more, right before the film's year
  ///    ("Dr Strangelove 1964")
  /// True when no title says anything to look for.
  static bool matches(String name, Iterable<String> titles, int year) {
    // ("The Man with the Bag2026": a year stuck to the word before it.)
    final text = _words(name.replaceAllMapped(_stuckYear, (m) => ' ${m[0]}'));
    final textSet = text.toSet();
    final joined = text.join();
    bool isYear(String w) {
      final y = w.length == 4 ? int.tryParse(w) : null;
      return y != null && year > 0 && (y - year).abs() <= 1;
    }

    final hasYear = text.any(isYear);
    var any = false;
    for (final title in {...titles, for (final t in titles) _umlauts(t)}) {
      final words = _words(title);
      if (words.isEmpty) continue;
      any = true;
      if (_endOf(words, text, joined) != null) return true;
      if (words.length >= 2 && words.every(textSet.contains)) return true;
      if (!hasYear) continue;
      final cut = title.indexOf(_subtitle, 1);
      if (cut > 0) {
        final lead = _words(title.substring(0, cut));
        if (lead.isNotEmpty && _endOf(lead, text, joined) != null) return true;
      }
      for (var n = words.length - 1; n >= 2; n--) {
        final end = _endOf(words.sublist(0, n), text, joined, isYear);
        if (end != null) return true;
      }
    }
    return !any;
  }

  // Where a title's second half starts: "Mission: Impossible - Fallout",
  // "Birds of Prey (and the …)".
  static final _subtitle = RegExp(r'[:：(\[–—]|\s-\s');

  /// Where [words] end in [text] (the index after), whole words of it,
  /// joined or not ("spider man", "spiderman") — null when they aren't
  /// there. With [next], only where the word after passes it. In scripts
  /// written without spaces, anywhere in [joined].
  static int? _endOf(List<String> words, List<String> text, String joined,
      [bool Function(String)? next]) {
    final wanted = words.join();
    if (next == null &&
        wanted.length >= 2 &&
        _unspaced.hasMatch(wanted) &&
        joined.contains(wanted)) {
      return text.length;
    }
    for (var i = 0; i < text.length; i++) {
      var at = 0, j = i;
      while (j < text.length && at < wanted.length &&
          wanted.startsWith(text[j], at)) {
        at += text[j].length;
        j++;
      }
      if (at != wanted.length) continue;
      if (next == null || (j < text.length && next(text[j]))) return j;
    }
    return null;
  }

  // Japanese, Chinese and Thai.
  static final _unspaced =
      RegExp(r'[\u0E00-\u0E7F\u3040-\u30FF\u3400-\u9FFF]');

  static final _stuckYear =
      RegExp(r'(?<=\p{L})(?:19|20)\d\d(?!\d)', unicode: true);
  static final _apostrophes = RegExp("['’‘`´ʼ]");
  static final _accents = RegExp(r'[\u0300-\u036F]');
  static final _between = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);

  /// German titles as release names often write them ("Maedchen").
  static String _umlauts(String s) => s
      .replaceAll(RegExp('[äÄ]'), 'ae')
      .replaceAll(RegExp('[öÖ]'), 'oe')
      .replaceAll(RegExp('[üÜ]'), 'ue');

  static List<String> _words(String s) {
    final plain = StringBuffer();
    for (final c in s
        .toLowerCase()
        .replaceAll(_apostrophes, '')
        .replaceAll(_accents, '')
        .split('')) {
      plain.write(_plain[c] ?? c);
    }
    final all = [
      for (final w in plain.toString().split(_between))
        if (w.isNotEmpty) _numbers[w] ?? w,
    ];
    final telling = [
      for (final w in all)
        if (!_fillers.contains(w)) w,
    ];
    return telling.isEmpty ? all : telling;
  }

  static const _fillers = {
    'the', 'a', 'an', 'and', 'part', 'pt', 'episode', 'chapter', 'volume',
    'vol',
  };

  static const _numbers = {
    'ii': '2', 'iii': '3', 'iv': '4', 'v': '5', 'vi': '6', 'vii': '7',
    'viii': '8', 'ix': '9', 'x': '10', 'xi': '11', 'xii': '12', 'xiii': '13',
    'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5',
    'six': '6', 'seven': '7', 'eight': '8', 'nine': '9', 'ten': '10',
    'eleven': '11', 'twelve': '12', 'thirteen': '13',
  };

  static final Map<String, String> _plain = {
    for (final e in const {
      'a': 'àáâãäåāăąǎạảấầẩẫậắằẳẵặ',
      'c': 'çćĉċč',
      'd': 'ďđð',
      'e': 'èéêëēĕėęěẹẻẽếềểễệ',
      'g': 'ĝğġģ',
      'h': 'ĥħ',
      'i': 'ìíîïĩīĭįıỉị',
      'j': 'ĵ',
      'k': 'ķ',
      'l': 'ĺļľŀł',
      'n': 'ñńņňŉ',
      'o': 'òóôõöøōŏőơọỏốồổỗộớờởỡợ',
      'r': 'ŕŗř',
      's': 'śŝşšș',
      't': 'ţťŧț',
      'u': 'ùúûüũūŭůűųưụủứừửữự',
      'w': 'ŵ',
      'y': 'ýÿŷỳỵỷỹ',
      'z': 'źżž',
      'ae': 'æ',
      'oe': 'œ',
      'ss': 'ß',
      'th': 'þ',
      // Russian names write е for ё.
      'е': 'ё',
      ' 2': '²',
      ' 3': '³',
    }.entries)
      for (final c in e.value.split('')) c: e.key,
  };
}
