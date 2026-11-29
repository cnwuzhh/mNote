import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One OpenAI-compatible chat service.
class AiProvider {
  new({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.timeoutSeconds = 60,
    this.temperature = 0.3,
    this.maxTokens = 2048,
    this.lastOk,
    this.lastMs,
    this.lastError,
  });

  final String id, name, baseUrl, apiKey, model;
  final int timeoutSeconds, maxTokens;
  final double temperature;

  /// Last connection test (shown on the service card; not secret).
  bool? lastOk;
  int? lastMs;
  String? lastError;

  String get host => Uri.tryParse(baseUrl)?.host ?? baseUrl;

  /// Same service: same address and model (names are only labels).
  bool sameEndpoint(AiProvider o) =>
      normalizeBaseUrl(baseUrl).toLowerCase() ==
          normalizeBaseUrl(o.baseUrl).toLowerCase() &&
      model.trim() == o.model.trim();

  AiProvider copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? apiKey,
    String? model,
    int? timeoutSeconds,
    double? temperature,
    int? maxTokens,
  }) => AiProvider(
    id: id ?? this.id,
    name: name ?? this.name,
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
    timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
    temperature: temperature ?? this.temperature,
    maxTokens: maxTokens ?? this.maxTokens,
    lastOk: lastOk,
    lastMs: lastMs,
    lastError: lastError,
  );

  /// Trims spaces and trailing slashes, and removes a pasted
  /// `/chat/completions` (the client adds it).
  static String normalizeBaseUrl(String input) {
    var u = input.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.toLowerCase().endsWith('/chat/completions'))
      u = u.substring(0, u.length - '/chat/completions'.length);
    return u.replaceAll(RegExp(r'/+$'), '');
  }

  /// Error text for an address, or null when it is usable.
  static String? checkBaseUrl(String input) {
    final u = normalizeBaseUrl(input);
    if (u.isEmpty) return '请填写地址';
    final uri = Uri.tryParse(u);
    if (uri == null || uri.host.isEmpty) return '不是有效的网址';
    if (uri.scheme != 'http' && uri.scheme != 'https')
      return '只支持 http / https';
    return null;
  }

  /// "…dLHZ": never show a whole key in the UI.
  String get maskedKey => apiKey.length <= 4
      ? '••••'
      : '••••${apiKey.substring(apiKey.length - 4)}';

  factory fromJson(Map<String, dynamic> j) {
    String req(String k) {
      final v = j[k];
      if (v is! String || v.trim().isEmpty)
        throw AiConfigException('服务「${j['id'] ?? '?'}」缺少 $k');
      return v.trim();
    }

    final type = j['type'] as String? ?? 'openai-compatible';
    if (type != 'openai-compatible') throw AiConfigException('不支持的服务类型：$type');
    final base = req('baseUrl');
    final uri = Uri.tryParse(base);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw AiConfigException('服务「${j['id']}」的 baseUrl 不是有效的网址');
    }
    return AiProvider(
      id: req('id'),
      name: (j['name'] as String?)?.trim().isNotEmpty == true
          ? (j['name'] as String).trim()
          : req('id'),
      baseUrl: normalizeBaseUrl(base),
      apiKey: req('apiKey'),
      model: req('model'),
      timeoutSeconds: (j['timeoutSeconds'] as num?)?.toInt() ?? 60,
      temperature: (j['temperature'] as num?)?.toDouble() ?? 0.3,
      maxTokens: (j['maxTokens'] as num?)?.toInt() ?? 2048,
      lastOk: (j['lastTest'] as Map?)?['ok'] as bool?,
      lastMs: ((j['lastTest'] as Map?)?['ms'] as num?)?.toInt(),
      lastError: (j['lastTest'] as Map?)?['error'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': 'openai-compatible',
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    'timeoutSeconds': timeoutSeconds,
    'temperature': temperature,
    'maxTokens': maxTokens,
    if (lastOk != null)
      'lastTest': {
        'ok': lastOk,
        if (lastMs != null) 'ms': lastMs,
        if (lastError != null) 'error': lastError,
      },
  };
}

/// What to use for one task (translate / explain / summary): a provider and
/// optional extra request fields (e.g. `{"reasoning_effort": "minimal"}`).
class AiTaskRoute {
  new(this.providerId, [this.extraBody = const {}]);
  final String providerId;
  final Map<String, dynamic> extraBody;

