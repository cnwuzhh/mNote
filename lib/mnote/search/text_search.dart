import 'package:saber/mnote/model/models.dart';

/// Search over page text, cards and AI notes.
///
/// PDF text breaks lines inside words ("com-\nplete", PDFium's U+0002
/// hyphen marker) and between words (a line break instead of a space). A
/// plain substring search misses those hits (「System One」 over a line
/// break). Matching is done on a key form instead:
/// * whitespace runs (line breaks too) count as one space;
/// * a hyphen at the end of a line joins the two halves;
/// * hyphens are ignored, so 「sub-goal」 also finds 「subgoal」;
/// * case is ignored.

const _hyphens = {'-', '\u2010', '\u2011', '\u00AD', '\u0002'};
bool _isSpace(String c) =>
    c == ' ' ||
    c == '\n' ||
    c == '\r' ||
    c == '\t' ||
    c == '\u00A0' ||
    c == '\u3000' ||
    c == '\f';
bool _isBreak(String c) => c == '\n' || c == '\r';

/// Text as shown in results: whitespace runs as one space, line-end
/// hyphenation joined, PDFium markers removed; [map] gives each character's
/// index in the original text.
class ShownText {
  new _(this.text, this.map, this.blockEnds);

  factory of(String s) {
    final out = StringBuffer();
    final map = <int>[];
    var i = 0;
    var pendingSpace = -1;
    var pendingBreak = false;
    final breaks = <int>[];
    while (i < s.length) {
      final c = s[i];
      if (_hyphens.contains(c)) {
        // A hyphen at the end of a line: the word goes on on the next line.
        var j = i + 1;
        var broke = false;
        while (j < s.length && _isSpace(s[j])) {
          if (_isBreak(s[j])) broke = true;
          j++;
        }
        if (broke) {
          i = j;
          continue;
        }
        // PDFium's hyphen marker and soft hyphens are not shown.
        if (c == '\u0002' || c == '\u00AD') {
          i++;
          continue;
        }
      }
      if (_isSpace(c)) {
        if (pendingSpace < 0 && map.isNotEmpty) pendingSpace = i;
        if (_isBreak(c) && map.isNotEmpty) pendingBreak = true;
        i++;
        continue;
      }
      if (pendingSpace >= 0) {
        if (pendingBreak) breaks.add(out.length);
        out.write(' ');
        map.add(pendingSpace);
        pendingSpace = -1;
        pendingBreak = false;
      }
      out.write(c);
      map.add(i);
      i++;
    }
    return ShownText._(out.toString(), map, _blockEnds(breaks, out.length));
  }

  /// Line breaks after a short line (a title, a heading, an author line,
  /// the end of a paragraph): a snippet does not run over them.
  static Set<int> _blockEnds(List<int> breaks, int length) {
    if (breaks.length < 2) return const {};
    final lens = <int>[];
    var from = 0;
    for (final b in breaks) {
      lens.add(b - from);
      from = b + 1;
    }
    final sorted = [...lens]..sort();
    final median = sorted[sorted.length ~/ 2];
    return {
      for (var i = 0; i < breaks.length; i++)
        if (lens[i] < median * 0.7) breaks[i],
    };
  }

  final String text;
  final List<int> map;

  /// Indices of the spaces that stand for such a line break.
  final Set<int> blockEnds;

  /// Original range of shown characters [start, end).
  (int, int) original(int start, int end) => (map[start], map[end - 1] + 1);
}

/// Lower-case, hyphen-free form of a [ShownText] used for matching;
/// [map] gives each key character's index in the shown text.
class _Key {
  new(String shown) {
    final b = StringBuffer();
    for (var i = 0; i < shown.length; i++) {
      final c = shown[i];
      if (_hyphens.contains(c)) continue;
      final l = c.toLowerCase();
      b.write(l.length == 1 ? l : c);
      map.add(i);
    }
    text = b.toString();
  }

  late final String text;
  final map = <int>[];
}

/// The form a query is matched in; empty when there is nothing to search.
String queryKey(String query) => _Key(ShownText.of(query.trim()).text).text;

