import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:saber/data/routes.dart';
import 'package:saber/mnote/ai/ai_client.dart';
import 'package:saber/mnote/ai/ai_config.dart';
import 'package:saber/mnote/ai/ai_prompts.dart';
import 'package:saber/mnote/ai/nc_files.dart';
import 'package:saber/mnote/theme/mnote_theme.dart';

/// Where the AI config is kept. Tests replace it with an in-memory store.
var aiConfigStore = AiConfigStore();

/// In-memory store for tests.
class MemoryAiConfigStore implements AiConfigStore {
  new([this.config]);
  AiConfig? config;
  @override
  Future<AiConfig?> load() async => config;
  @override
  Future<void> save(AiConfig c) async => config = c;
  @override
  Future<void> clear() async => config = null;
}

/// Tests one service with a short translation. Replaceable in tests.
Future<({bool ok, int ms, String? error})> Function(AiProvider p)
testAiProvider = _realTest;

Future<({bool ok, int ms, String? error})> _realTest(AiProvider p) async {
  final sw = Stopwatch()..start();
  try {
    final single = AiConfig(providers: [p], defaultId: p.id);
    await const AiClient().run(
      single,
      taskTranslate,
      translateMessages(
        'Reading right, acting wrong.',
        targetLanguage: 'zh-CN',
      ),
    );
    return (ok: true, ms: sw.elapsedMilliseconds, error: null);
  } on AiException catch (e) {
    return (ok: false, ms: sw.elapsedMilliseconds, error: e.message);
  } catch (e) {
    return (ok: false, ms: sw.elapsedMilliseconds, error: '$e');
  }
}

const _danger = Color(0xFFB03A2E);
const _ok = Color(0xFF3F7A3A);

