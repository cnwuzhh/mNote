import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:saber/data/version.dart' as version;

/// One record of an offline dictionary and how the key relates to it
/// ([form]: 0 = headword, 1–7 = English inflection, 8 = rare headword).
class DictHit {
  const new(this.record, this.form);
  final Map<String, dynamic> record;
  final int form;
}

/// An offline dictionary built by scripts/build_dicts.py: a sorted key index
/// kept in memory and records read from disk on demand.
class DictFile {
  new(this._idx, this._dat)
    : _n = ByteData.sublistView(_idx).getUint32(4, Endian.little) {
    if (String.fromCharCodes(_idx.sublist(0, 4)) != 'MDX1')
      throw const FormatException('not an mNote dictionary');
    _keysStart = 8 + _n * 13;
  }

  final Uint8List _idx;
  final RandomAccessFile _dat;
  final int _n;
  late final int _keysStart;

  static final _open = <String, Future<DictFile>>{};

  /// The bundled dictionary [name] (e.g. `en_zh`), extracted next to the app
  /// data on first use (once per app version).
  static Future<DictFile> bundled(String name) => _open[name] ??= () async {
    final base = Directory(
      '${(await getApplicationSupportDirectory()).path}/mnote-dict/${version.buildNumber}',
    );
    await base.create(recursive: true);
    Future<File> extract(String ext) async {
      final f = File('${base.path}/$name.$ext');
      if (!f.existsSync()) {
        final data = await rootBundle.load('assets/dict/$name.$ext');
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
        await tmp.rename(f.path);
      }
      return f;
    }

    final idx = await (await extract('idx')).readAsBytes();
    final dat = await (await extract('dat')).open();
    return DictFile(idx, dat);
  }();

  /// Opens a dictionary from files (tests, tools).
  static Future<DictFile> fromFiles(String idxPath, String datPath) async =>
      DictFile(await File(idxPath).readAsBytes(), await File(datPath).open());

  int _entry(int i) => 8 + i * 13;

  int _compareKey(int i, List<int> key) {
    final bd = ByteData.sublistView(_idx);
    var p = _keysStart + bd.getUint32(_entry(i), Endian.little);
    for (var j = 0; j < key.length; j++, p++) {
      final b = _idx[p];
      if (b == 0) return -1; // stored key is shorter
      if (b != key[j]) return b - key[j];
    }
    return _idx[p] == 0 ? 0 : 1;
  }

  // Reads share one file position: one lookup at a time.
  var _tail = Future<void>.value();

  /// All records stored under [key] (exact match).
  Future<List<DictHit>> lookup(String key) {
    final run = _tail.then((_) => _lookup(key));
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<List<DictHit>> _lookup(String key) async {
    final k = utf8.encode(key);
    var lo = 0, hi = _n;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_compareKey(mid, k) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final out = <DictHit>[];
    final bd = ByteData.sublistView(_idx);
    for (var i = lo; i < _n && _compareKey(i, k) == 0; i++) {
      final e = _entry(i);
      final off = bd.getUint32(e + 4, Endian.little),
          len = bd.getUint32(e + 8, Endian.little);
      await _dat.setPosition(off);
      final bytes = await _dat.read(len);
      out.add(
        DictHit(
          (jsonDecode(utf8.decode(bytes)) as Map).cast<String, dynamic>(),
          _idx[e + 12],
        ),
      );
    }
    return out;
  }
}
