import 'package:saber/mnote/dict/dict_file.dart';

/// A dictionary answer shown in the 「译」 panel and saved with the note.
class DictResult {
  new({
    required this.lang,
    required this.headword,
    this.pronunciation,
    this.formNote,
    required this.senses,
    required this.chinese,
    required this.source,
  });

  /// 'en' or 'ja'.
  final String lang;
  final String headword;

  /// Phonetic (English) or reading in kana (Japanese).
  final String? pronunciation;

  /// e.g. 「decisions 是 decision 的复数」, 「食べた 是 食べる 的过去式」.
  final String? formNote;

  /// (part of speech, meaning) lines.
  final List<(String, String)> senses;

  /// Whether [senses] are in Chinese (otherwise English: offer AI).
  final bool chinese;

  /// 「ECDICT」 / 「JMdict · 维基词典」.
  final String source;

  /// Plain text (copy, note, card).
  String get plainText => [
    '$headword${pronunciation == null ? '' : '  $pronunciation'}',
    ?formNote,
    for (final (p, m) in senses)
      if (p.isEmpty) m else '$p $m',
  ].join('\n');

  Map<String, dynamic> toJson() => {
    'lang': lang,
    'w': headword,
    'p': ?pronunciation,
    'f': ?formNote,
    's': [
      for (final (p, m) in senses) [p, m],
    ],
    'zh': chinese,
    'src': source,
  };

  factory fromJson(Map<String, dynamic> j) => DictResult(
    lang: j['lang'] as String,
    headword: j['w'] as String,
    pronunciation: j['p'] as String?,
    formNote: j['f'] as String?,
    senses: [
      for (final s in (j['s'] as List))
        ((s as List)[0] as String, s[1] as String),
    ],
    chinese: j['zh'] as bool? ?? true,
    source: j['src'] as String? ?? '',
  );
}

/// What a selection would be looked up as, if it is a single word.
class DictQuery {
  const new(this.lang, this.text);
  final String lang, text;
}

final _kana = RegExp(r'[\u3040-\u30ff]');
final _kanjiKana = RegExp(r'^[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaffー々〆]+$');
final _latinWords = RegExp(
  r"^[A-Za-z][A-Za-z'’\-]*( [A-Za-z][A-Za-z'’\-]*){0,2}$",
);

/// Decides whether [selection] is a single English / Japanese word (or a
/// short English phrase) for the dictionary. [pageText] tells Japanese
/// kanji-only words from Chinese ones.
DictQuery? dictQueryFor(String selection, {String pageText = ''}) {
  var t = selection.replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(
    RegExp(
      r'''^[\s"'“”‘’()（）\[\]「」『』《》<>,.;:!?，。；：！？、…·*_]+|[\s"'“”‘’()（）\[\]「」『』《》<>,.;:!?，。；：！？、…·*_]+$''',
    ),
    '',
  );
  if (t.isEmpty || t.length > 40) return null;
  if (_latinWords.hasMatch(t)) return DictQuery('en', t);
  if (t.length <= 12 && _kanjiKana.hasMatch(t)) {
    if (_kana.hasMatch(t) || _kana.hasMatch(pageText))
      return DictQuery('ja', t);
  }
  return null;
}

const _enForms = {
  1: '过去式',
  2: '过去分词',
  3: '现在分词',
  4: '第三人称单数',
  5: '复数',
  6: '比较级',
  7: '最高级',
};

/// Looks up English and Japanese words in the bundled dictionaries.
class Dictionary {
  new({Future<DictFile> Function(String name)? open})
    : _open = open ?? DictFile.bundled;

  final Future<DictFile> Function(String name) _open;

  static var instance = Dictionary();

  /// The dictionary answer for [selection], or null (then use AI).
  Future<DictResult?> lookupSelection(
    String selection, {
    String pageText = '',
  }) async {
    final q = dictQueryFor(selection, pageText: pageText);
    if (q == null) return null;
    try {
      return q.lang == 'en'
          ? await lookupEnglish(q.text)
          : await lookupJapanese(q.text);
    } catch (_) {
      return null; // a broken dictionary never blocks translation
    }
  }

  Future<DictResult?> lookupEnglish(String word) async {
    final d = await _open('en_zh');
    final w = word.replaceAll('’', "'").trim();
    final candidates = <String>{
      w.toLowerCase(),
      if (w.toLowerCase().endsWith("'s"))
        w.toLowerCase().substring(0, w.length - 2),
    };
    for (final c in candidates) {
      final hits = await d.lookup(c);
      if (hits.isEmpty) continue;
      // Prefer the word itself over "x is a form of y".
      hits.sort((a, b) => a.form.compareTo(b.form));
      final h = hits.first;
      final r = h.record;
      final head = r['w'] as String;
      String? note;
      if (h.form >= 1 && h.form <= 7) note = '$c 是 $head 的${_enForms[h.form]}';
      if (note == null && r['l'] != null) note = '$head 是 ${r['l']} 的变形';
      final senses = <(String, String)>[];
      for (final line in (r['t'] as List).cast<String>()) {
        final m = RegExp(r'^((?:[a-z]+\.\s*)+|\[[^\]]+\]\s*)(.*)$')
            .firstMatch(line);
        senses.add(
          m == null ? ('', line) : (m.group(1)!.trim(), m.group(2)!.trim()),
        );
      }
      final p = r['p'] as String?;
      return DictResult(
        lang: 'en',
        headword: head,
        pronunciation: p == null || p.isEmpty ? null : '/$p/',
        formNote: note,
        senses: senses,
        chinese: true,
        source: 'ECDICT',
      );
    }
    return null;
  }

