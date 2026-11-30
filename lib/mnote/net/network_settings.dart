import 'package:material_ui/material_ui.dart';

import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/mnote/net/net.dart';

/// 设置 → 网络: 「网络代理」 (跟随系统 / 手动 / 不使用), the manual proxy
/// address and how a site is reached right now. Same look as the other
/// settings rows.
class NetworkProxySettings extends StatefulWidget {
  const new({super.key, this.probe});

  /// Site used for 「当前连接方式」 (tests pass their own).
  final Uri? probe;

  @override
  State<NetworkProxySettings> createState() => _NetworkProxySettingsState();
}

class _NetworkProxySettingsState extends State<NetworkProxySettings> {
  late final manual = TextEditingController(text: stows.mnoteProxyManual.value);
  String? manualError;
  String? status;
  var checking = false;

  Uri get _probe =>
      widget.probe ??
      Uri.parse(
        stows.url.value.isNotEmpty ? stows.url.value : 'https://github.com',
      );

  @override
  void initState() {
    super.initState();
    stows.mnoteProxyMode.addListener(_changed);
    _check();
  }

  @override
  void dispose() {
    stows.mnoteProxyMode.removeListener(_changed);
    manual.dispose();
    super.dispose();
  }

  void _changed() {
    Net.reset();
    _check();
  }

  Future<void> _check() async {
    setState(() => checking = true);
    final s = await Net.describe(_probe);
    if (!mounted) return;
    setState(() {
      status = s;
      checking = false;
    });
  }

  void _saveManual(String v) {
    final err = Net.checkManual(v);
    setState(() => manualError = err);
    if (err != null) return;
    stows.mnoteProxyManual.value = Net.normalizeManual(v);
    Net.reset();
    _check();
  }

  @override
  Widget build(BuildContext context) {
    final mode =
        ProxyMode.values[stows.mnoteProxyMode.value.clamp(
          0,
          ProxyMode.values.length - 1,
        )];
    return Column(
      key: const ValueKey('net-settings'),
      children: [
        SettingsSelection(
          key: const ValueKey('net-mode'),
          title: '网络代理',
          subtitle: switch (mode) {
            ProxyMode.system => '跟随系统（Windows 代理 / PAC、安卓 Wi-Fi 代理）',
            ProxyMode.manual =>
              '手动：${stows.mnoteProxyManual.value.isEmpty ? '未填写' : stows.mnoteProxyManual.value}',
            ProxyMode.none => '不使用代理，直接连接',
          },
          iconBuilder: (i) => switch (ProxyMode.values[i.clamp(0, 2)]) {
            ProxyMode.system => Icons.settings_ethernet,
            ProxyMode.manual => Icons.edit_outlined,
            ProxyMode.none => Icons.public_off_outlined,
          },
          pref: stows.mnoteProxyMode,
          afterChange: (_) => setState(() {}),
          optionsWidth: 60,
          options: const [
            ToggleButtonsOption(
              0,
              Icon(Icons.settings_ethernet, semanticLabel: '跟随系统'),
            ),
            ToggleButtonsOption(
              1,
              Icon(Icons.edit_outlined, semanticLabel: '手动'),
            ),
            ToggleButtonsOption(
              2,
              Icon(Icons.public_off_outlined, semanticLabel: '不使用代理'),
            ),
          ],
        ),
        if (mode == ProxyMode.manual)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              vertical: 4,
              horizontal: 16,
            ),
            leading: const Icon(Icons.dns_outlined),
            title: const Text('代理地址', style: TextStyle(fontSize: 18)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextField(
                key: const ValueKey('net-manual'),
                controller: manual,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'proxy.example.com:8080',
                  errorText: manualError,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: _saveManual,
                onTapOutside: (_) => _saveManual(manual.text),
              ),
            ),
          ),
        ListTile(
          key: const ValueKey('net-status'),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 4,
            horizontal: 16,
          ),
          leading: const Icon(Icons.wifi_tethering),
          title: const Text('当前连接方式', style: TextStyle(fontSize: 18)),
          subtitle: Text(
            checking ? '正在检测…' : '访问 ${_probe.host}：${status ?? ''}',
            style: const TextStyle(fontSize: 13),
          ),
          trailing: TextButton(
            key: const ValueKey('net-recheck'),
            onPressed: checking
                ? null
                : () {
                    Net.reset();
                    _check();
                  },
            child: const Text('重新检测'),
          ),
        ),
      ],
    );
  }
}
