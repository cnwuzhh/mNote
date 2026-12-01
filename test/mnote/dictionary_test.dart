import 'package:flutter_test/flutter_test.dart';
import 'package:saber/mnote/dict/dict_file.dart';
import 'package:saber/mnote/dict/dictionary.dart';

/// Offline dictionaries (assets/dict, built by scripts/build_dicts.py) and
/// the rules that decide when a selection is a word.
void main() {
  final files = <String, Future<DictFile>>{};
  final dict = Dictionary(
    open: (n) => files[n] ??= DictFile.fromFiles(
      'assets/dict/$n.idx',
      'assets/dict/$n.dat',
    ),
  );

  group('is it a word?', () {
    test('English words and short phrases', () {
      expect(dictQueryFor('decisions,')?.text, 'decisions');
      expect(dictQueryFor('“probe”')?.lang, 'en');
      expect(dictQueryFor('chain of thought')?.text, 'chain of thought');
      expect(
        dictQueryFor('most wrong actions follow correct reading'),
        isNull,
        reason: 'a sentence goes to AI',
      );
      expect(dictQueryFor('27–225 ms'), isNull);
    });

    test('Japanese: kana, or kanji on a Japanese page', () {
      expect(dictQueryFor('食べた')?.lang, 'ja');
      expect(dictQueryFor('「エージェント」')?.text, 'エージェント');
      expect(dictQueryFor('実験', pageText: 'この実験では…'), isNotNull);
      expect(
        dictQueryFor('实验', pageText: '本文的实验表明'),
        isNull,
        reason: 'Chinese text: nothing to translate to Chinese',
      );
      expect(dictQueryFor('これは長い日本語の文章で辞書には載っていません'), isNull);
    });
  });

  group('English → Chinese (ECDICT)', () {
    test('a word with phonetic and senses', () async {
      final r = (await dict.lookupEnglish('probe'))!;
      expect(r.headword, 'probe');
      expect(r.pronunciation, startsWith('/'));
      expect(r.senses.map((s) => s.$2).join(' '), contains('探针'));
      expect(r.senses.first.$1, 'n.');
      expect(r.chinese, isTrue);
      expect(r.source, 'ECDICT');
    });

    test('inflected forms lead to the word', () async {
      final r = (await dict.lookupEnglish('decisions'))!;
      expect(r.headword, 'decision');
      expect(r.formNote, 'decisions 是 decision 的复数');
      final f = (await dict.lookupEnglish('Followed'))!;
      expect(f.headword, 'follow');
      expect(f.formNote, contains('过去'));
    });

    test('unknown words: null (AI translates)', () async {
      expect(await dict.lookupEnglish('xqzzyvord'), isNull);
    });
  });

  group('Japanese → Chinese (JMdict + Wiktionary)', () {
    test('a common word with a Chinese meaning and reading', () async {
      final r = (await dict.lookupJapanese('評価'))!;
      expect(r.headword, '評価');
      expect(r.pronunciation, 'ひょうか');
      expect(r.chinese, isTrue);
      expect(
        r.senses.map((s) => s.$2).join(),
        contains('评价'),
        reason: 'converted to simplified',
      );
    });

    test('conjugated verbs and adjectives', () async {
      final a = (await dict.lookupJapanese('食べた'))!;
      expect((a.headword, a.formNote), ('食べる', '食べた 是 食べる 的过去式'));
      final b = (await dict.lookupJapanese('読んで'))!;
      expect(b.headword, '読む');
      final c = (await dict.lookupJapanese('選びます'))!;
      expect(c.headword, '選ぶ');
      final d = (await dict.lookupJapanese('正しくない'))!;
      expect(d.headword, '正しい');
      final e = (await dict.lookupJapanese('研究した'))!;
      expect(e.headword, anyOf('研究', '研究する'));
      final f = (await dict.lookupJapanese('書いている'))!;
      expect(f.headword, '書く');
    });

    test('katakana loanwords; English meaning when no Chinese one', () async {
      final r = (await dict.lookupJapanese('エージェント'))!;
      expect(r.senses, isNotEmpty);
      if (!r.chinese) expect(r.source, 'JMdict（英文释义）');
      final t = (await dict.lookupJapanese('強化学習'))!;
      expect(
        t.senses.map((s) => s.$2).join(' ').toLowerCase(),
        contains('reinforcement'),
      );
    });

    test('selection API picks the language', () async {
      expect((await dict.lookupSelection('decisions.'))!.lang, 'en');
      expect((await dict.lookupSelection('食べた'))!.lang, 'ja');
      expect(
        await dict.lookupSelection('this is a whole sentence here'),
        isNull,
      );
    });
  });
}