  Future<DictResult?> lookupJapanese(String word) async {
    final d = await _open('ja_zh');
    for (final (cand, cls, how) in [
      (word, null, null),
      ...deinflectJapanese(word),
    ]) {
      final hits = await d.lookup(cand);
      final ok = [
        for (final h in hits)
          if (cls == null ||
              ((h.record['v'] as List?)?.cast<String>() ?? const <String>[])
                  .any((v) => v.startsWith(cls)))
            h,
      ];
      if (ok.isEmpty) continue;
      ok.sort((a, b) {
        final c = ((b.record['c'] ?? 0) as int).compareTo(
          (a.record['c'] ?? 0) as int,
        );
        if (c != 0) return c;
        return (b.record['zh'] != null ? 1 : 0).compareTo(
          a.record['zh'] != null ? 1 : 0,
        );
      });
      final r = ok.first.record;
      final kanji = (r['k'] as List).cast<String>();
      final kana = (r['r'] as List).cast<String>();
      final head = kanji.contains(cand)
          ? cand
          : (kanji.isNotEmpty && !kana.contains(cand) ? kanji.first : cand);
      final reading = kana.isEmpty || kana.first == head ? null : kana.first;
      final zh = (r['zh'] as List?)?.cast<String>();
      final senses = <(String, String)>[];
      if (zh != null && zh.isNotEmpty) {
        senses.addAll([for (final g in zh) ('', g)]);
      } else {
        for (final s in (r['en'] as List).cast<Map<String, dynamic>>()) {
          final pos = ((s['pos'] as List?)?.cast<String>() ?? const <String>[])
              .map(jaPosLabel)
              .join('、');
          senses.add((pos, (s['g'] as List).cast<String>().join('; ')));
        }
      }
      return DictResult(
        lang: 'ja',
        headword: head,
        pronunciation: reading,
        formNote: how == null ? null : '$word 是 $head 的$how',
        senses: senses,
        chinese: zh != null && zh.isNotEmpty,
        source: zh != null && zh.isNotEmpty ? 'JMdict · 维基词典' : 'JMdict（英文释义）',
      );
    }
    return null;
  }
}

/// Short Chinese label for a JMdict part-of-speech code.
String jaPosLabel(String code) {
  if (code.startsWith('v5')) return '五段动词';
  if (code.startsWith('v1')) return '一段动词';
  if (code.startsWith('vs')) return 'サ变动词';
  if (code.startsWith('vk')) return 'カ变动词';
  return switch (code) {
    'n' || 'n-adv' || 'n-t' || 'n-suf' || 'n-pref' => '名词',
    'adj-i' || 'adj-ix' => '形容词',
    'adj-na' => '形容动词',
    'adj-no' => '名词（の形容）',
    'adj-pn' => '连体词',
    'adv' || 'adv-to' => '副词',
    'exp' => '惯用语',
    'prt' => '助词',
    'ctr' => '量词',
    'pn' => '代词',
    'suf' => '后缀',
    'pref' => '前缀',
    'int' => '感叹词',
    'conj' => '连词',
    'aux' || 'aux-v' || 'aux-adj' => '助动词',
    _ => code,
  };
}

