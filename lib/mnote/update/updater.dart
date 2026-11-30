import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';

import 'package:saber/data/prefs.dart';
import 'package:saber/data/saber_version.dart';
import 'package:saber/data/version.dart' as version;
import 'package:saber/mnote/net/net.dart';

/// 手动 (default): only 「检查更新」 in settings goes online.
/// 自动: at start (at most once a day) check, download in the background,
/// then ask before installing.
enum UpdateMode { manual, auto }

class ReleaseAsset {
  const new(this.name, this.url, this.size);
  final String name, url;
  final int size;
}

/// One GitHub release of mNote.
class ReleaseInfo {
  new({
    required this.tag,
    required this.versionName,
    required this.buildNumber,
    required this.notes,
    required this.prerelease,
    required this.assets,
    required this.pageUrl,
  });

  final String tag, versionName, notes, pageUrl;
  final int buildNumber;
  final bool prerelease;
  final List<ReleaseAsset> assets;

  /// The installable file for [platform], or null if there is none.
  ReleaseAsset? assetFor(TargetPlatform platform) => switch (platform) {
    TargetPlatform.android =>
      assets.where((a) => a.name.endsWith('_arm64.apk')).firstOrNull,
    TargetPlatform.windows =>
      assets.where((a) => a.name.endsWith('-installer.exe')).firstOrNull,
    _ => null,
  };

  /// The published checksums for [platform] (SHA256SUMS-android.txt …).
  ReleaseAsset? checksumsFor(TargetPlatform platform) => switch (platform) {
    TargetPlatform.android =>
      assets.where((a) => a.name == 'SHA256SUMS-android.txt').firstOrNull,
    TargetPlatform.windows =>
      assets.where((a) => a.name == 'SHA256SUMS-windows.txt').firstOrNull,
    _ => null,
  };
}

sealed class UpdateState {
  const new();
}

class UpdateIdle extends UpdateState {
  const new();
}

class UpdateChecking extends UpdateState {
  const new();
}

class UpdateUpToDate extends UpdateState {
  const new(this.latest);

  /// The newest release found (may be this version), if any.
  final ReleaseInfo? latest;
}

class UpdateAvailable extends UpdateState {
  const new(this.release);
  final ReleaseInfo release;
}

class UpdateDownloading extends UpdateState {
  const new(this.release, this.progress);
  final ReleaseInfo release;

  /// 0–1, or null when the size is unknown.
  final double? progress;
}

class UpdateReady extends UpdateState {
  const new(this.release, this.file);
  final ReleaseInfo release;
  final File file;
}

class UpdateFailed extends UpdateState {
  const new(this.message, {this.release});
  final String message;
  final ReleaseInfo? release;
}

/// Finds, downloads, verifies and installs mNote updates from GitHub.
abstract final class Updater {
  static final state = ValueNotifier<UpdateState>(const UpdateIdle());

  static const releasesUrl =
      'https://api.github.com/repos/cnwuzhh/mNote/releases?per_page=20';
  static const checkEvery = Duration(hours: 20);

  // ---- replaceable in tests ----
  static int currentBuild = version.buildNumber;
  static String currentName = version.buildName;
  static TargetPlatform Function() platform = () => defaultTargetPlatform;
  static UpdateMode Function() mode = () =>
      UpdateMode.values[stows.mnoteUpdateMode.value.clamp(0, 1)];
  static int Function() lastCheckMs = () => stows.mnoteUpdateLastCheck.value;
  static void Function(int) setLastCheckMs = (v) =>
      stows.mnoteUpdateLastCheck.value = v;
  static DateTime Function() now = DateTime.now;
  static Future<String> Function(Uri) getText = _getText;
  static Future<void> Function(
    Uri url,
    File to,
    void Function(int got, int total) onProgress,
  )
  downloadTo = _downloadTo;
  static Future<Directory> Function() updatesDir = () async =>
      Directory('${(await getTemporaryDirectory()).path}/mnote-updates');
  static Future<void> Function(File) install = _install;

  /// The newest published (non-draft) release, pre-releases included,
  /// by version number (not by date).
  static ReleaseInfo? pickNewest(List<dynamic> releases) {
    ReleaseInfo? best;
    for (final r in releases.cast<Map<String, dynamic>>()) {
      if (r['draft'] == true) continue;
      final tag = (r['tag_name'] as String?) ?? '';
      final m = RegExp(r'^v?(\d+\.\d+\.\d+)$').firstMatch(tag.trim());
      if (m == null) continue;
      final name = m.group(1)!;
      final info = ReleaseInfo(
        tag: tag,
        versionName: name,
        buildNumber: SaberVersion.fromName(name).buildNumber,
        notes: (r['body'] as String?) ?? '',
        prerelease: r['prerelease'] == true,
        pageUrl: (r['html_url'] as String?) ?? '',
        assets: [
          for (final a
              in (r['assets'] as List? ?? const [])
                  .cast<Map<String, dynamic>>())
            ReleaseAsset(
              a['name'] as String,
              a['browser_download_url'] as String,
              (a['size'] as num?)?.toInt() ?? 0,
            ),
        ],
      );
      if (best == null || info.buildNumber > best.buildNumber) best = info;
    }
    return best;
  }