/// One place a query was found in a piece of text.
class Match {
  const new(this.start, this.end);

  /// Range in the shown text.
  final int start, end;
}

/// Finds [key] (see [queryKey]) in [shown].
List<Match> findIn(ShownText shown, String key) {
  if (key.isEmpty) return const [];
  final k = _Key(shown.text);
  final out = <Match>[];
  var from = 0;
  while (true) {
    final i = k.text.indexOf(key, from);
    if (i < 0) break;
    out.add(Match(k.map[i], k.map[i + key.length - 1] + 1));
    from = i + key.length;
  }
  return out;
}

/// A short passage around a hit with the highlighted ranges inside it.
class Snippet {
  const new(this.text, this.marks);

  final String text;
  final List<(int, int)> marks;
}

const _abbreviations = {
  'e.g',
  'i.e',
  'al',
  'fig',
  'figs',
  'eq',
  'eqs',
  'sec',
  'cf',
  'vs',
  'etc',
  'resp',
  'approx',
  'vol',
  'pp',
  'ref',
  'refs',
  'tab',
  'dr',
  'mr',
  'prof',
  'inc',
  'ltd',
  'jr',
  'sr',
};

bool _sentenceEnd(String t, int i) {
  final c = t[i];
  if ('。？！'.contains(c)) return true;
  if (!'.?!'.contains(c)) return false;
  // "e.g. check", "et al. 2020", "Fig. 3": not the end of a sentence.
  if (i + 2 >= t.length) return i + 1 >= t.length || t[i + 1] == ' ';
  if (t[i + 1] != ' ') return false;
  if (c == '.') {
    // The word before the full stop: an abbreviation or an initial?
    var w = i;
    while (w > 0 && t[w - 1] != ' ' && t[w - 1] != '(') {
      w--;
    }
    final word = t.substring(w, i).toLowerCase();
    if (word.length == 1 || _abbreviations.contains(word)) return false;
  }
  final n = t[i + 2];
  return n.toUpperCase() == n && n.toLowerCase() != n;
}

/// The sentence around [m] (cut to about [maxBefore] / [maxAfter]
/// characters), with every match of [key] in it marked.
Snippet sentenceAround(
  ShownText shown,
  Match m,
  String key, {
  int maxBefore = 140,
  int maxAfter = 200,
}) {
  final t = shown.text;
  var s = m.start;
  final minS = (m.start - maxBefore).clamp(0, t.length);
  bool end(int i) => _sentenceEnd(t, i) || shown.blockEnds.contains(i);
  while (s > minS && !end(s - 1)) {
    s--;
  }
  final cutStart = s == minS && s > 0;
  if (cutStart) {
    // Start at a word.
    final sp = t.indexOf(' ', s);
    if (sp >= 0 && sp < m.start) s = sp + 1;
  }
  while (s < m.start && t[s] == ' ') {
    s++;
  }
  var e = m.end;
  final maxE = (m.end + maxAfter).clamp(0, t.length);
  while (e < maxE && !end(e)) {
    e++;
  }
  var cutEnd = false;
  if (e < t.length && end(e)) {
    e++;
  } else if (e < t.length) {
    cutEnd = true;
    final sp = t.lastIndexOf(' ', e);
    if (sp > m.end) e = sp;
  }
  final body = t.substring(s, e).trim();
  final lead = body.isEmpty ? 0 : t.indexOf(body, s) - s;
  final prefix = cutStart ? '…' : '';
  final suffix = cutEnd ? '…' : '';
  final marks = <(int, int)>[];
  for (final x in findIn(ShownText.of(body), key)) {
    marks.add((x.start + prefix.length, x.end + prefix.length));
  }
  if (marks.isEmpty) {
    final a = m.start - s - lead + prefix.length;
    marks.add((a, a + m.end - m.start));
  }
  return Snippet('$prefix$body$suffix', marks);
}

/// A hit in a document's text.
class TextHit {
  new({
    required this.docId,
    required this.page,
    required this.start,
    required this.end,
    required this.snippet,
    required this.indexInPage,
  });

