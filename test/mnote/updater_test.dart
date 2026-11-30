import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/mnote/update/update_settings.dart';
import 'package:saber/mnote/update/updater.dart';

final _apk = utf8.encode('pretend this is mNote 0.9.2');
final _apkSha = sha256.convert(_apk).toString();

Map<String, Object?> _release(
  String tag, {
  bool pre = true,
  bool draft = false,
  String body = '修复：…',
  bool sums = true,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': pre,
  'body': body,
  'html_url': 'https://github.com/cnwuzhh/mNote/releases/tag/$tag',
  'assets': [
    {
      'name': 'mNote_${tag}_abc1234_arm64.apk',
      'browser_download_url': 'https://dl/$tag/app.apk',
      'size': _apk.length,
    },
    {
      'name': 'mNote-Windows-$tag-installer.exe',
      'browser_download_url': 'https://dl/$tag/setup.exe',
      'size': 10,
    },
    {
      'name': 'mNote-Windows-$tag-portable.zip',
      'browser_download_url': 'https://dl/$tag/p.zip',
      'size': 10,
    },
    if (sums)
      {
        'name': 'SHA256SUMS-android.txt',
        'browser_download_url': 'https://dl/$tag/sums',
        'size': 90,
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FlavorConfig.setup(shouldCheckForUpdatesByDefault: false));

  late Directory dir;
  late List<String> fetched;
  late List<File> installed;
  late String releasesJson;
  late String sumsText;
  var modeNow = UpdateMode.manual;
  var last = 0;
  var clock = DateTime(2026, 11, 30, 9);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mnote_upd');
    fetched = [];
    installed = [];
    modeNow = UpdateMode.manual;
    last = 0;
    clock = DateTime(2026, 11, 30, 9);
    releasesJson = jsonEncode([
      _release('v0.9.1'),
      _release('v0.9.2', body: '新增：自动更新'),
      _release('v0.8.0', pre: false),
    ]);
    sumsText = '$_apkSha  mNote_v0.9.2_abc1234_arm64.apk\n';
    Updater.state.value = const UpdateIdle();
    Updater.currentBuild = 9010; // 0.9.1
    Updater.currentName = '0.9.1';
    Updater.platform = () => TargetPlatform.android;
    Updater.mode = () => modeNow;
    Updater.lastCheckMs = () => last;
    Updater.setLastCheckMs = (v) => last = v;
    Updater.now = () => clock;
    Updater.getText = (u) async {
      fetched.add(u.toString());
      if (u.toString().endsWith('/sums')) return sumsText;
      return releasesJson;
    };
    Updater.downloadTo = (url, to, onProgress) async {
      fetched.add(url.toString());
      onProgress(_apk.length ~/ 2, _apk.length);
      await to.writeAsBytes(_apk);
      onProgress(_apk.length, _apk.length);
    };
    Updater.updatesDir = () async => dir;
    Updater.install = (f) async => installed.add(f);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('which release', () {
    test('newest by version number; pre-releases included; drafts and odd tags skipped', () {
      final r = Updater.pickNewest(
        jsonDecode(
          jsonEncode([
            _release('v0.9.1'),
            _release('v1.0.0', draft: true),
            _release('nightly-2026'),
            _release('v0.10.0'),
            _release('v0.9.2'),
          ]),
        ) as List,
      )!;
      expect(
        r.versionName,
        '0.10.0',
        reason: '0.10.0 > 0.9.2 by version, not by text or date',
      );
      expect(r.prerelease, isTrue);
    });

    test('the right file per platform', () {
      final r = Updater.pickNewest(
        jsonDecode(jsonEncode([_release('v0.9.2')])) as List,
      )!;
      expect(
        r.assetFor(TargetPlatform.android)!.name,
        'mNote_v0.9.2_abc1234_arm64.apk',
      );
      expect(
        r.assetFor(TargetPlatform.windows)!.name,
        'mNote-Windows-v0.9.2-installer.exe',
      );
      expect(r.assetFor(TargetPlatform.linux), isNull);
    });
  });

  group('check and download', () {
    test('a newer release is offered; the same one is up to date', () async {
      expect(
        await Updater.check(),
        isA<UpdateAvailable>().having(
          (s) => s.release.versionName,
          'version',
          '0.9.2',
        ),
      );
      expect(
        last,
        clock.millisecondsSinceEpoch,
        reason: 'the check time is remembered',
      );
      Updater.currentBuild = 9020;
      expect(await Updater.check(), isA<UpdateUpToDate>());
    });

    test('no network: a clear error with the proxy hint', () async {
      Updater.getText = (_) async => throw const SocketException(
        'HTTP connection timed out after 0:00:15.000000',
      );
      final s = await Updater.check();
      expect(
        s,
        isA<UpdateFailed>().having(
          (f) => f.message,
          'message',
          allOf(startsWith('检查更新失败'), contains('网络代理')),
        ),
      );
    });

    test('download → checksum OK → ready', () async {
      final s = await Updater.check() as UpdateAvailable;
      final states = <String>[];
      void listener() => states.add(Updater.state.value.runtimeType.toString());
      Updater.state.addListener(listener);
      final r = await Updater.download(s.release);
      Updater.state.removeListener(listener);
      expect(r, isA<UpdateReady>());
      expect((r as UpdateReady).file.readAsBytesSync(), _apk);
      expect(states, contains('UpdateDownloading'));
      expect(File('${r.file.path}.part').existsSync(), isFalse);
    });

    test(
      'checksum mismatch or no checksums: not installed, file removed',
      () async {
        sumsText = '${'0' * 64}  mNote_v0.9.2_abc1234_arm64.apk\n';
        final s = await Updater.check() as UpdateAvailable;
        final r = await Updater.download(s.release);
        expect(
          r,
          isA<UpdateFailed>().having(
            (f) => f.message,
            'message',
            contains('校验不一致'),
          ),
        );
        expect(dir.listSync(), isEmpty, reason: 'the bad download is deleted');

        releasesJson = jsonEncode([_release('v0.9.2', sums: false)]);
        final s2 = await Updater.check() as UpdateAvailable;
        expect(
          await Updater.download(s2.release),
          isA<UpdateFailed>().having(
            (f) => f.message,
            'message',
            contains('没有校验文件'),
          ),
        );
      },
    );
  });

  group('at app start', () {
    test('手动: never goes online', () async {
      expect(await Updater.onAppStart(), isFalse);
      expect(fetched, isEmpty);
    });

    test('自动: at most once a day; when due it checks and downloads', () async {
      modeNow = UpdateMode.auto;
      last = clock.subtract(const Duration(hours: 3)).millisecondsSinceEpoch;
      expect(await Updater.onAppStart(), isFalse);
      expect(fetched, isEmpty, reason: 'checked 3 hours ago');
      last = clock.subtract(const Duration(days: 1)).millisecondsSinceEpoch;
      expect(await Updater.onAppStart(), isTrue);
      expect(Updater.state.value, isA<UpdateReady>());
      expect(fetched, contains('https://dl/v0.9.2/app.apk'));
    });
  });

  testWidgets('设置 → 更新: check, open, download, install', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: UpdateSettings())),
      ),
    );
    await tester.pump();
    expect(find.text('更新方式'), findsOneWidget);
    expect(find.textContaining('手动：只有点「检查更新」时才联网检查'), findsOneWidget);
    expect(find.text('当前版本 0.9.1'), findsOneWidget);

    await tester.runAsync(Updater.check);
    await tester.pump();
    expect(find.text('有新版本 0.9.2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-update-open')));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 0.9.2'), findsOneWidget);
    expect(find.textContaining('0.9.1 → 0.9.2（预发布）'), findsOneWidget);
    expect(find.text('新增：自动更新'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('update-download')));
    for (var i = 0; i < 20 && Updater.state.value is! UpdateReady; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
    expect(find.text('mNote 0.9.2 已下载好'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-install')));
    await tester.pumpAndSettle();
    expect(installed.single.path, endsWith('mNote_v0.9.2_abc1234_arm64.apk'));
    expect(find.byKey(const ValueKey('update-dialog')), findsNothing);
  });
}