/// Dictionary-form candidates for a conjugated Japanese word:
/// (candidate, required word class prefix, what the form was).
List<(String, String, String)> deinflectJapanese(String w) {
  final out = <(String, String, String)>[];
  void add(String base, String cls, String how) {
    if (base.isNotEmpty &&
        base != w &&
        !out.any((o) => o.$1 == base && o.$2 == cls))
      out.add((base, cls, how));
  }

  // Strip auxiliaries that follow the te-form or masu-stem first.
  final variants = <(String, String?)>[(w, null)];
  for (final (aux, how) in const [
    ('ている', '进行体'),
    ('ていた', '进行体过去式'),
    ('ています', '进行体'),
    ('ていました', '进行体过去式'),
    ('てる', '进行体'),
    ('でいる', '进行体'),
    ('でいた', '进行体过去式'),
    ('ている。', '进行体'),
  ]) {
    if (w.endsWith(aux) && w.length > aux.length)
      variants.add((
        '${w.substring(0, w.length - aux.length)}${aux.startsWith('で') ? 'で' : 'て'}',
        how,
      ));
  }

  const uRow = {
    'か': 'く',
    'が': 'ぐ',
    'さ': 'す',
    'た': 'つ',
    'な': 'ぬ',
    'ば': 'ぶ',
    'ま': 'む',
    'ら': 'る',
    'わ': 'う',
  };
  const iRow = {
    'き': 'く',
    'ぎ': 'ぐ',
    'し': 'す',
    'ち': 'つ',
    'に': 'ぬ',
    'び': 'ぶ',
    'み': 'む',
    'り': 'る',
    'い': 'う',
  };
  const eRow = {
    'け': 'く',
    'げ': 'ぐ',
    'せ': 'す',
    'て': 'つ',
    'ね': 'ぬ',
    'べ': 'ぶ',
    'め': 'む',
    'れ': 'る',
    'え': 'う',
  };
  const oRow = {
    'こ': 'く',
    'ご': 'ぐ',
    'そ': 'す',
    'と': 'つ',
    'の': 'ぬ',
    'ぼ': 'ぶ',
    'も': 'む',
    'ろ': 'る',
    'お': 'う',
  };

  for (final (v, aux) in variants) {
    String how(String h) => aux ?? h;
    String stem(int n) => v.substring(0, v.length - n);
    bool ends(String s) => v.endsWith(s) && v.length > s.length;

    // する / 来る
    for (final (suf, h) in const [
      ('した', '过去式'),
      ('して', 'て形'),
      ('しない', '否定形'),
      ('します', '礼貌形'),
      ('しました', '礼貌过去式'),
      ('される', '被动形'),
      ('させる', '使役形'),
      ('しよう', '意志形'),
      ('できる', '可能形'),
    ]) {
      if (ends(suf)) {
        add('${stem(suf.length)}する', 'vs', how(h));
        add(stem(suf.length), 'vs', how(h)); // 研究した → 研究 (noun + する)
      }
    }
    for (final (suf, h) in const [
      ('きた', '过去式'),
      ('きて', 'て形'),
      ('こない', '否定形'),
      ('きます', '礼貌形'),
      ('来た', '过去式'),
      ('来て', 'て形'),
    ]) {
      if (v == suf || v.endsWith(suf))
        add(
          v.endsWith('来た') || v.endsWith('来て')
              ? '${stem(2)}来る'
              : '${stem(suf.length)}くる',
          'vk',
          how(h),
        );
    }

    // ichidan (食べる)
    for (final (suf, h) in const [
      ('なかった', '否定过去式'),
      ('ない', '否定形'),
      ('ました', '礼貌过去式'),
      ('ません', '礼貌否定形'),
      ('ます', '礼貌形'),
      ('たい', '愿望形'),
      ('られる', '被动 / 可能形'),
      ('させる', '使役形'),
      ('よう', '意志形'),
      ('れば', '假定形'),
      ('た', '过去式'),
      ('て', 'て形'),
      ('ろ', '命令形'),
    ]) {
      if (ends(suf)) add('${stem(suf.length)}る', 'v1', how(h));
    }

    // godan past / te-form (書いた, 読んで, 言った …)
    for (final (suf, bases, h) in const [
      ('いた', ['く'], '过去式'),
      ('いて', ['く'], 'て形'),
      ('いだ', ['ぐ'], '过去式'),
      ('いで', ['ぐ'], 'て形'),
      ('した', ['す'], '过去式'),
      ('して', ['す'], 'て形'),
      ('った', ['う', 'つ', 'る'], '过去式'),
      ('って', ['う', 'つ', 'る'], 'て形'),
      ('んだ', ['む', 'ぶ', 'ぬ'], '过去式'),
      ('んで', ['む', 'ぶ', 'ぬ'], 'て形'),
    ]) {
      if (ends(suf)) {
        for (final b in bases) {
          add('${stem(suf.length)}$b', 'v5', how(h));
        }
      }
    }
    if (ends('行った') || ends('行って'))
      add('${v.substring(0, v.lastIndexOf('行'))}行く', 'v5', how('过去式'));

    // godan with a-row / i-row / e-row / o-row stems
    for (final (suf, row, h) in [
      ('なかった', uRow, '否定过去式'),
      ('ない', uRow, '否定形'),
      ('れる', uRow, '被动形'),
      ('せる', uRow, '使役形'),
      ('ました', iRow, '礼貌过去式'),
      ('ません', iRow, '礼貌否定形'),
      ('ます', iRow, '礼貌形'),
      ('たい', iRow, '愿望形'),
      ('る', eRow, '可能形'),
      ('ば', eRow, '假定形'),
      ('う', oRow, '意志形'),
    ]) {
      if (!ends(suf)) continue;
      final s = stem(suf.length);
      final last = s.substring(s.length - 1);
      final u = row[last];
      if (u != null) add('${s.substring(0, s.length - 1)}$u', 'v5', how(h));
    }

    // i-adjectives (正しい)
    for (final (suf, h) in const [
      ('かった', '过去式'),
      ('くない', '否定形'),
      ('くなかった', '否定过去式'),
      ('くて', 'て形'),
      ('ければ', '假定形'),
      ('く', '副词形'),
      ('さ', '名词形'),
    ]) {
      if (ends(suf)) add('${stem(suf.length)}い', 'adj-i', how(h));
    }
  }
  return out;
}
