import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:saber/mnote/net/windows_proxy.dart';

/// How mNote reaches the internet (设置 → 网络代理).
enum ProxyMode {
  /// Follow the system: Windows proxy / PAC, Android Wi-Fi proxy, or the
  /// HTTP(S)_PROXY environment variables.
  system,

  /// A proxy typed in by the user (host:port).
  manual,

  /// Always connect directly.
  none,
}

/// One place that decides, per URL, whether to connect directly or through a
/// proxy. Every HTTP client in mNote (AI, URL import, Nextcloud, update
/// check) uses it, so they all behave the same.
abstract final class Net {
  /// Current mode and manual proxy; wired to the settings by the app.
  static ProxyMode Function() mode = () => ProxyMode.system;
  static String Function() manualProxy = () => '';

  /// Asks the operating system for the proxy of a URL ("DIRECT" or a Dart
  /// proxy string). Replaced in tests.
  static Future<String?> Function(Uri url) systemResolver = _platformResolver;

  /// Environment used for the HTTP(S)_PROXY fallback (tests replace it).
  static Map<String, String> Function() environment = () =>
      Platform.environment;

  static const cacheFor = Duration(minutes: 10);
  static final _cache = <String, (String, DateTime)>{};
  static final _pending = <String, Future<String>>{};

  static String _key(Uri u) => '${u.scheme}://${u.host}:${u.port}';

  /// Forget cached system answers (settings changed, network changed).
  static void reset() {
    _cache.clear();
    _pending.clear();
  }

  /// Dart `findProxy` answer for [url], synchronously. In system mode an
  /// unknown site uses the environment until [ready] has asked the OS.
  static String findProxy(Uri url) {
    switch (mode()) {
      case ProxyMode.none:
        return 'DIRECT';
      case ProxyMode.manual:
        final m = manualProxy().trim();
        return checkManual(m) == null ? 'PROXY $m' : 'DIRECT';
      case ProxyMode.system:
        final c = _cache[_key(url)];
        if (c != null && DateTime.now().difference(c.$2) < cacheFor)
          return c.$1;
        unawaited(ready(url));
        return _fromEnvironment(url);
    }
  }

  /// Makes sure the system's answer for [url] is known (asks the OS at most
  /// once per site and [cacheFor]). Never throws; gives up after [timeout].
  static Future<void> ready(
    Uri url, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (mode() != ProxyMode.system) return;
    final k = _key(url);
    final c = _cache[k];
    if (c != null && DateTime.now().difference(c.$2) < cacheFor) return;
    final f = _pending[k] ??= () async {
      String answer;
      try {
        answer =
            await systemResolver(url).timeout(timeout) ?? _fromEnvironment(url);
      } catch (e) {
        debugPrint('Net: system proxy lookup failed for $k: $e');
        answer = _fromEnvironment(url);
      }
      _cache[k] = (answer, DateTime.now());
      _pending.remove(k);
      return answer;
    }();
    await f;
  }

  static String _fromEnvironment(Uri url) {
    final env = environment();
    final hasProxy = env.keys.any(
      (k) => const {
        'http_proxy',
        'https_proxy',
        'all_proxy',
      }.contains(k.toLowerCase()),
    );
    if (!hasProxy) return 'DIRECT';
    return HttpClient.findProxyFromEnvironment(url, environment: env);
  }

  /// An HttpClient that asks [findProxy] for every connection.
  static HttpClient client() => HttpClient()..findProxy = findProxy;

  /// [client] after the system's answer for [url] is known.
  static Future<HttpClient> clientFor(Uri url) async {
    await ready(url);
    return client();
  }

  /// Why a manual proxy is not usable, or null. Accepts host:port
  /// (optionally with http://).
  static String? checkManual(String s) {
    var v = s.trim();
    if (v.isEmpty) return '请填写代理地址，例如 proxy.example.com:8080';
    v = v
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
    final m = RegExp(r'^([A-Za-z0-9.\-]+|\[[0-9a-fA-F:]+\]):(\d{1,5})$')
        .firstMatch(v);
    if (m == null) return '格式是「地址:端口」，例如 proxy.example.com:8080';
    final port = int.parse(m.group(2)!);
    if (port < 1 || port > 65535) return '端口应在 1–65535 之间';
    return null;
  }

