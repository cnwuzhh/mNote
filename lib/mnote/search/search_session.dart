import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:saber/mnote/model/models.dart';
import 'package:saber/mnote/search/text_search.dart';
import 'package:saber/mnote/store/study_store.dart';

/// Page texts of the documents of a set.
abstract class DocTextSource {
  /// Each page's text: (page number, page count, text), in page order.
  Stream<(int, int, String)> pages(StudyDoc doc);

  /// The open document's structured text of [page] (with character
  /// boxes, for highlighting hits), if known.
  PdfPageText? structured(String docId, int page) => null;
}

/// Reads page texts from the PDFs (the open document through the viewer's
/// copy). Texts are kept for the session of the app: searching again, or
/// in another document of the set, does not read the PDF again.
class PdfTextSource extends DocTextSource {
  new(this.store, this.set, {this.openDocId, this.openDocument});

  final StudyStore store;
  final StudySet set;
  final String? openDocId;
  final PdfDocument? Function()? openDocument;

  static final _cache = <String, (DateTime, List<String>)>{};
  final _structured = <int, PdfPageText>{};

  @visibleForTesting
  static void clearCache() => _cache.clear();

  @override
  PdfPageText? structured(String docId, int page) =>
      docId == openDocId ? _structured[page] : null;

  @override
  Stream<(int, int, String)> pages(StudyDoc doc) async* {
    final file = store.docFile(set, doc);
    final key = file.path;
    DateTime? stamp;
    try {
      stamp = file.statSync().modified;
    } on FileSystemException {
      return;
    }
    final isOpen = doc.id == openDocId;
    final cached = _cache[key];
    final fresh = cached != null && cached.$1 == stamp;
    if (fresh && (!isOpen || _structured.length == cached.$2.length)) {
      for (var i = 0; i < cached.$2.length; i++) {
        yield (i + 1, cached.$2.length, cached.$2[i]);
      }
      return;
    }
    PdfDocument? own;
    try {
      final shared = isOpen ? openDocument?.call() : null;
      final pdf = shared ?? (own = await PdfDocument.openFile(file.path));
      final n = pdf.pages.length;
      final texts = <String>[];
      for (var i = 0; i < n; i++) {
        final page = i + 1;
        final String text;
        if (isOpen) {
          final t = _structured[page] ??= await pdf.pages[i].loadStructuredText(
            ensureLoaded: true,
          );
          text = t.fullText;
        } else {
          text = (await pdf.pages[i].loadStructuredText(ensureLoaded: true))
              .fullText;
        }
        texts.add(text);
        yield (page, n, text);
      }
      _cache[key] = (stamp, texts);
    } finally {
      await own?.dispose();
    }
  }
}

enum SearchScope { doc, set }

/// What was found in one document.
class DocResult {
  new(this.doc);

  final StudyDoc doc;
  List<NoteHit> notes = const [];
  final text = <TextHit>[];
  var pagesDone = 0, pageCount = 0;
  var done = false;

  int get count => notes.length + text.length;

  /// e.g. 「49 处 · 卡片 1」; 「…」 while still being searched.
  String get label {
    final parts = [
      if (text.isNotEmpty || notes.isEmpty) '${text.length} 处',
      if (notes.isNotEmpty) '卡片 ${notes.length}',
    ];
    return done ? parts.join(' · ') : '${parts.join(' · ')}…';
  }
}

/// A search over the open document or its set: the query, the results
/// (filled in page by page) and the current hit in the open document.
class SearchSession extends ChangeNotifier {
  new({
    required this.set,
    required this.source,
    this.docId,
    SearchScope scope = SearchScope.doc,
  }) : scope = docId == null ? SearchScope.set : scope;

  final StudySet set;
  final DocTextSource source;

  /// The open document (null on the set page).
  final String? docId;
  SearchScope scope;

  var query = '';
  var _key = '';
  var results = <DocResult>[];
  var searching = false;
  var _gen = 0;

  /// Index of the current hit among [hereText].
  var current = -1;

  /// Called when the current hit changes (to show it on the page).
  void Function(TextHit hit)? onCurrent;

  /// The hit to make current once found (page, start), e.g. after opening
  /// the document from a result in another one.
  (int, int)? want;

  DocResult? get here => results.where((r) => r.doc.id == docId).firstOrNull;
  List<TextHit> get hereText => here?.text ?? const [];
  TextHit? get currentHit =>
      current >= 0 && current < hereText.length ? hereText[current] : null;

