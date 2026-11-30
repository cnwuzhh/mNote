import 'package:material_ui/material_ui.dart';

import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/update/updater.dart';

/// 设置 → 更新: 更新方式 (手动 / 自动), the current version and the update
/// action of the moment. Same look as the other settings rows.
class UpdateSettings extends StatefulWidget {
  const new({super.key});

  @override
  State<UpdateSettings> createState() => _UpdateSettingsState();
}

class _UpdateSettingsState extends State<UpdateSettings> {
  @override
  void initState() {
    super.initState();
    Updater.state.addListener(_changed);
  }

  @override
  void dispose() {
    Updater.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mode = Updater.mode();
    final s = Updater.state.value;
    final (String status, Widget? action) = switch (s) {
      UpdateIdle() => (
        mode == UpdateMode.manual ? '点「检查更新」查看有没有新版本' : '启动时自动检查（每天最多一次）',
        _btn('ai-update-check', '检查更新', Updater.check),
      ),
      UpdateChecking() => ('正在检查…', null),
      UpdateUpToDate() => (
        '已是最新版本',
        _btn('ai-update-check', '再次检查', Updater.check),
      ),
      UpdateAvailable(:final release) => (
        '有新版本 ${release.versionName}',
        _btn('ai-update-open', '查看', () => showUpdateDialog(context)),
      ),
      UpdateDownloading(:final release, :final progress) => (
        '正在下载 ${release.versionName}${progress == null ? '' : '（${(progress * 100).round()}%）'}',
        null,
      ),
      UpdateReady(:final release) => (
        '${release.versionName} 已下载好',
        _btn('ai-update-open', '安装', () => showUpdateDialog(context)),
      ),
      UpdateFailed(:final message) => (
        message,
        _btn('ai-update-check', '重试', Updater.check),
      ),
    };
    return Column(
      key: const ValueKey('update-settings'),
      children: [
        SettingsSelection(
          key: const ValueKey('update-mode'),
          title: '更新方式',
          subtitle: mode == UpdateMode.manual
              ? '手动：只有点「检查更新」时才联网检查'
              : '自动：启动时检查并在后台下载，安装前会询问',
          iconBuilder: (i) =>
              i == 1 ? Icons.autorenew : Icons.touch_app_outlined,
          pref: stows.mnoteUpdateMode,
          afterChange: (_) => setState(() {}),
          optionsWidth: 60,
          options: const [
            ToggleButtonsOption(
              0,
              Icon(Icons.touch_app_outlined, semanticLabel: '手动'),
            ),
            ToggleButtonsOption(1, Icon(Icons.autorenew, semanticLabel: '自动')),
          ],
        ),
        ListTile(
          key: const ValueKey('update-status'),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 4,
            horizontal: 16,
          ),
          leading: const Icon(Icons.system_update_outlined),
          title: Text(
            '当前版本 ${Updater.currentName}',
            style: const TextStyle(fontSize: 18),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status,
                key: const ValueKey('update-status-text'),
                style: const TextStyle(fontSize: 13),
              ),
              if (s is UpdateDownloading)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: LinearProgressIndicator(value: s.progress),
                ),
            ],
          ),
          trailing: action,
        ),
      ],
    );
  }

  Widget _btn(String key, String label, Future<Object?> Function() onTap) =>
      TextButton(key: ValueKey(key), onPressed: onTap, child: Text(label));
}

/// 「发现新版本」: notes, download progress, install.
Future<void> showUpdateDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const UpdateDialog());

class UpdateDialog extends StatefulWidget {
  const new({super.key});
  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  String? installError;

  @override
  void initState() {
    super.initState();
    Updater.state.addListener(_changed);
  }

  @override
  void dispose() {
    Updater.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _install(UpdateReady r) async {
    setState(() => installError = null);
    try {
      await Updater.install(r.file);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => installError = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Updater.state.value;
    final release = switch (s) {
      UpdateAvailable(:final release) ||
      UpdateDownloading(:final release) ||
      UpdateReady(:final release) => release,
      UpdateFailed(:final release) => release,
      _ => null,
    };
    final notes = (release?.notes ?? '').trim();
    final actions = <Widget>[
      TextButton(
        key: const ValueKey('update-later'),
        onPressed: () => Navigator.pop(context),
        child: const Text('稍后'),
      ),
      switch (s) {
        UpdateAvailable(:final release) => FilledButton(
          key: const ValueKey('update-download'),
          onPressed: () => Updater.download(release),
          child: const Text('下载并安装'),
        ),
        UpdateDownloading() => const FilledButton(
          onPressed: null,
          child: Text('正在下载…'),
        ),
        UpdateReady() => FilledButton(
          key: const ValueKey('update-install'),
          onPressed: () => _install(s),
          child: const Text('安装新版本'),
        ),
        UpdateFailed(:final release) when release != null => FilledButton(
          key: const ValueKey('update-retry'),
          onPressed: () => Updater.download(release),
          child: const Text('重试'),
        ),
        _ => const SizedBox.shrink(),
      },
    ];
    return AlertDialog(
      key: const ValueKey('update-dialog'),
      title: Text(switch (s) {
        UpdateReady(:final release) => 'mNote ${release.versionName} 已下载好',
        _ when release != null => '发现新版本 ${release.versionName}',
        _ => '更新',
      }),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (release != null)
              Text(
                '当前版本 ${Updater.currentName} → ${release.versionName}${release.prerelease ? '（预发布）' : ''}',
                style: const TextStyle(fontSize: 14),
              ),
            if (s is UpdateReady) ...[
              const SizedBox(height: 6),
              const Text(
                '文件已校验。安装时系统会请你确认；学习集等数据会保留。',
                style: TextStyle(fontSize: 13),
              ),
            ],
            if (s is UpdateDownloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                key: const ValueKey('update-progress'),
                value: s.progress,
              ),
            ],
            if (s is UpdateFailed) ...[
              const SizedBox(height: 10),
              Text(
                s.message,
                key: const ValueKey('update-error'),
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (installError != null) ...[
              const SizedBox(height: 10),
              Text(
                installError!,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                '更新内容',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: SingleChildScrollView(
                  child: SelectableText(
                    notes,
                    key: const ValueKey('update-notes'),
                    style: const TextStyle(fontSize: 13, height: 1.6),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: actions,
    );
  }
}