  /// The manual proxy in the form Dart expects (no scheme, no slash).
  static String normalizeManual(String s) => s
      .trim()
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceAll(RegExp(r'/+$'), '');

  /// User-facing description of how [url] is reached right now.
  static Future<String> describe(Uri url) async {
    await ready(url);
    final p = findProxy(url);
    final first = p.split(';').first.trim();
    final via = first.startsWith('PROXY ')
        ? '经代理 ${first.substring(6)}'
        : '直接连接';
    return switch (mode()) {
      ProxyMode.none => '直接连接（不使用代理）',
      ProxyMode.manual => via,
      ProxyMode.system => '$via（跟随系统设置）',
    };
  }

  /// Extra advice for a connection error that a proxy setting may fix; ''
  /// for other errors.
  static String hint(Object error) {
    final s = error.toString();
    final network =
        error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        RegExp(
          r'timed out|Connection (refused|reset|closed)|Failed host lookup|Network is unreachable|信号灯超时|errno = (110|111|113|121|10060|10061)',
          caseSensitive: false,
        ).hasMatch(s);
    if (!network) return '';
    return mode() == ProxyMode.manual
        ? '请检查代理地址是否正确（设置 → 网络代理）。'
        : '如果你在公司网络，可能需要设置代理（设置 → 网络代理）。';
  }

  /// "message" + hint, for error texts.
  static String withHint(String message, Object error) {
    final h = hint(error);
    return h.isEmpty ? message : '$message\n$h';
  }
}

const _channel = MethodChannel('mnote/net');

/// Proxy for [url] from the operating system, as a Dart proxy string.
Future<String?> _platformResolver(Uri url) async {
  if (Platform.isWindows) return windowsProxyFor(url);
  if (Platform.isAndroid) {
    final r = await _channel.invokeMethod<String>('proxyFor', url.toString());
    return r;
  }
  return null; // others: environment variables
}

/// Turns a WinHTTP / system proxy list ("host:port", "http=h:p;https=h:p",
/// several separated by ';' or spaces) into a Dart proxy string for [url].
String proxyListToDart(String list, Uri url) {
  final entries = list
      .split(RegExp(r'[;\s]+'))
      .where((e) => e.trim().isNotEmpty)
      .toList();
  final chosen = <String>[];
  for (final e in entries) {
    final i = e.indexOf('=');
    if (i < 0) {
      chosen.add(e);
    } else if (e.substring(0, i).toLowerCase() == url.scheme.toLowerCase()) {
      chosen.add(e.substring(i + 1));
    }
  }
  if (chosen.isEmpty) {
    // Only other schemes listed (e.g. only http=): use them for https too.
    for (final e in entries) {
      final i = e.indexOf('=');
      if (i > 0 && e.substring(0, i).toLowerCase() == 'http')
        chosen.add(e.substring(i + 1));
    }
  }
  final clean = chosen
      .map(
        (p) => p.replaceFirst(RegExp(r'^https?://', caseSensitive: false), ''),
      )
      .where((p) => p.contains(':'))
      .toList();
  if (clean.isEmpty) return 'DIRECT';
  return [for (final p in clean) 'PROXY $p'].join('; ');
}

/// Whether [host] matches a Windows proxy bypass list (`<local>;*.corp.com`).
bool bypassMatches(String bypassList, String host) {
  final h = host.toLowerCase();
  for (final raw in bypassList.split(RegExp(r'[;\s]+'))) {
    final b = raw.trim().toLowerCase();
    if (b.isEmpty) continue;
    if (b == '<local>') {
      if (!h.contains('.')) return true;
      continue;
    }
    final pattern = RegExp('^${RegExp.escape(b).replaceAll(r'\*', '.*')}\$');
    if (pattern.hasMatch(h)) return true;
  }
  return false;
}