  int get total => results.fold(0, (a, r) => a + r.count);
  int get textTotal => results.fold(0, (a, r) => a + r.text.length);
  int get noteTotal => results.fold(0, (a, r) => a + r.notes.length);
  DocResult? resultFor(String id) =>
      results.where((r) => r.doc.id == id).firstOrNull;
  int countFor(String id) =>
      results.where((r) => r.doc.id == id).firstOrNull?.count ?? 0;

  /// Searching: documents done and pages done in the one being read.
  (int, int) get docsProgress =>
      (results.where((r) => r.done).length, results.length);
  DocResult? get reading => results.where((r) => !r.done).firstOrNull;

  bool get hasQuery => _key.isNotEmpty;

  List<StudyDoc> get _docs {
    if (scope == SearchScope.doc && docId != null) {
      return set.docs.where((d) => d.id == docId).toList();
    }
    // The open document first.
    return [
      ...set.docs.where((d) => d.id == docId),
      ...set.docs.where((d) => d.id != docId),
    ];
  }

  void setScope(SearchScope s) {
    if (s == scope || docId == null) return;
    scope = s;
    search(query);
  }

  /// Starts a new search (the previous one stops).
  Future<void> search(String q) async {
    final gen = ++_gen;
    query = q;
    _key = queryKey(q);
    final keep = currentHit;
    // Stay on the same hit when the scope changes.
    final target = want ?? (keep == null ? null : (keep.page, keep.start));
    current = -1;
    results = [for (final d in _docs) DocResult(d)];
    if (_key.isEmpty) {
      searching = false;
      notifyListeners();
      return;
    }
    searching = true;
    for (final r in results) {
      r.notes = searchNotes(
        set.cards.where((c) => c.docId == r.doc.id),
        set.aiNotes.where((n) => n.docId == r.doc.id),
        _key,
      );
    }
    notifyListeners();
    for (final r in results) {
      try {
        await for (final (page, n, text) in source.pages(r.doc)) {
          if (gen != _gen) return;
          r.pageCount = n;
          r.pagesDone = page;
          final hits = searchPage(r.doc.id, page, text, _key);
          r.text.addAll(hits);
          if (r.doc.id == docId && current < 0 && r.text.isNotEmpty) {
            final i = target == null
                ? 0
                : r.text.indexWhere(
                    (h) => h.page == target.$1 && h.start == target.$2,
                  );
            if (i >= 0) {
              current = i;
              want = null;
              onCurrent?.call(r.text[i]);
            }
          }
          notifyListeners();
        }
      } catch (e) {
        debugPrint('search: ${r.doc.title}: $e');
      }
      if (gen != _gen) return;
      r.done = true;
      if (r.doc.id == docId && current < 0 && r.text.isNotEmpty) {
        want = null;
        current = 0;
        onCurrent?.call(r.text[0]);
      }
      notifyListeners();
    }
    if (gen != _gen) return;
    searching = false;
    notifyListeners();
  }

  /// Stops searching and forgets the results.
  void clear() {
    _gen++;
    query = '';
    _key = '';
    results = [];
    current = -1;
    searching = false;
    notifyListeners();
  }

  void select(TextHit hit) {
    final i = hereText.indexOf(hit);
    if (i < 0) return;
    current = i;
    onCurrent?.call(hit);
    notifyListeners();
  }

  void next() => _step(1);
  void previous() => _step(-1);

  void _step(int d) {
    final n = hereText.length;
    if (n == 0) return;
    current = current < 0 ? 0 : (current + d) % n;
    if (current < 0) current += n;
    onCurrent?.call(hereText[current]);
    notifyListeners();
  }

  @override
  void dispose() {
    _gen++;
    super.dispose();
  }
}

/// Where to go in a document opened from a search result.
class SearchJump {
  const new({
    required this.query,
    required this.scope,
    required this.docId,
    required this.page,
    this.start,
    this.cardId,
    this.noteId,
  });

  final String query;
  final SearchScope scope;
  final String docId;
  final int page;

  /// Text hit: start in the page text; card / AI note hit: its id.
  final int? start;
  final String? cardId, noteId;
}

/// The reader a search jump came from: 「返回」 goes back there; a jump into
/// that document again goes back and jumps there.
class SearchOrigin {
  const new({required this.docId, required this.label, required this.jump});

  final String docId;

  /// e.g. 「返回 Reading Right 第 1 页」.
  final String label;
  final void Function(SearchJump j) jump;
}
