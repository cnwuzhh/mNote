import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:saber/mnote/net/net.dart';

/// arXiv identifiers: new style 2503.15937 (v5), old style hep-th/9901001.
final _newId = RegExp(r'(\d{4}\.\d{4,5})(v\d+)?');
final _oldId = RegExp(r'([a-z\-]+(?:\.[A-Z]{2})?/\d{7})(v\d+)?');

/// The arXiv id (without version) of a document, judged from where it came
/// from, its file name, or the arXiv stamp on its first page; null if it
/// does not look like an arXiv paper.
String? arxivIdFrom({
  String? sourceUrl,
  String? fileName,
  String? firstPageText,
}) {
  if (sourceUrl != null) {
    final u = Uri.tryParse(sourceUrl);
    if (u != null && (u.host == 'arxiv.org' || u.host.endsWith('.arxiv.org'))) {
      final m = RegExp(r'/(?:abs|pdf)/(.+?)(?:\.pdf)?$').firstMatch(u.path);
      if (m != null) {
        final id = _strip(m.group(1)!);
        if (id != null) return id;
      }
    }
  }
  if (fileName != null) {
    final base = fileName
        .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
        .trim();
    final m = RegExp(
      '^(?:arxiv[_ :-]?)?(${_newId.pattern})\$',
      caseSensitive: false,
    ).firstMatch(base);
    if (m != null) return m.group(2);
  }
  if (firstPageText != null) {
    // The stamp arXiv prints in the margin: "arXiv:2610.18579v1 [cs.AI] 13 Oct 2026"
    final m = RegExp('arXiv:\\s*(${_newId.pattern}|${_oldId.pattern})')
        .firstMatch(firstPageText);
    if (m != null) return _strip(m.group(1)!);
  }
  return null;
}

String? _strip(String s) {
  final n = _newId.matchAsPrefix(s);
  if (n != null && n.end >= s.length - (n.group(2)?.length ?? 0))
    return n.group(1);
  final o = _oldId.matchAsPrefix(s);
  if (o != null) return o.group(1);
  return null;
}

/// Fetches the page text of arXiv's API (replaceable in tests).
Future<String> Function(Uri url) arxivGet = _get;

Future<String> _get(Uri url) async {
  final client = await Net.clientFor(url);
  client.connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader, 'mNote (study app)');
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await utf8.decodeStream(res);
    if (res.statusCode != 200)
      throw HttpException('HTTP ${res.statusCode}', uri: url);
    return body;
  } finally {
    client.close();
  }
}

/// The paper title of arXiv [id], or null (offline, unknown id …).
Future<String?> fetchArxivTitle(String id) async {
  try {
    final xml = await arxivGet(
      Uri.parse(
        'https://export.arxiv.org/api/query?id_list=${Uri.encodeComponent(id)}&max_results=1',
      ),
    );
    return arxivTitleFromAtom(xml);
  } catch (_) {
    return null;
  }
}

/// The first entry's title in an arXiv Atom response.
String? arxivTitleFromAtom(String xml) {
  final entry = RegExp(r'<entry>(.*?)</entry>', dotAll: true).firstMatch(xml);
  if (entry == null) return null;
  final t = RegExp(
    r'<title[^>]*>(.*?)</title>',
    dotAll: true,
  ).firstMatch(entry.group(1)!);
  if (t == null) return null;
  final title = t
      .group(1)!
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
  // The API answers unknown ids with an "Error" entry.
  if (title.isEmpty || title == 'Error') return null;
  return title;
}