  /// Checks GitHub. Returns the new state (also in [state]).
  static Future<UpdateState> check() async {
    if (state.value is UpdateDownloading) return state.value;
    state.value = const UpdateChecking();
    try {
      final list =
          jsonDecode(await getText(Uri.parse(releasesUrl))) as List<dynamic>;
      setLastCheckMs(now().millisecondsSinceEpoch);
      final newest = pickNewest(list);
      if (newest == null || newest.buildNumber <= currentBuild) {
        state.value = UpdateUpToDate(newest);
      } else {
        state.value = UpdateAvailable(newest);
      }
    } catch (e) {
      state.value = UpdateFailed(Net.withHint('检查更新失败：${_short(e)}', e));
    }
    return state.value;
  }

  /// Downloads the file for this platform and verifies its checksum.
  static Future<UpdateState> download(ReleaseInfo release) async {
    final asset = release.assetFor(platform());
    if (asset == null) {
      state.value = UpdateFailed(
        '这个版本没有适用于本平台的安装包，请到 GitHub 下载：${release.pageUrl}',
        release: release,
      );
      return state.value;
    }
    state.value = UpdateDownloading(release, 0);
    try {
      final dir = await updatesDir();
      await dir.create(recursive: true);
      final file = File('${dir.path}/${asset.name}');
      final part = File('${file.path}.part');
      await downloadTo(Uri.parse(asset.url), part, (got, total) {
        final t = total > 0 ? total : asset.size;
        state.value = UpdateDownloading(
          release,
          t > 0 ? (got / t).clamp(0, 1).toDouble() : null,
        );
      });
      // Verify against the published checksums.
      final sums = release.checksumsFor(platform());
      if (sums == null) throw const _UpdateError('发布里没有校验文件，为安全起见不安装');
      final expected = _expectedSha(
        await getText(Uri.parse(sums.url)),
        asset.name,
      );
      if (expected == null) throw _UpdateError('校验文件里没有 ${asset.name}');
      final actual = sha256.convert(await part.readAsBytes()).toString();
      if (actual != expected) {
        await part.delete();
        throw const _UpdateError('下载的文件校验不一致（可能下载不完整或被篡改），已删除');
      }
      if (file.existsSync()) await file.delete();
      await part.rename(file.path);
      state.value = UpdateReady(release, file);
    } catch (e) {
      state.value = UpdateFailed(
        e is _UpdateError ? e.message : Net.withHint('下载失败：${_short(e)}', e),
        release: release,
      );
    }
    return state.value;
  }

  /// At app start: nothing in 手动 mode; in 自动 mode check (at most once
  /// per [checkEvery]) and download. Returns true when an update is ready
  /// to install (the caller asks the user).
  static Future<bool> onAppStart() async {
    if (mode() != UpdateMode.auto) return false;
    final last = DateTime.fromMillisecondsSinceEpoch(lastCheckMs());
    if (now().difference(last) < checkEvery) return false;
    final s = await check();
    if (s is! UpdateAvailable) return false;
    return await download(s.release) is UpdateReady;
  }

  static String? _expectedSha(String sums, String fileName) {
    for (final line in const LineSplitter().convert(sums)) {
      final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$')
          .firstMatch(line.trim());
      if (m != null && m.group(2)!.trim().split('/').last == fileName)
        return m.group(1)!.toLowerCase();
    }
    return null;
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 200 ? '${s.substring(0, 200)}…' : s;
  }

  static Future<String> _getText(Uri url) async {
    final client = await Net.clientFor(url);
    client.connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(url);
      req.headers.set(HttpHeaders.userAgentHeader, 'mNote/$currentName');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await utf8.decodeStream(res);
      if (res.statusCode != 200)
        throw HttpException('HTTP ${res.statusCode}', uri: url);
      return body;
    } finally {
      client.close();
    }
  }

  static Future<void> _downloadTo(
    Uri url,
    File to,
    void Function(int, int) onProgress,
  ) async {
    final client = await Net.clientFor(url);
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(url);
      req.headers.set(HttpHeaders.userAgentHeader, 'mNote/$currentName');
      final res = await req.close();
      if (res.statusCode != 200)
        throw HttpException('HTTP ${res.statusCode}', uri: url);
      final sink = to.openWrite();
      var got = 0;
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          got += chunk.length;
          onProgress(got, res.contentLength);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
  }

  static Future<void> _install(File file) async {
    if (Platform.isWindows) {
      // The installer replaces the running app's files: start it and quit.
      await Process.start(file.path, const [], mode: ProcessStartMode.detached);
      exit(0);
    }
    // Android: the system installer asks the user to confirm.
    final r = await OpenFile.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (r.type != ResultType.done) throw _UpdateError('无法打开安装程序：${r.message}');
  }
}

class _UpdateError implements Exception {
  const new(this.message);
  final String message;
  @override
  String toString() => message;
}
