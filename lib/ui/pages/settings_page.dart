/// 설정 페이지 — 자동 복원/알림/자동 시작/언어.
library;

import 'package:flutter/material.dart';
import 'package:launch_at_startup/launch_at_startup.dart';

import '../../core/app_state.dart';
import '../i18n.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.state, required this.onMessage});

  final AppState state;
  final void Function(String) onMessage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final lang = s.displayLang;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(tr('set.title', lang),
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _section(
          scheme,
          Icons.auto_fix_high_outlined,
          tr('set.autoRestore', lang),
          tr('set.autoRestoreDesc', lang),
          s.settings.autoRestore,
          (v) => s.updateSettings(
              s.settings.copyWith(autoRestore: v)),
        ),
        _section(
          scheme,
          Icons.restart_alt,
          tr('set.startupRestore', lang),
          tr('set.startupRestoreDesc', lang),
          s.settings.startupRestore,
          (v) => s.updateSettings(
              s.settings.copyWith(startupRestore: v)),
        ),
        _section(
          scheme,
          Icons.notifications_outlined,
          tr('set.notify', lang),
          tr('set.notifyDesc', lang),
          s.settings.notifyOnRestore,
          (v) => s.updateSettings(
              s.settings.copyWith(notifyOnRestore: v)),
        ),
        FutureBuilder<bool>(
          future: LaunchAtStartup.instance.isEnabled(),
          builder: (context, snapshot) => _section(
            scheme,
            Icons.power_settings_new,
            tr('set.startup', lang),
            tr('set.startupDesc', lang),
            snapshot.data ?? false,
            (v) async {
              if (v) {
                await LaunchAtStartup.instance.enable();
              } else {
                await LaunchAtStartup.instance.disable();
              }
              setState(() {});
            },
          ),
        ),
        if (s.activeTemplate != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.tonalIcon(
              onPressed: s.settings.autoRestore && !s.busy
                  ? () async {
                      final ok = await s.applyTemplate(s.activeTemplate!);
                      if (!ok) widget.onMessage(s.lastMessage ?? '');
                    }
                  : null,
              icon: const Icon(Icons.restore),
              label: Text(tr('set.restoreNow', lang)),
            ),
          ),
        const SizedBox(height: 16),
        Text(tr('set.theme', lang),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
              value: 'system',
              icon: const Icon(Icons.brightness_auto_outlined),
              label: Text(tr('set.theme.system', lang)),
            ),
            ButtonSegment(
              value: 'light',
              icon: const Icon(Icons.light_mode_outlined),
              label: Text(tr('set.theme.light', lang)),
            ),
            ButtonSegment(
              value: 'dark',
              icon: const Icon(Icons.dark_mode_outlined),
              label: Text(tr('set.theme.dark', lang)),
            ),
          ],
          selected: {s.settings.themeMode},
          onSelectionChanged: (sel) => s.updateSettings(
              s.settings.copyWith(themeMode: sel.first)),
        ),
        const SizedBox(height: 16),
        Text(tr('set.language', lang),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
                value: 'system', label: Text(tr('set.lang.system', lang))),
            const ButtonSegment(value: 'ko', label: Text('한국어')),
            const ButtonSegment(value: 'en', label: Text('English')),
          ],
          // 선택 표기는 '설정값' 기준 — system이면 system이 선택돼 보인다.
          selected: {s.settings.language},
          onSelectionChanged: (sel) =>
              s.updateSettings(s.settings.copyWith(language: sel.first)),
        ),
        const SizedBox(height: 24),
        TextButton(
          onPressed: () => showAboutDialog(
            context: context,
            applicationName: tr('app.title', lang),
            applicationVersion: '0.2.0',
            applicationIcon: Icon(Icons.grid_view_rounded,
                color: scheme.primary, size: 32),
            children: [Text(tr('set.aboutBody', lang))],
          ),
          child: Text(tr('set.about', lang)),
        ),
      ],
    );
  }

  Widget _section(ColorScheme scheme, IconData icon, String title,
      String subtitle, bool value, ValueChanged<bool> onChanged) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: SwitchListTile(
        secondary: Icon(icon, color: scheme.primary),
        title: Text(title),
        subtitle: Text(subtitle,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