  factory fromJson(Object? v) {
    if (v is String) return AiTaskRoute(v);
    if (v is Map) {
      final p = v['provider'];
      if (p is! String) throw AiConfigException('tasks 里的条目缺少 provider');
      return AiTaskRoute(
        p,
        (v['extraBody'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
    }
    throw AiConfigException('tasks 里的条目格式不对');
  }

  Object toJson() => extraBody.isEmpty
      ? providerId
      : {'provider': providerId, 'extraBody': extraBody};
}

class AiConfigException implements Exception {
  new(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The whole AI setup: same format as `ai_providers.template.json`.
class AiConfig {
  new({
    required this.providers,
    required this.defaultId,
    this.fallbackId,
    Map<String, AiTaskRoute>? tasks,
    this.targetLanguage = 'zh-CN',
    this.markerOnly = false,
  }) : tasks = tasks ?? {};

  /// No services yet (the empty state of the settings page).
  factory empty() => AiConfig(providers: [], defaultId: '');

  final List<AiProvider> providers;
  String defaultId;
  String? fallbackId;
  final Map<String, AiTaskRoute> tasks;
  final String targetLanguage;

  /// 「翻译后只显示标记（不自动展开）」.
  bool markerOnly;

  AiProvider? provider(String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Providers to try for [task], in order: the task's (or default) provider,
  /// then the fallback. Each with the extra body for that task.
  List<(AiProvider, Map<String, dynamic>)> routeFor(String task) {
    final r = tasks[task] ?? AiTaskRoute(defaultId);
    final out = <(AiProvider, Map<String, dynamic>)>[];
    final first = provider(r.providerId) ?? provider(defaultId);
    if (first != null) out.add((first, r.extraBody));
    final fb = fallbackId == null ? null : provider(fallbackId!);
    if (fb != null && fb.id != first?.id) out.add((fb, const {}));
    return out;
  }

  factory parse(String text) {
    final Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException catch (e) {
      throw AiConfigException('不是有效的 JSON：${e.message}');
    }
    if (raw is! Map) throw AiConfigException('配置文件最外层应是一个对象');
    final j = raw.cast<String, dynamic>();
    final ps = [
      for (final p in (j['providers'] as List? ?? const []))
        AiProvider.fromJson((p as Map).cast<String, dynamic>()),
    ];
    if (ps.isEmpty) throw AiConfigException('配置里没有任何服务（providers 为空）');
    final ids = <String>{};
    for (final p in ps) {
      if (!ids.add(p.id)) throw AiConfigException('服务 id 重复：${p.id}');
    }
    final def = j['default'] as String? ?? ps.first.id;
    if (!ids.contains(def)) throw AiConfigException('default 指向不存在的服务：$def');
    final fb = j['fallback'] as String?;
    if (fb != null && !ids.contains(fb))
      throw AiConfigException('fallback 指向不存在的服务：$fb');
    final tasks = <String, AiTaskRoute>{};
    for (final e in ((j['tasks'] as Map?) ?? const {}).entries) {
      final r = AiTaskRoute.fromJson(e.value);
      if (!ids.contains(r.providerId))
        throw AiConfigException('tasks.${e.key} 指向不存在的服务：${r.providerId}');
      tasks['${e.key}'] = r;
    }
    return AiConfig(
      providers: ps,
      defaultId: def,
      fallbackId: fb,
      tasks: tasks,
      targetLanguage:
          ((j['translation'] as Map?)?['targetLanguage'] as String?) ?? 'zh-CN',
      markerOnly: (j['markerOnly'] as bool?) ?? false,
    );
  }

  // ---------- editing (settings page) ----------

  /// A new id that no service uses yet.
  String _freshId(String name) {
    final base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final stem = base.isEmpty
        ? 'service'
        : (base.length > 24 ? base.substring(0, 24) : base);
    var id = stem;
    for (var i = 2; provider(id) != null; i++) {
      id = '$stem-$i';
    }
    return id;
  }

  /// Adds [p] (its id is replaced if taken). The first service becomes the
  /// default. Returns the stored service.
  AiProvider add(AiProvider p) {
    final stored = provider(p.id) == null && p.id.isNotEmpty
        ? p
        : p.copyWith(id: _freshId(p.name));
    providers.add(stored);
    if (provider(defaultId) == null) defaultId = stored.id;
    return stored;
  }

  /// Replaces the service with [p.id] (position kept).
  void update(AiProvider p) {
    final i = providers.indexWhere((x) => x.id == p.id);
    if (i < 0) throw AiConfigException('服务不存在：${p.id}');
    providers[i] = p;
  }

  /// Deletes a service. A deleted default is replaced by the backup (or the
  /// first remaining service); routes to it are dropped.
  void remove(String id) {
    providers.removeWhere((p) => p.id == id);
    tasks.removeWhere((_, r) => r.providerId == id);
    if (fallbackId == id) fallbackId = null;
    if (defaultId == id) {
      defaultId = fallbackId ?? (providers.isEmpty ? '' : providers.first.id);
      if (fallbackId == defaultId) fallbackId = null;
    }
  }

  /// The service that becomes the default if [id] (the default) is deleted.
  AiProvider? successorOf(String id) {
    if (id != defaultId) return provider(defaultId);
    final fb = fallbackId == null ? null : provider(fallbackId!);
    if (fb != null && fb.id != id) return fb;
    for (final p in providers) {
      if (p.id != id) return p;
    }
    return null;
  }

  void setDefault(String id) {
    if (provider(id) == null) return;
    if (fallbackId == id) fallbackId = defaultId == id ? null : defaultId;
    defaultId = id;
  }

  void setFallback(String? id) {
    if (id != null && (provider(id) == null || id == defaultId)) return;
    fallbackId = id;
  }

  // ---------- import ----------

  /// What importing [file] would do. Merge: a service with the same address
  /// and model is overwritten (name and Key from the file); one with only
  /// the same name is added as new with 「（导入）」; current default /
  /// backup stay. Replace: all current services go, the file's are used
  /// with the file's default / backup.
  ImportPlan planImport(AiConfig file, {required bool replace}) {
    final rows = <ImportRow>[];
    if (replace) {
      for (final p in providers) {
        rows.add(ImportRow(p, ImportAction.remove));
      }
      for (final p in file.providers) {
        rows.add(ImportRow(p, ImportAction.add));
      }
      return ImportPlan(rows, replace: true, file: file);
    }
    final names = {for (final p in providers) p.name};
    for (final p in file.providers) {
      final same = providers.where((x) => x.sameEndpoint(p)).firstOrNull;
      if (same != null) {
        rows.add(ImportRow(p, ImportAction.overwrite, target: same));
      } else if (names.contains(p.name)) {
        rows.add(
          ImportRow(p, ImportAction.addRenamed, newName: '${p.name}（导入）'),
        );
      } else {
        rows.add(ImportRow(p, ImportAction.add));
      }
    }
    return ImportPlan(rows, replace: false, file: file);
  }

  /// Applies [plan] (from [planImport] on this config). Returns the ids of
  /// the services that were added or changed (to test them).
  List<String> applyImport(ImportPlan plan) {
    final touched = <String>[];
    if (plan.replace) {
      providers
        ..clear()
        ..addAll(plan.file.providers.map((p) => p.copyWith()));
      defaultId = plan.file.defaultId;
      fallbackId = plan.file.fallbackId;
      tasks
        ..clear()
        ..addAll(plan.file.tasks);
      touched.addAll(providers.map((p) => p.id));
      return touched;
    }
    for (final r in plan.rows) {
      switch (r.action) {
        case ImportAction.overwrite:
          final t = r.target!;
          update(
            t.copyWith(
              name: r.provider.name,
              apiKey: r.provider.apiKey,
              timeoutSeconds: r.provider.timeoutSeconds,
              temperature: r.provider.temperature,
              maxTokens: r.provider.maxTokens,
            ),
          );
          touched.add(t.id);
        case ImportAction.add:
          touched.add(add(r.provider.copyWith()).id);
        case ImportAction.addRenamed:
          touched.add(add(r.provider.copyWith(name: r.newName)).id);
        case ImportAction.remove:
          break;
      }
    }
    return touched;
  }

  String encode() => jsonEncode({
    'version': 1,
    'default': defaultId,
    if (fallbackId != null) 'fallback': fallbackId,
    'providers': [for (final p in providers) p.toJson()],
    'tasks': {for (final e in tasks.entries) e.key: e.value.toJson()},
    'translation': {'targetLanguage': targetLanguage},
    'markerOnly': markerOnly,
  });
}

/// Keeps the AI config (with API keys) in the platform's encrypted storage
/// (Android Keystore-backed), never in plain files or the study set data.
class AiConfigStore {
  new({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'mnote.ai.config.v1';
  final FlutterSecureStorage _storage;

  /// Null when nothing is configured or the encrypted storage is unavailable
  /// (then AI features ask the user to import a config instead of failing).
  Future<AiConfig?> load() async {
    final String? s;
    try {
      s = await _storage.read(key: _key);
    } catch (_) {
      return null;
    }
    if (s == null || s.isEmpty) return null;
    try {
      return AiConfig.parse(s);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(AiConfig c) => _storage.write(key: _key, value: c.encode());

  Future<void> clear() => _storage.delete(key: _key);
}

enum ImportAction { overwrite, add, addRenamed, remove }

class ImportRow {
  new(this.provider, this.action, {this.target, this.newName});
  final AiProvider provider;
  final ImportAction action;

  /// The existing service that [ImportAction.overwrite] replaces.
  final AiProvider? target;

  /// Name used for [ImportAction.addRenamed].
  final String? newName;

  String get label => switch (action) {
    ImportAction.overwrite => '将覆盖',
    ImportAction.add => '新增',
    ImportAction.addRenamed => '新增（改名）',
    ImportAction.remove => '将删除',
  };
}

class ImportPlan {
  new(this.rows, {required this.replace, required this.file});
  final List<ImportRow> rows;
  final bool replace;
  final AiConfig file;
}