  final String docId;
  final int page;

  /// Range in the page's original text (for the highlight on the page).
  final int start, end;
  final Snippet snippet;

  /// 0-based position among the hits on the same page.
  final int indexInPage;

  /// Set when the page is shown: where to highlight it.
  List<PageRect>? rects;
}

/// Hits of [key] on one page of text.
List<TextHit> searchPage(String docId, int page, String text, String key) {
  if (key.isEmpty || text.isEmpty) return const [];
  final shown = ShownText.of(text);
  final out = <TextHit>[];
  for (final m in findIn(shown, key)) {
    final (s, e) = shown.original(m.start, m.end);
    out.add(
      TextHit(
        docId: docId,
        page: page,
        start: s,
        end: e,
        snippet: sentenceAround(shown, m, key),
        indexInPage: out.length,
      ),
    );
  }
  return out;
}

/// A card or an AI note that contains the query.
class NoteHit {
  const new({
    required this.docId,
    required this.page,
    required this.kind,
    required this.title,
    required this.field,
    required this.snippet,
    this.card,
    this.note,
  });

  final String docId;
  final int page;

  /// Card colour label (定义 / 证据 …) or 翻译 / 解释.
  final String kind;
  final Snippet title;

  /// Which text the snippet comes from: 原文, 批注, 译文, 解释 …
  final String field;
  final Snippet snippet;
  final MCard? card;
  final AiNote? note;
}

Snippet _whole(String text, String key, {int max = 160}) {
  final shown = ShownText.of(text);
  final ms = findIn(shown, key);
  if (ms.isEmpty) {
    final t = shown.text;
    return Snippet(t.length > max ? '${t.substring(0, max)}…' : t, const []);
  }
  return sentenceAround(shown, ms.first, key, maxBefore: 60, maxAfter: 120);
}

Snippet _marked(String text, String key) {
  final shown = ShownText.of(text);
  return Snippet(shown.text, [
    for (final m in findIn(shown, key)) (m.start, m.end),
  ]);
}

/// Cards (title, excerpt, note) and AI notes (passage, result) with the
/// query, in page order. Highlight-only marks are not cards and are skipped.
List<NoteHit> searchNotes(
  Iterable<MCard> cards,
  Iterable<AiNote> notes,
  String key,
) {
  if (key.isEmpty) return const [];
  bool has(String s) => findIn(ShownText.of(s), key).isNotEmpty;
  final out = <NoteHit>[];
  for (final c in cards) {
    if (c.highlightOnly) continue;
    final inTitle = has(c.title);
    final inText = has(c.text);
    final inNote = c.note.trim().isNotEmpty && has(c.note);
    if (!inTitle && !inText && !inNote) continue;
    final useNote = inNote && !inText;
    out.add(
      NoteHit(
        docId: c.docId,
        page: c.page,
        kind: c.color.label,
        title: _marked(c.title, key),
        field: useNote ? '批注' : '原文',
        snippet: _whole(useNote ? c.note : c.text, key),
        card: c,
      ),
    );
  }
  for (final n in notes) {
    final inSource = has(n.source);
    final inResult = has(n.result);
    if (!inSource && !inResult) continue;
    final label = n.kind == AiNote.translate ? '翻译' : '解释';
    out.add(
      NoteHit(
        docId: n.docId,
        page: n.page,
        kind: label,
        title: _whole(n.source, key, max: 60),
        field: inResult ? (n.kind == AiNote.translate ? '译文' : '解释') : '原文',
        snippet: _whole(inResult ? n.result : n.source, key),
        note: n,
      ),
    );
  }
  out.sort((a, b) => a.page.compareTo(b.page));
  return out;
}

/// Recent searches: newest first, no duplicates, at most [max].
List<String> rememberSearch(List<String> recent, String q, {int max = 8}) {
  final t = q.trim();
  if (t.isEmpty) return recent;
  return [t, ...recent.where((r) => r != t)].take(max).toList();
}