/// 「AI 服务」: manage the services used for translate / explain.
class AiSettingsPage extends StatefulWidget {
  const new({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  var config = AiConfig.empty();
  var loading = true;
  final testing = <String>{};

  @override
  void initState() {
    super.initState();
    aiConfigStore.load().then((c) {
      if (!mounted) return;
      setState(() {
        config = c ?? AiConfig.empty();
        loading = false;
      });
    });
  }

  Future<void> _save() async {
    if (config.providers.isEmpty) {
      await aiConfigStore.clear();
    } else {
      await aiConfigStore.save(config);
    }
    if (mounted) setState(() {});
  }

  /// Dialogs and sheets are pushed above the page, outside its theme: give
  /// them mNote's paper look too.
  Future<T?> _themedDialog<T>(WidgetBuilder b) => showDialog<T>(
    context: context,
    builder: (ctx) => MnoteThemed(child: Builder(builder: b)),
  );

  Future<T?> _themedSheet<T>(WidgetBuilder b) => showModalBottomSheet<T>(
    context: context,
    builder: (ctx) => MnoteThemed(child: Builder(builder: b)),
  );

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), persist: false));

  Future<void> _test(String id) async {
    final p = config.provider(id);
    if (p == null) return;
    setState(() => testing.add(id));
    final r = await testAiProvider(p);
    p
      ..lastOk = r.ok
      ..lastMs = r.ms
      ..lastError = r.error;
    testing.remove(id);
    await _save();
  }

  Future<void> _edit([AiProvider? existing]) async {
    final saved = await showGeneralDialog<AiProvider>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) =>
          MnoteThemed(child: _EditPanel(existing: existing)),
      transitionBuilder: (ctx, a, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
    if (saved == null) return;
    if (existing == null) {
      config.add(saved);
      _snack('已添加「${saved.name}」');
    } else {
      config.update(saved);
      _snack('已保存「${saved.name}」');
    }
    await _save();
  }

  Future<void> _delete(AiProvider p) async {
    final only = config.providers.length == 1;
    final isDefault = p.id == config.defaultId;
    final next = config.successorOf(p.id);
    final ok = await _themedDialog<bool>(
      (ctx) => AlertDialog(
        key: const ValueKey('ai-delete-dialog'),
        title: Text('删除「${p.name}」？'),
        content: Text(
          only
              ? '这是唯一的 AI 服务。删除后，选中文字的「翻译」「解释」将不能使用，直到你再添加一个服务。\n\n它的 API Key 会从本机删除，无法恢复。'
              : isDefault
              ? '删除后，默认服务将改为「${next?.name}」。\n\n它的 API Key 会从本机删除，无法恢复。'
              : '它的 API Key 会从本机删除，无法恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('ai-delete-ok'),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(only ? '仍然删除' : '删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    config.remove(p.id);
    await _save();
    _snack('已删除「${p.name}」');
  }

  Future<void> _clearAll() async {
    final ok = await _themedDialog<bool>(
      (ctx) => AlertDialog(
        title: const Text('清除全部 AI 配置？'),
        content: const Text('会删除本机保存的所有 AI 服务和 API Key。已经生成的翻译和解释不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('ai-clear-ok'),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    config = AiConfig.empty();
    await _save();
  }

  // ---------- import ----------

  Future<void> _import(String source) async {
    String? text;
    String fileName = 'ai_providers.json';
    if (source == 'local') {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (f?.path == null) return;
      fileName = f!.path!.split(Platform.pathSeparator).last;
      try {
        text = await File(f.path!).readAsString();
      } catch (e) {
        _snack('无法读取文件：$e');
        return;
      }
    } else {
      if (!ncFiles.loggedIn) {
        await _needLogin();
        return;
      }
      final picked = await showDialog<NcEntry>(
        context: context,
        builder: (_) => MnoteThemed(child: NcBrowseDialog(source: ncFiles)),
      );
      if (picked == null) return;
      fileName = picked.name;
      try {
        text = await ncFiles.read(picked.path);
      } catch (e) {
        _snack('无法从 Nextcloud 读取：$e');
        return;
      }
    }
    if (!mounted) return;
    await importText(text, fileName);
  }

  /// Parses [text] and shows the merge / replace preview.
  Future<void> importText(String text, String fileName) async {
    final AiConfig file;
    try {
      file = AiConfig.parse(text);
    } on AiConfigException catch (e) {
      await _themedDialog<void>(
        (ctx) => AlertDialog(
          key: const ValueKey('ai-badfile'),
          title: Text('无法导入 $fileName'),
          content: Text('这不是有效的 AI 配置文件：${e.message}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    if (!mounted) return;
    final plan = await showDialog<ImportPlan>(
      context: context,
      builder: (_) => MnoteThemed(
        child: ImportPreviewDialog(
          current: config,
          file: file,
          fileName: fileName,
        ),
      ),
    );
    if (plan == null) return;
    final touched = config.applyImport(plan);
    await _save();
    _snack(
      plan.replace
          ? '已替换为文件里的 ${file.providers.length} 个服务'
          : '已导入 ${touched.length} 个服务',
    );
    for (final id in touched) {
      _test(id);
    }
  }

  Future<void> _needLogin() async {
    final go = await _themedDialog<bool>(
      (ctx) => AlertDialog(
        key: const ValueKey('ai-nc-login'),
        title: const Text('需要先登录 Nextcloud'),
        content: const Text('登录后可以浏览你网盘里的文件，选择配置文件导入。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('去登录'),
          ),
        ],
      ),
    );
    if (go == true && mounted) GoRouter.of(context).push(RoutePaths.login);
  }

  Future<void> _chooseImport() async {
    final source = await _themedSheet<String>(
      (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                '导入配置',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(
              key: const ValueKey('ai-import-local'),
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('从本机文件'),
              subtitle: const Text('选择一个 .json 配置文件'),
              onTap: () => Navigator.pop(ctx, 'local'),
            ),
            ListTile(
              key: const ValueKey('ai-import-nc'),
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('从 Nextcloud'),
              subtitle: Text(
                ncFiles.loggedIn
                    ? '浏览网盘里的文件；配置文件在网盘上是明文存放的'
                    : '需要先登录 Nextcloud',
              ),
              onTap: () => Navigator.pop(ctx, 'nc'),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _import(source);
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    return MnoteThemed(
      child: Builder(
        builder: (context) {
          final p = MnotePalette.of(context);
          return Scaffold(
            backgroundColor: p.board,
            appBar: AppBar(
              backgroundColor: p.paper,
              title: const Text('AI 服务'),
            ),
            body: loading
                ? const Center(child: CircularProgressIndicator())
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
                        children: config.providers.isEmpty
                            ? _empty(p)
                            : _list(p),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _header(MnotePalette p) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Text(
          '选中文字的翻译和解释会发送给这里的服务。API Key 保存在系统加密存储里，界面上只显示后 4 位。',
          style: TextStyle(fontSize: 14, height: 1.6, color: p.ink2),
        ),
      ),
      const SizedBox(width: 16),
      OutlinedButton.icon(
        key: const ValueKey('ai-import'),
        onPressed: _chooseImport,
        icon: const Icon(Icons.download_outlined, size: 18),
        label: const Text('导入配置'),
      ),
      const SizedBox(width: 10),
      FilledButton.icon(
        key: const ValueKey('ai-add'),
        style: FilledButton.styleFrom(backgroundColor: p.accent),
        onPressed: _edit,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('添加服务'),
      ),
    ],
  );

  List<Widget> _empty(MnotePalette p) => [
    const SizedBox(height: 60),
    Icon(Icons.auto_awesome_outlined, size: 44, color: p.ink3),
    const SizedBox(height: 14),
    Text(
      '还没有 AI 服务',
      textAlign: TextAlign.center,
      style: serifStyle(p.ink, size: 20, weight: FontWeight.w600),
    ),
    const SizedBox(height: 8),
    Text(
      '添加一个 OpenAI 兼容的服务，或导入配置文件（ai_providers.json），\n就能在阅读时对选中的文字使用「翻译」「解释」。',
      key: const ValueKey('ai-empty'),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, height: 1.7, color: p.ink2),
    ),
    const SizedBox(height: 22),
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FilledButton.icon(
          key: const ValueKey('ai-add'),
          style: FilledButton.styleFrom(backgroundColor: p.accent),
          onPressed: _edit,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('添加服务'),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          key: const ValueKey('ai-import'),
          onPressed: _chooseImport,
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('导入配置'),
        ),
      ],
    ),
  ];

  List<Widget> _list(MnotePalette p) => [
    _header(p),
    const SizedBox(height: 18),
    Text(
      '已添加 ${config.providers.length} 个服务',
      style: TextStyle(fontSize: 13, color: p.ink3),
    ),
    const SizedBox(height: 8),
    for (final pr in config.providers)
      _ProviderCard(
        provider: pr,
        isDefault: pr.id == config.defaultId,
        isFallback: pr.id == config.fallbackId,
        testing: testing.contains(pr.id),
        onTest: () => _test(pr.id),
        onEdit: () => _edit(pr),
        onMenu: (v) async {
          switch (v) {
            case 'default':
              config.setDefault(pr.id);
              await _save();
            case 'fallback':
              config.setFallback(pr.id);
              await _save();
            case 'nofallback':
              config.setFallback(null);
              await _save();
            case 'delete':
              await _delete(pr);
          }
        },
      ),
    const SizedBox(height: 14),
    Text('其他', style: TextStyle(fontSize: 13, color: p.ink3)),
    const SizedBox(height: 8),
    Material(
      color: p.card,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          SwitchListTile(
            key: const ValueKey('ai-marker-only'),
            title: const Text('翻译后只显示标记（不自动展开）'),
            subtitle: const Text('结果留在句旁的「译」「释」标记里，点一下再看'),
            value: config.markerOnly,
            onChanged: (v) async {
              config.markerOnly = v;
              await _save();
            },
          ),
          Divider(height: 1, color: p.line),
          ListTile(
            key: const ValueKey('ai-clear'),
            title: const Text('清除全部配置', style: TextStyle(color: _danger)),
            subtitle: const Text('删除本机保存的所有服务和 API Key'),
            onTap: _clearAll,
          ),
        ],
      ),
    ),
  ];
}

class _ProviderCard extends StatelessWidget {
  const new({
    required this.provider,
    required this.isDefault,
    required this.isFallback,
    required this.testing,
    required this.onTest,
    required this.onEdit,
    required this.onMenu,
  });

  final AiProvider provider;
  final bool isDefault, isFallback, testing;
  final VoidCallback onTest, onEdit;
  final ValueChanged<String> onMenu;

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    final pr = provider;
    Widget field(String label, String value, {bool mono = false}) => Padding(
      padding: const EdgeInsets.only(right: 20),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: TextStyle(color: p.ink3),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: p.ink2,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 13),
      ),
    );
    final Widget status;
    if (testing) {
      status = Row(
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6, color: p.accent),
          ),
          const SizedBox(width: 8),
          Text('测试中…', style: TextStyle(fontSize: 13, color: p.ink3)),
        ],
      );
    } else if (pr.lastOk == true) {
      status = Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text: '● 可用',
              style: TextStyle(color: _ok),
            ),
            TextSpan(
              text:
                  '  上次测试响应 ${((pr.lastMs ?? 0) / 1000).toStringAsFixed(1)} 秒',
              style: TextStyle(color: p.ink3),
            ),
          ],
        ),
        key: ValueKey('ai-status-${pr.id}'),
        style: const TextStyle(fontSize: 13),
      );
    } else if (pr.lastOk == false) {
      status = Text(
        '● 不可用',
        key: ValueKey('ai-status-${pr.id}'),
        style: const TextStyle(fontSize: 13, color: _danger),
      );
    } else {
      status = Text(
        '还没有测试',
        key: ValueKey('ai-status-${pr.id}'),
        style: TextStyle(fontSize: 13, color: p.ink3),
      );
    }
    return Container(
      key: ValueKey('ai-card-${pr.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(20, 16, 10, 12),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  pr.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              if (isDefault)
                _Badge(
                  '默认',
                  p.accent,
                  key: ValueKey('ai-badge-default-${pr.id}'),
                ),
              if (isFallback)
                _Badge(
                  '备用',
                  p.ink3,
                  key: ValueKey('ai-badge-fallback-${pr.id}'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              field('模型', pr.model, mono: true),
              field('域名', pr.host),
              field('Key', pr.maskedKey, mono: true),
            ],
          ),
          if (!testing && pr.lastOk == false && pr.lastError != null)
            Container(
              key: ValueKey('ai-error-${pr.id}'),
              margin: const EdgeInsets.only(top: 10, right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFBE7E3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '测试失败：${pr.lastError}',
                style: const TextStyle(fontSize: 13, color: Color(0xFF8E2A1C)),
              ),
            ),
          const SizedBox(height: 10),
          Divider(height: 1, color: p.line),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: status),
              OutlinedButton(
                key: ValueKey('ai-test-${pr.id}'),
                onPressed: testing ? null : onTest,
                child: const Text('测试连接'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: ValueKey('ai-edit-${pr.id}'),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('编辑'),
              ),
              PopupMenuButton<String>(
                key: ValueKey('ai-more-${pr.id}'),
                tooltip: '更多',
                onSelected: onMenu,
                itemBuilder: (_) => [
                  if (!isDefault)
                    const PopupMenuItem(value: 'default', child: Text('设为默认')),
                  if (!isDefault && !isFallback)
                    const PopupMenuItem(value: 'fallback', child: Text('设为备用')),
                  if (isFallback)
                    const PopupMenuItem(
                      value: 'nofallback',
                      child: Text('不再作为备用'),
                    ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('删除', style: TextStyle(color: _danger)),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const new(this.text, this.color, {super.key});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 8),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      border: Border.all(color: color.withValues(alpha: 0.6)),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: TextStyle(fontSize: 12, color: color)),
  );
}

// ---------------- add / edit panel ----------------

class _EditPanel extends StatefulWidget {
  const new({this.existing});
  final AiProvider? existing;
  @override
  State<_EditPanel> createState() => _EditPanelState();
}

class _EditPanelState extends State<_EditPanel> {
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late final url = TextEditingController(text: widget.existing?.baseUrl ?? '');
  final key = TextEditingController();
  late final model = TextEditingController(text: widget.existing?.model ?? '');
  late final timeout = TextEditingController(
    text: '${widget.existing?.timeoutSeconds ?? 60}',
  );
  late final temp = TextEditingController(
    text: '${widget.existing?.temperature ?? 0.3}',
  );
  late final maxTok = TextEditingController(
    text: '${widget.existing?.maxTokens ?? 2048}',
  );

  var showKey = false;
  late var changingKey = widget.existing == null;
  var advanced = false;
  var testingNow = false;
  String? failure;

  /// Result of the last test in this panel (kept by 「仍然保存」).
  ({bool ok, int ms, String? error})? lastTest;
  String? urlHint;
  Map<String, String> errors = {};

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    url.addListener(() {
      final n = AiProvider.normalizeBaseUrl(url.text);
      final stripped = url.text
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'/+$'), '')
          .endsWith('/chat/completions');
      final hint = stripped ? '已去掉末尾的 /chat/completions（会自动加上）：$n' : null;
      if (hint != urlHint) setState(() => urlHint = hint);
    });
  }

  AiProvider? _build() {
    final e = <String, String>{};
    if (name.text.trim().isEmpty) e['name'] = '请填写名称';
    final u = AiProvider.checkBaseUrl(url.text);
    if (u != null) e['url'] = u;
    if (changingKey && key.text.trim().isEmpty) e['key'] = '请填写 API Key';
    if (model.text.trim().isEmpty) e['model'] = '请填写模型名';
    final t = int.tryParse(timeout.text.trim());
    final tp = double.tryParse(temp.text.trim());
    final mt = int.tryParse(maxTok.text.trim());
    if (t == null || t < 5 || t > 600) e['timeout'] = '5 到 600 秒';
    if (tp == null || tp < 0 || tp > 2) e['temp'] = '0 到 2';
    if (mt == null || mt < 64 || mt > 32768) e['max'] = '64 到 32768';
    setState(() => errors = e);
    if (e.isNotEmpty) {
      if (e.keys.any((k) => const ['timeout', 'temp', 'max'].contains(k)))
        setState(() => advanced = true);
      return null;
    }
    final base =
        widget.existing ??
        AiProvider(id: '', name: '', baseUrl: '', apiKey: '', model: '');
    return base.copyWith(
      name: name.text.trim(),
      baseUrl: AiProvider.normalizeBaseUrl(url.text),
      apiKey: changingKey ? key.text.trim() : base.apiKey,
      model: model.text.trim(),
      timeoutSeconds: t,
      temperature: tp,
      maxTokens: mt,
    );
  }

  Future<void> _testAndSave() async {
    final p = _build();
    if (p == null) return;
    setState(() {
      testingNow = true;
      failure = null;
    });
    final r = await testAiProvider(p);
    if (!mounted) return;
    lastTest = r;
    p
      ..lastOk = r.ok
      ..lastMs = r.ms
      ..lastError = r.error;
    if (r.ok) {
      Navigator.pop(context, p);
    } else {
      setState(() {
        testingNow = false;
        failure = r.error ?? '未知错误';
      });
    }
  }

  void _saveAnyway() {
    final p = _build();
    if (p == null) return;
    final t = lastTest;
    if (t != null) {
      p
        ..lastOk = t.ok
        ..lastMs = t.ms
        ..lastError = t.error;
    }
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    InputDecoration deco(
      String label,
      String err, {
      String? helper,
      Widget? suffix,
    }) => InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
      errorText: errors[err],
      suffixIcon: suffix,
      border: const OutlineInputBorder(),
      isDense: true,
    );
    return Align(
      alignment: Alignment.centerRight,
      child: Material(
        key: const ValueKey('ai-edit-panel'),
        color: p.paper,
        elevation: 12,
        child: SizedBox(
          width: 520,
          height: double.infinity,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          editing ? '编辑服务' : '添加服务',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(
                  child: ListView(
                    // Room below the last field so the footer never hides it.
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
                    children: [
                      if (failure != null)
                        Container(
                          key: const ValueKey('ai-edit-failure'),
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBE7E3),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '测试失败：$failure\n可以修改后重新测试，或仍然保存稍后再试。',
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: Color(0xFF8E2A1C),
                            ),
                          ),
                        ),
                      if (errors.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            '有 ${errors.length} 项需要修改',
                            key: const ValueKey('ai-edit-errors'),
                            style: const TextStyle(
                              fontSize: 13,
                              color: _danger,
                            ),
                          ),
                        ),
                      TextField(
                        key: const ValueKey('ai-f-name'),
                        controller: name,
                        decoration: deco(
                          '名称',
                          'name',
                          helper: '例如：腾讯 TokenHub · DeepSeek Flash',
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('ai-f-url'),
                        controller: url,
                        keyboardType: TextInputType.url,
                        decoration: deco(
                          '地址（Base URL）',
                          'url',
                          helper: urlHint ?? '只支持 http / https，填到 /v1 这一级即可',
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (changingKey)
                        TextField(
                          key: const ValueKey('ai-f-key'),
                          controller: key,
                          obscureText: !showKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: deco(
                            'API Key',
                            'key',
                            helper: '只在输入时可以点眼睛查看；保存后只显示后 4 位',
                            suffix: IconButton(
                              key: const ValueKey('ai-f-key-eye'),
                              tooltip: showKey ? '隐藏' : '显示',
                              icon: Icon(
                                showKey
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => showKey = !showKey),
                            ),
                          ),
                        )
                      else
                        InputDecorator(
                          decoration: deco('API Key', 'key'),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.existing!.maskedKey,
                                  key: const ValueKey('ai-f-key-masked'),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const ValueKey('ai-f-key-change'),
                                onPressed: () =>
                                    setState(() => changingKey = true),
                                child: const Text('更换 Key'),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('ai-f-model'),
                        controller: model,
                        decoration: deco(
                          '模型',
                          'model',
                          helper: '例如：deepseek/deepseek-flash',
                        ),
                      ),
                      const SizedBox(height: 10),
                      InkWell(
                        key: const ValueKey('ai-f-advanced'),
                        onTap: () => setState(() => advanced = !advanced),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Icon(
                                advanced
                                    ? Icons.expand_more
                                    : Icons.chevron_right,
                                color: p.ink2,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '高级',
                                style: TextStyle(fontSize: 15, color: p.ink),
                              ),
                              const SizedBox(width: 10),
                              if (!advanced)
                                Text(
                                  '超时 ${timeout.text} 秒，温度 ${temp.text}，最大输出长度 ${maxTok.text}',
                                  style: TextStyle(fontSize: 12, color: p.ink3),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (advanced) ...[
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('ai-f-timeout'),
                          controller: timeout,
                          keyboardType: TextInputType.number,
                          decoration: deco('超时（秒）', 'timeout'),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const ValueKey('ai-f-temp'),
                          controller: temp,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: deco(
                            '温度',
                            'temp',
                            helper: '越低越稳定；翻译建议 0.3 以下',
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const ValueKey('ai-f-max'),
                          controller: maxTok,
                          keyboardType: TextInputType.number,
                          decoration: deco(
                            '最大输出长度',
                            'max',
                            helper: '会思考的模型请留足（推荐 2048），否则可能返回空结果',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: p.line),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 24, 14),
                  child: Row(
                    children: [
                      if (failure != null)
                        TextButton(
                          key: const ValueKey('ai-f-save-anyway'),
                          onPressed: _saveAnyway,
                          child: const Text('仍然保存'),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const ValueKey('ai-f-test-save'),
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                        ),
                        onPressed: testingNow ? null : _testAndSave,
                        child: testingNow
                            ? const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: Colors.white,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Text('测试中…'),
                                ],
                              )
                            : Text(failure != null ? '重新测试' : '测试并保存'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Nextcloud browse ----------------

/// Browse the user's Nextcloud for a .json config file.
class NcBrowseDialog extends StatefulWidget {
  const new({super.key, required this.source});
  final NcFileSource source;
  @override
  State<NcBrowseDialog> createState() => _NcBrowseDialogState();
}

class _NcBrowseDialogState extends State<NcBrowseDialog> {
  var folder = '/';
  List<NcEntry>? entries;
  String? error;
  NcEntry? picked;

  @override
  void initState() {
    super.initState();
    _load('/');
  }

  Future<void> _load(String f) async {
    setState(() {
      folder = f;
      entries = null;
      error = null;
      picked = null;
    });
    try {
      final e = await widget.source.list(f);
      if (mounted && folder == f) setState(() => entries = e);
    } catch (e) {
      if (mounted && folder == f) setState(() => error = '$e');
    }
  }

  String _when(DateTime? d) {
    if (d == null) return '';
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day)
      return '今天 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return '${d.month} 月 ${d.day} 日';
  }

  String _size(int? b) => b == null
      ? ''
      : (b < 1024 ? '$b B' : '${(b / 1024).toStringAsFixed(1)} KB');

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    final parts = folder.split('/').where((x) => x.isNotEmpty).toList();
    Widget body;
    if (error != null) {
      body = Center(
        key: const ValueKey('nc-error'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '连不上 Nextcloud：$error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: _danger),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => _load(folder),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    } else if (entries == null) {
      body = const Center(
        key: ValueKey('nc-loading'),
        child: CircularProgressIndicator(),
      );
    } else if (entries!.isEmpty) {
      body = Center(
        key: const ValueKey('nc-empty'),
        child: Text('这个文件夹是空的', style: TextStyle(color: p.ink3)),
      );
    } else {
      body = ListView(
        children: [
          for (final e in entries!)
            ListTile(
              key: ValueKey('nc-entry-${e.name}'),
              enabled: e.isFolder || e.isJson,
              selected: picked?.path == e.path,
              selectedTileColor: p.accent.withValues(alpha: 0.1),
              selectedColor: p.accent,
              leading: Icon(
                e.isFolder ? Icons.folder_outlined : Icons.description_outlined,
                color: e.isFolder || e.isJson ? p.accent : p.ink3,
              ),
              title: Text(e.name),
              trailing: Text(
                e.isFolder
                    ? ''
                    : (e.isJson
                          ? '${_size(e.size)}${e.modified == null ? '' : '，${_when(e.modified)}'}'
                          : '不是 .json，不能导入'),
                style: TextStyle(fontSize: 12, color: p.ink3),
              ),
              onTap: () =>
                  e.isFolder ? _load(e.path) : setState(() => picked = e),
            ),
        ],
      );
    }
    return AlertDialog(
      key: const ValueKey('nc-browse'),
      title: const Text('从 Nextcloud 选择配置文件'),
      content: SizedBox(
        width: 680,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  key: const ValueKey('nc-crumb-root'),
                  onPressed: () => _load('/'),
                  child: const Text('网盘'),
                ),
                for (var i = 0; i < parts.length; i++) ...[
                  Icon(Icons.chevron_right, size: 16, color: p.ink3),
                  TextButton(
                    onPressed: () =>
                        _load('/${parts.sublist(0, i + 1).join('/')}'),
                    child: Text(parts[i]),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: p.line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: body,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF1D6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_outlined,
                    size: 16,
                    color: Color(0xFF7A5A12),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nextcloud 上的配置文件是明文存放的，里面有完整的 API Key。',
                      style: TextStyle(fontSize: 13, color: Color(0xFF6B4E10)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回'),
        ),
        FilledButton(
          key: const ValueKey('nc-import'),
          onPressed: picked == null
              ? null
              : () => Navigator.pop(context, picked),
          child: const Text('导入'),
        ),
      ],
    );
  }
}

// ---------------- import preview ----------------

/// Shows what importing [file] does; returns the chosen plan.
class ImportPreviewDialog extends StatefulWidget {
  const new({
    super.key,
    required this.current,
    required this.file,
    required this.fileName,
  });
  final AiConfig current, file;
  final String fileName;
  @override
  State<ImportPreviewDialog> createState() => _ImportPreviewDialogState();
}

class _ImportPreviewDialogState extends State<ImportPreviewDialog> {
  var replace = false;

  @override
  Widget build(BuildContext context) {
    final p = MnotePalette.of(context);
    final plan = widget.current.planImport(widget.file, replace: replace);
    final hasCurrent = widget.current.providers.isNotEmpty;
    Widget option(bool value, String title, String sub, String key) => Expanded(
      child: InkWell(
        key: ValueKey(key),
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => replace = value),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: replace == value ? p.accent : p.line,
              width: replace == value ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                replace == value
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: replace == value ? p.accent : p.ink3,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(sub, style: TextStyle(fontSize: 13, color: p.ink3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Color tagColor(ImportAction a) => switch (a) {
      ImportAction.overwrite => const Color(0xFF8A6A10),
      ImportAction.remove => _danger,
      _ => _ok,
    };
    return AlertDialog(
      key: const ValueKey('ai-import-preview'),
      title: Text('导入 ${widget.fileName}'),
      content: SizedBox(
        width: 700,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasCurrent
                    ? '文件里有 ${widget.file.providers.length} 个服务。选择怎么和现有的 ${widget.current.providers.length} 个服务合在一起。'
                    : '文件里有 ${widget.file.providers.length} 个服务。',
                style: TextStyle(fontSize: 14, color: p.ink2),
              ),
              if (hasCurrent) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    option(false, '合并', '保留现有服务，文件里的加进来', 'ai-merge'),
                    const SizedBox(width: 12),
                    option(true, '替换', '清空现有服务，只用文件里的', 'ai-replace'),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              for (final r in plan.rows)
                Container(
                  key: ValueKey('ai-row-${r.provider.id}-${r.action.name}'),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.newName ?? r.provider.name,
                              style: TextStyle(
                                fontSize: 14,
                                color: r.action == ImportAction.remove
                                    ? p.ink3
                                    : p.ink,
                              ),
                            ),
                            Text(
                              r.action == ImportAction.remove
                                  ? '现有服务'
                                  : [
                                      if (r.provider.id ==
                                          widget.file.defaultId)
                                        '文件中标为默认',
                                      if (r.provider.id ==
                                          widget.file.fallbackId)
                                        '文件中标为备用',
                                      if (r.action == ImportAction.overwrite)
                                        '覆盖「${r.target!.name}」',
                                    ].join('；'),
                              style: TextStyle(fontSize: 12, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.provider.model,
                              style: const TextStyle(
                                fontSize: 13,
                                fontFamily: 'monospace',
                              ),
                            ),
                            Text(
                              r.provider.host,
                              style: TextStyle(fontSize: 12, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 112,
                        child: Text(
                          r.provider.maskedKey,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tagColor(r.action).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          r.label,
                          style: TextStyle(
                            fontSize: 12,
                            color: tagColor(r.action),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.paper2,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  replace
                      ? '替换：现有服务全部删除（包括它们的 API Key），使用文件里的服务和文件里的默认 / 备用设置。'
                      : '合并规则：地址和模型都相同，就算同一个服务，用文件里的名称和 Key 覆盖现有的；只是名称相同，会作为新服务加入，名称后加「（导入）」。\n默认 / 备用：保持你现在的设置不变，文件里的默认 / 备用标记不使用。',
                  style: TextStyle(fontSize: 13, height: 1.6, color: p.ink2),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        Text('导入后会自动测试一次连接', style: TextStyle(fontSize: 12, color: p.ink3)),
        const SizedBox(width: 24),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('ai-import-ok'),
          style: FilledButton.styleFrom(
            backgroundColor: replace ? _danger : p.accent,
          ),
          onPressed: () => Navigator.pop(context, plan),
          child: Text(replace ? '替换并导入' : '导入'),
        ),
      ],
    );
  }
}
