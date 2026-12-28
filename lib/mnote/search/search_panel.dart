import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/search/search_session.dart';
import 'package:saber/mnote/search/text_search.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

/// Search side panel (design search-v1, direction 1): query, 本文 / 本学习集,
/// current hit with previous / next, and the results — cards and notes
/// first, then the text by page (or by document for the set).
class SearchPanel extends StatefulWidget {
  const new({
    super.key,
    required this.session,
    required this.onText,
    required this.onNote,
    required this.onClose,
    this.autofocus = true,
  });

  final SearchSession session;
  final void Function(TextHit hit) onText;
  final void Function(NoteHit hit) onNote;
  final VoidCallback onClose;
  final bool autofocus;

  /// Typing waits this long before searching.
  static var debounce = const Duration(milliseconds: 300);

  @override
  State<SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<SearchPanel> {
  late final field = TextEditingController(text: widget.session.query);
  Timer? _debounce;
  final _expanded = <String>{};

  SearchSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.addListener(_changed);
    stows.mnoteRecentSearches.addListener(_changed);
  }

  @override
  void didUpdateWidget(SearchPanel old) {
    super.didUpdateWidget(old);
    if (old.session != s) {
      old.session.removeListener(_changed);
      s.addListener(_changed);
    }
    if (field.text != s.query) field.text = s.query;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    s.removeListener(_changed);
    stows.mnoteRecentSearches.removeListener(_changed);
    field.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _typed(String q) {
    _debounce?.cancel();
    _debounce = Timer(SearchPanel.debounce, () => s.search(q));
  }

  void _run(String q) {
    _debounce?.cancel();
    field.text = q;
    _remember(q);
    s.search(q);
  }

  void _remember(String q) => stows.mnoteRecentSearches.value = rememberSearch(
    stows.mnoteRecentSearches.value,
    q,
  );

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    return Material(
      key: const ValueKey('search-panel'),
      color: p.paper,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: p.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(p),
            if (s.docId != null && s.set.docs.length > 1) _scope(p),
            if (s.hasQuery) _status(p),
            if (s.searching) _progress(p),
            Divider(height: 1, color: p.line),
            Expanded(child: _body(p)),
          ],
        ),
      ),
    );
  }

  Widget _header(MnotePalette p) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('search-field'),
            controller: field,
            autofocus: widget.autofocus && s.query.isEmpty,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 16, color: p.ink),
            decoration: InputDecoration(
              isDense: true,
              hintText: s.docId == null ? '搜索本学习集' : '搜索正文、卡片和批注',
              hintStyle: TextStyle(color: p.ink3),
              prefixIcon: Icon(Icons.search, color: p.ink3, size: 20),
              suffixIcon: field.text.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey('search-clear'),
                      tooltip: '清除',
                      icon: Icon(Icons.close, size: 18, color: p.ink3),
                      onPressed: () {
                        field.clear();
                        s.search('');
                      },
                    ),
              filled: true,
              fillColor: p.card,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: p.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: p.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: p.accent, width: 1.5),
              ),
            ),
            onChanged: (q) {
              setState(() {});
              _typed(q);
            },
            onSubmitted: _run,
          ),
        ),
        IconButton(
          key: const ValueKey('search-close'),
          tooltip: '关闭搜索',
          icon: Icon(Icons.keyboard_tab, color: p.ink2),
          onPressed: widget.onClose,
        ),
      ],
    ),
  );

  Widget _scope(MnotePalette p) {
    Widget seg(SearchScope v, String label, String key) {
      final on = s.scope == v;
      return Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: on ? p.card : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: on
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey(key),
              borderRadius: BorderRadius.circular(9),
              onTap: () => s.setScope(v),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: on ? p.ink : p.ink2,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.board,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            seg(SearchScope.doc, '本文', 'search-scope-doc'),
            seg(
              SearchScope.set,
              '本学习集（${s.set.docs.length} 篇）',
              'search-scope-set',
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(MnotePalette p) {
    final hits = s.hereText;
    final cur = s.currentHit;
    final String main;
    String sub = '';
    if (s.docId == null) {
      main = '共 ${s.textTotal} 处';
      sub = s.noteTotal == 0 ? '' : '，卡片与批注 ${s.noteTotal} 条';
    } else if (hits.isEmpty) {
      main = s.searching ? '正在找…' : '本文正文 0 处';
      sub = s.scope == SearchScope.set && !s.searching
          ? '\n本学习集其他文档共 ${s.textTotal} 处'
          : '';
    } else {
      main = '第 ${s.current + 1} / ${hits.length} 处';
      if (cur != null) {
        final onPage = hits.where((h) => h.page == cur.page).length;
        sub = '\n第 ${cur.page} 页，本页第 ${cur.indexInPage + 1} / $onPage 处';
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: main,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  TextSpan(
                    text: sub,
                    style: TextStyle(fontSize: 13, color: p.ink2, height: 1.5),
                  ),
                ],
              ),
              key: const ValueKey('search-count'),
              maxLines: 2,
            ),
          ),
          if (s.docId != null) ...[
            _stepButton(
              p,
              Icons.keyboard_arrow_up,
              '上一处',
              'search-prev',
              hits.isEmpty ? null : s.previous,
            ),
            const SizedBox(width: 6),
            _stepButton(
              p,
              Icons.keyboard_arrow_down,
              '下一处',
              'search-next',
              hits.isEmpty ? null : s.next,
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepButton(
    MnotePalette p,
    IconData icon,
    String tip,
    String key,
    VoidCallback? onTap,
  ) => SizedBox(
    width: 48,
    height: 44,
    child: OutlinedButton(
      key: ValueKey(key),
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        side: BorderSide(color: p.line),
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Tooltip(
        message: tip,
        child: Icon(icon, color: onTap == null ? p.ink3 : p.ink),
      ),
    ),
  );

  Widget _progress(MnotePalette p) {
    final r = s.reading;
    String text;
    double? value;
    if (r == null || r.pageCount == 0) {
      final (done, all) = s.docsProgress;
      text = all > 1 ? '正在搜索 ${done + 1} / $all 篇…' : '正在读取文字…';
      value = all > 1 ? done / all : null;
    } else if (s.results.length == 1) {
      text = '正在搜索 第 ${r.pagesDone} / ${r.pageCount} 页';
      value = r.pagesDone / r.pageCount;
    } else {
      final (done, all) = s.docsProgress;
      text = '正在搜索 ${done + 1} / $all 篇：第 ${r.pagesDone} / ${r.pageCount} 页';
      value = (done + r.pagesDone / r.pageCount) / all;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 3,
              color: p.accent,
              backgroundColor: p.line,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            key: const ValueKey('search-progress'),
            style: TextStyle(fontSize: 12, color: p.ink3),
          ),
        ],
      ),
    );
  }

  Widget _body(MnotePalette p) {
    if (!s.hasQuery) return _recent(p);
    final items = <Widget>[];
    if (s.total == 0 && !s.searching) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
        children: [
          Text(
            '没有找到「${s.query.trim()}」',
            key: const ValueKey('search-empty'),
            style: TextStyle(fontSize: 16, color: p.ink),
          ),
          const SizedBox(height: 8),
          Text(
            s.scope == SearchScope.doc
                ? '本文的正文、卡片和批注里都没有。'
                : '本学习集 ${s.set.docs.length} 篇文档的正文、卡片和批注里都没有。',
            style: TextStyle(fontSize: 14, color: p.ink2),
          ),
          if (s.scope == SearchScope.doc && s.set.docs.length > 1) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const ValueKey('search-try-set'),
                onPressed: () => s.setScope(SearchScope.set),
                child: const Text('在本学习集里搜索'),
              ),
            ),
          ],
        ],
      );
    }
    if (s.scope == SearchScope.doc && s.docId != null) {
      final r = s.here;
      if (r != null) _docItems(p, r, items, all: true);
    } else {
      for (final r in s.results) {
        if (r.count == 0) continue;
        items.add(_docHeader(p, r));
        _docItems(p, r, items, all: _expanded.contains(r.doc.id));
      }
      final none = s.results.where((r) => r.done && r.count == 0).length;
      if (none > 0 && !s.searching) {
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Text(
              '另外 $none 篇没有找到',
              style: TextStyle(fontSize: 13, color: p.ink3),
            ),
          ),
        );
      }
    }
    return ListView(
      key: const ValueKey('search-results'),
      padding: const EdgeInsets.only(bottom: 24),
      children: items,
    );
  }

  void _docItems(
    MnotePalette p,
    DocResult r,
    List<Widget> items, {
    required bool all,
  }) {
    final single = s.scope == SearchScope.doc;
    if (r.notes.isNotEmpty) {
      if (single) items.add(_section(p, '卡片与批注', '${r.notes.length} 条'));
      for (final n in r.notes) {
        items.add(_noteTile(p, n));
      }
    }
    if (r.text.isNotEmpty) {
      if (single) items.add(_section(p, '正文', '${r.text.length} 处，按页'));
      final shown = all ? r.text : r.text.take(3).toList();
      int? lastPage;
      for (final h in shown) {
        if (h.page != lastPage) {
          lastPage = h.page;
          final n = r.text.where((x) => x.page == h.page).length;
          items.add(_pageHeader(p, h.page, n));
        }
        items.add(_hitTile(p, h));
      }
      if (!all && r.text.length > shown.length) {
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: ValueKey('search-more-${r.doc.id}'),
                onPressed: () => setState(() => _expanded.add(r.doc.id)),
                child: Text('展开其余 ${r.text.length - shown.length} 处'),
              ),
            ),
          ),
        );
      }
    }
  }

  Widget _section(MnotePalette p, String title, String count) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.ink2,
            ),
          ),
          TextSpan(
            text: '　$count',
            style: TextStyle(fontSize: 13, color: p.ink3),
          ),
        ],
      ),
    ),
  );

  Widget _docHeader(MnotePalette p, DocResult r) {
    final here = r.doc.id == s.docId;
    return Padding(
      key: ValueKey('search-doc-${r.doc.id}'),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: here ? p.accent : p.line),
        ),
        child: Row(
          children: [
            Icon(Icons.description_outlined, size: 20, color: p.ink2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                r.doc.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
            ),
            if (here)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '当前',
                  style: TextStyle(fontSize: 12, color: p.accent),
                ),
              ),
            const SizedBox(width: 8),
            Text(
              r.label,
              key: ValueKey('search-doc-count-${r.doc.id}'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: p.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pageHeader(MnotePalette p, int page, int n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    child: Row(
      children: [
        Text(
          '第 $page 页',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.accent,
          ),
        ),
        Text('　$n 处', style: TextStyle(fontSize: 13, color: p.ink3)),
        const SizedBox(width: 10),
        Expanded(child: Divider(height: 1, color: p.line)),
      ],
    ),
  );

  Widget _hitTile(MnotePalette p, TextHit h) {
    final current = s.currentHit == h;
    return Material(
      color: current ? p.accent.withValues(alpha: 0.10) : Colors.transparent,
      child: InkWell(
        key: ValueKey('search-hit-${h.docId}-${h.page}-${h.start}'),
        onTap: () {
          _remember(s.query);
          widget.onText(h);
        },
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: current ? p.accent : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(13, 9, 16, 9),
          child: _marked(p, h.snippet, size: 14.5, color: p.ink),
        ),
      ),
    );
  }

  Widget _noteTile(MnotePalette p, NoteHit n) {
    final dot = n.card?.color.ink(dark: p.dark) ?? p.accent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 3, 10, 3),
      child: Material(
        color: p.card,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('search-note-${n.card?.id ?? n.note!.id}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            _remember(s.query);
            widget.onNote(n);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(n.kind, style: TextStyle(fontSize: 12, color: p.ink2)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _marked(
                        p,
                        n.title,
                        size: 15,
                        color: p.ink,
                        weight: FontWeight.w600,
                        maxLines: 1,
                      ),
                    ),
                    Text(
                      '第 ${n.page} 页',
                      style: TextStyle(fontSize: 12, color: p.accent),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: p.line),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            n.field,
                            style: TextStyle(fontSize: 12, color: p.ink3),
                          ),
                        ),
                      ),
                      ..._spans(p, n.snippet, 13.5, p.ink2, FontWeight.w400),
                    ],
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _marked(
    MnotePalette p,
    Snippet sn, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    int? maxLines,
  }) => Text.rich(
    TextSpan(children: _spans(p, sn, size, color, weight)),
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
  );

  List<InlineSpan> _spans(
    MnotePalette p,
    Snippet sn,
    double size,
    Color color,
    FontWeight weight,
  ) {
    final base = TextStyle(
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: 1.45,
    );
    final mark = base.copyWith(
      fontWeight: FontWeight.w700,
      color: p.ink,
      backgroundColor: searchMarkColor(dark: p.dark),
    );
    final out = <InlineSpan>[];
    var at = 0;
    for (final (a, b) in sn.marks) {
      if (a < at || b > sn.text.length) continue;
      if (a > at)
        out.add(TextSpan(text: sn.text.substring(at, a), style: base));
      out.add(TextSpan(text: sn.text.substring(a, b), style: mark));
      at = b;
    }
    if (at < sn.text.length) {
      out.add(TextSpan(text: sn.text.substring(at), style: base));
    }
    return out;
  }

  Widget _recent(MnotePalette p) {
    final recent = stows.mnoteRecentSearches.value;
    return ListView(
      key: const ValueKey('search-recent'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 24, 18, 0),
            child: Text(
              s.docId == null
                  ? '在本学习集所有文档的正文、卡片和批注里搜索。'
                  : '在正文、卡片和批注里搜索；切到「本学习集」可以同时搜其他文档。',
              style: TextStyle(fontSize: 14, color: p.ink2, height: 1.5),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '最近搜索',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.ink2,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('search-recent-clear'),
                  onPressed: () => stows.mnoteRecentSearches.value = [],
                  child: const Text('清空'),
                ),
              ],
            ),
          ),
          for (final (i, q) in recent.indexed)
            InkWell(
              key: ValueKey('search-recent-$i'),
              onTap: () => _run(q),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                child: Row(
                  children: [
                    Icon(Icons.history, size: 18, color: p.ink3),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        q,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: p.ink),
                      ),
                    ),
                    IconButton(
                      key: ValueKey('search-recent-del-$i'),
                      tooltip: '删除',
                      icon: Icon(Icons.close, size: 18, color: p.ink3),
                      onPressed: () => stows.mnoteRecentSearches.value = [
                        for (final r in recent)
                          if (r != q) r,
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Background of a found word, in the results and on the page.
Color searchMarkColor({bool dark = false}) =>
    dark ? const Color(0x99A8732A) : const Color(0xFFF6D59C);

/// On the page: all hits, and the current one.
Color searchHitFill({bool dark = false, bool current = false}) => current
    ? (dark ? const Color(0xB3D9822B) : const Color(0x99F08A2C))
    : (dark ? const Color(0x66B9852F) : const Color(0x66F2B544));
