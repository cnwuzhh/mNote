import 'dart:convert';

import 'package:nextcloud/webdav.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';

/// A file or folder in the user's Nextcloud.
class NcEntry {
  const new({
    required this.path,
    required this.name,
    required this.isFolder,
    this.size,
    this.modified,
  });

  /// Path from the root of the user's files, e.g. `/mNote配置/ai.json`.
  final String path;
  final String name;
  final bool isFolder;
  final int? size;
  final DateTime? modified;

  bool get isJson => !isFolder && name.toLowerCase().endsWith('.json');
}

/// Where the import dialog browses (the user's Nextcloud files). Tests
/// replace [ncFiles] with a fake.
abstract class NcFileSource {
  /// Whether a Nextcloud account is logged in.
  bool get loggedIn;

  /// Entries directly inside [folder] ('/' = root): folders first, by name.
  Future<List<NcEntry>> list(String folder);

  /// Text content of a file.
  Future<String> read(String path);
}

NcFileSource ncFiles = SaberNcFiles();

/// The real source: WebDAV of the logged-in Saber/Nextcloud account.
class SaberNcFiles implements NcFileSource {
  @override
  bool get loggedIn => SaberSyncInterface.client != null;

  @override
  Future<List<NcEntry>> list(String folder) async {
    final client = SaberSyncInterface.client;
    if (client == null) throw StateError('没有登录 Nextcloud');
    final dir = folder.endsWith('/') ? folder : '$folder/';
    final ms = await client.webdav.propfind(
      PathUri.parse(dir),
      depth: WebDavDepth.one,
      prop: const WebDavPropWithoutValues.fromBools(
        davResourcetype: true,
        davGetcontentlength: true,
        davGetlastmodified: true,
      ),
    );
    final out = <NcEntry>[];
    for (final f in ms.toWebDavFiles()) {
      final p = '/${f.path.path}'.replaceAll(RegExp('/+'), '/');
      final normal = p.endsWith('/') ? p : '$p/';
      if (normal == dir || f.name.isEmpty) continue; // the folder itself
      out.add(
        NcEntry(
          path: p.replaceAll(RegExp(r'/$'), ''),
          name: f.name,
          isFolder: f.isCollection ?? false,
          size: f.size,
          modified: f.lastModified,
        ),
      );
    }
    out.sort(
      (a, b) => a.isFolder != b.isFolder
          ? (a.isFolder ? -1 : 1)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return out;
  }

  @override
  Future<String> read(String path) async {
    final client = SaberSyncInterface.client;
    if (client == null) throw StateError('没有登录 Nextcloud');
    final bytes = await client.webdav.get(PathUri.parse(path));
    return utf8.decode(bytes);
  }
}
