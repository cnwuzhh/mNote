import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/ai/ai_client.dart';
import 'package:saber/mnote/ai/ai_config.dart';
import 'package:saber/mnote/ai/ai_prompts.dart';
import 'package:saber/mnote/net/net.dart';
import 'package:saber/mnote/net/network_settings.dart';

/// BUG-WIN-HTTP-01: on Windows, mNote did not use the system proxy / PAC,
/// so on a company network every request timed out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FlavorConfig.setup(shouldCheckForUpdatesByDefault: false));
  setUp(() {
    Net.reset();
    Net.mode = () => ProxyMode.system;
    Net.manualProxy = () => '';
    Net.environment = () => const {};
  });
  tearDown(() {
    Net.reset();
    Net.mode = () => ProxyMode.system;
    Net.systemResolver = (_) async => null;
    Net.environment = () => Platform.environment;
  });

  final api = Uri.parse('https://tokenhub.tencentmaas.com/v1/chat/completions');

  group('which proxy', () {
    test('不使用代理 and 手动', () {
      Net.mode = () => ProxyMode.none;
      expect(Net.findProxy(api), 'DIRECT');
      Net.mode = () => ProxyMode.manual;
      Net.manualProxy = () => 'proxy-dmz.example.com:912';
      expect(Net.findProxy(api), 'PROXY proxy-dmz.example.com:912');
      Net.manualProxy = () => 'not a proxy';
      expect(
        Net.findProxy(api),
        'DIRECT',
        reason: 'an invalid manual proxy is not used',
      );
    });

    test('manual addresses are checked and normalized', () {
      expect(Net.checkManual('proxy.example.com:8080'), isNull);
      expect(Net.checkManual('http://10.0.0.1:3128/'), isNull);
      expect(Net.normalizeManual(' http://10.0.0.1:3128/ '), '10.0.0.1:3128');
      expect(Net.checkManual(''), startsWith('请填写'));
      expect(Net.checkManual('proxy.example.com'), contains('地址:端口'));
      expect(Net.checkManual('proxy.example.com:99999'), contains('1–65535'));
    });

    test(
      '跟随系统: asks the system once per site, then uses the cached answer',
      () async {
        var calls = 0;
        Net.systemResolver = (u) async {
          calls++;
          return 'PROXY proxy-dmz.example.com:912; DIRECT';
        };
        expect(
          Net.findProxy(api),
          'DIRECT',
          reason: 'unknown yet: environment (none) until ready',
        );
        await Net.ready(api);
        expect(Net.findProxy(api), 'PROXY proxy-dmz.example.com:912; DIRECT');
        await Net.ready(api);
        await Net.ready(Uri.parse('https://tokenhub.tencentmaas.com/other'));
        expect(calls, 1, reason: 'same site: cached');
        Net.reset();
        await Net.ready(api);
        expect(calls, 2);
      },
    );

    test(
      '跟随系统: a failing or slow system lookup falls back to the environment',
      () async {
        Net.environment = () => const {
          'https_proxy': 'http://envproxy.example.com:3128',
        };
        Net.systemResolver = (_) async => throw StateError('no WinHTTP');
        await Net.ready(api);
        expect(Net.findProxy(api), 'PROXY envproxy.example.com:3128');
        Net.reset();
        Net.systemResolver = (_) =>
            Completer<String?>().future; // never answers
        await Net.ready(api, timeout: const Duration(milliseconds: 50));
        expect(Net.findProxy(api), 'PROXY envproxy.example.com:3128');
        Net.reset();
        Net.environment = () => const {};
        Net.systemResolver = (_) async => null; // the system has no proxy
        await Net.ready(api);
        expect(Net.findProxy(api), 'DIRECT');
      },
    );

    test('Windows proxy lists', () {
      final https = Uri.parse('https://a.example.com/'),
          http = Uri.parse('http://a.example.com/');
      expect(
        proxyListToDart('proxy-dmz.intel.com:912', https),
        'PROXY proxy-dmz.intel.com:912',
      );
      expect(proxyListToDart('http=h1:80;https=h2:443', https), 'PROXY h2:443');
      expect(proxyListToDart('http=h1:80;https=h2:443', http), 'PROXY h1:80');
      expect(
        proxyListToDart('http=h1:80', https),
        'PROXY h1:80',
        reason: 'only http= given: used for https too',
      );
      expect(
        proxyListToDart('p1:8080; p2:8080', https),
        'PROXY p1:8080; PROXY p2:8080',
      );
      expect(proxyListToDart('', https), 'DIRECT');
      expect(bypassMatches('<local>;*.intel.com', 'intranet'), isTrue);
      expect(bypassMatches('<local>;*.intel.com', 'wiki.intel.com'), isTrue);
      expect(
        bypassMatches('<local>;*.intel.com', 'tokenhub.tencentmaas.com'),
        isFalse,
      );
    });

    test('connection errors suggest the proxy setting; other errors do not', () {
      const msg =
          'HTTP connection timed out after 0:00:15.000000, host: tokenhub.tencentmaas.com, port: 443';
      expect(Net.hint(const SocketException(msg)), contains('设置 → 网络代理'));
      expect(Net.hint(TimeoutException('x')), contains('公司网络'));
      expect(Net.hint(const FormatException('bad json')), '');
      Net.mode = () => ProxyMode.manual;
      expect(Net.hint(const SocketException(msg)), contains('检查代理地址'));
      expect(
        Net.withHint('无法连接 x', const SocketException(msg)),
        allOf(startsWith('无法连接 x\n'), contains('网络代理')),
      );
    });
  });

  group('requests really go through the proxy', () {
    late HttpServer ai, proxy;
    late List<String> viaProxy;

    setUp(() async {
      // flutter_test answers every request with 400; these need real HTTP.
      HttpOverrides.global = null;
      viaProxy = [];
      ai = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      ai.listen((req) async {
        await utf8.decodeStream(req);
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        req.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': '读对了'},
              },
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await req.response.close();
      });
      // A tiny forwarding HTTP proxy (absolute-URI requests).
      proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      proxy.listen((req) async {
        viaProxy.add(req.uri.toString());
        final c = HttpClient();
        final out = await c.openUrl(req.method, req.uri);
        req.headers.forEach((k, v) {
          if (k != 'host' && k != 'proxy-connection') out.headers.set(k, v);
        });
        await out.addStream(req);
        final res = await out.close();
        req.response.statusCode = res.statusCode;
        res.headers.forEach((k, v) {
          if (k != 'transfer-encoding' && k != 'content-length')
            req.response.headers.set(k, v);
        });
        await req.response.addStream(res);
        await req.response.close();
        c.close();
      });
    });
    tearDown(() async {
      await ai.close(force: true);
      await proxy.close(force: true);
    });

    AiConfig cfg() => AiConfig(
      providers: [
        AiProvider(
          id: 'p',
          name: 'Local',
          baseUrl: 'http://127.0.0.1:${ai.port}/v1',
          apiKey: 'k',
          model: 'm',
        ),
      ],
      defaultId: 'p',
    );

    Future<String> translate() async => (await const AiClient().run(
      cfg(),
      taskTranslate,
      translateMessages('x', targetLanguage: 'zh-CN'),
    )).text;

    test('手动: the AI request goes through the manual proxy', () async {
      Net.mode = () => ProxyMode.manual;
      Net.manualProxy = () => '127.0.0.1:${proxy.port}';
      expect(await translate(), '读对了');
      expect(
        viaProxy.single,
        'http://127.0.0.1:${ai.port}/v1/chat/completions',
      );
    });

    test('不使用代理: it does not', () async {
      Net.mode = () => ProxyMode.none;
      expect(await translate(), '读对了');
      expect(viaProxy, isEmpty);
    });

    test(
      '跟随系统 with only HTTP(S)_PROXY set: the environment proxy is used',
      () async {
        Net.systemResolver = (_) async => null;
        Net.environment = () => {
          'http_proxy': 'http://127.0.0.1:${proxy.port}',
        };
        expect(await translate(), '读对了');
        expect(viaProxy, hasLength(1));
      },
    );

    test('跟随系统 with a PAC answer: that proxy is used', () async {
      Net.systemResolver = (_) async => 'PROXY 127.0.0.1:${proxy.port}';
      expect(await translate(), '读对了');
      expect(viaProxy, hasLength(1));
    });

    test('a dead proxy gives the proxy hint in the error', () async {
      Net.mode = () => ProxyMode.manual;
      Net.manualProxy = () => '127.0.0.1:9'; // nothing listens there
      await expectLater(
        translate(),
        throwsA(
          isA<AiException>().having(
            (e) => e.message,
            'message',
            contains('网络代理'),
          ),
        ),
      );
    });
  });

  testWidgets('设置 → 网络代理: switch to 手动, check the address, see the result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Net.mode = () => ProxyMode.values[stows.mnoteProxyMode.value];
    Net.manualProxy = () => stows.mnoteProxyManual.value;
    Net.systemResolver = (_) async => null;
    addTearDown(() {
      stows.mnoteProxyMode.value = 0;
      stows.mnoteProxyManual.value = '';
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [NetworkProxySettings(probe: api)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('网络代理'), findsOneWidget);
    expect(find.textContaining('跟随系统'), findsWidgets);
    expect(
      find.textContaining('访问 tokenhub.tencentmaas.com：直接连接（跟随系统设置）'),
      findsOneWidget,
    );

    stows.mnoteProxyMode.value =
        ProxyMode.manual.index; // the toggle buttons set this
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('net-manual')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('net-manual')),
      'proxy-dmz.example.com',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('地址:端口'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('net-manual')),
      'http://proxy-dmz.example.com:912/',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(stows.mnoteProxyManual.value, 'proxy-dmz.example.com:912');
    expect(
      find.textContaining('经代理 proxy-dmz.example.com:912'),
      findsOneWidget,
    );

    stows.mnoteProxyMode.value = ProxyMode.none.index;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('net-manual')), findsNothing);
    expect(find.textContaining('直接连接（不使用代理）'), findsOneWidget);
  });
}
