/// 대시보드 — 현재 배치 캔버스 + 적용/되돌리기 컨트롤.
library;

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../i18n.dart';
import '../widgets/monitor_canvas.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.state, required this.onMessage});

  final AppState state;
  final void Function(String) onMessage;

  String get _lang => state.displayLang;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final monitors = [
      for (var i = 0; i < state.canvasTargets.length; i++)
        CanvasMonitor(
          target: state.canvasTargets[i],
          number: i + 1,
          displayName: state.monitors
                  .where((m) =>
                      m.identity.identityKey == state.canvasTargets[i].identityKey)
                  .firstOrNull
                  ?.displayName ??
              '',
          identityReliable: state.monitors
                  .where((m) =>
                      m.identity.identityKey == state.canvasTargets[i].identityKey)
                  .firstOrNull
                  ?.identity
                  .reliable ??
              false,
          fallbackKey: state.monitors
                  .where((m) =>
                      m.identity.identityKey == state.canvasTargets[i].identityKey)
                  .firstOrNull
                  ?.identity
                  .fallbackKey,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, scheme),
          const SizedBox(height: 8),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: MonitorCanvas(
                monitors: monitors,
                selectedKey: state.selectedKey,
                onSelect: state.select,
                onMove: state.moveTarget,
                onRotate: state.rotateTarget,
                onSetPrimary: state.setPrimary,
                onApply: () async {
                  final ok = await state.applyCanvas();
                  onMessage(ok
                      ? tr('msg.applied', _lang)
                      : '${tr("msg.applyFailed", _lang)}: ${state.lastMessage ?? ""}');
                },
                wallpaper: state.wallpaperPreview,
                lang: _lang,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _footer(context, scheme, monitors.length),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, ColorScheme scheme) {
    // 좁은 창·영문 라벨에서도 버튼이 넘치지 않게 Flexible+Wrap으로 줄바꿈.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('dash.title', _lang),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(
                tr('dash.subtitle', _lang),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: () async {
                  await state.refresh();
                },
                icon: const Icon(Icons.refresh),
                label: Text(tr('dash.refresh', _lang)),
              ),
              TextButton.icon(
                onPressed: state.isDirty ? state.revertCanvas : null,
                icon: const Icon(Icons.restart_alt_outlined),
                label: Text(tr('dash.revert', _lang)),
              ),
              TextButton.icon(
                onPressed: state.canUndo
                    ? () async {
                        final ok = await state.undoApply();
                        onMessage(ok
                            ? '이전 상태로 되돌렸습니다'
                            : '${tr("msg.applyFailed", _lang)}: ${state.lastMessage ?? ""}');
                      }
                    : null,
                icon: const Icon(Icons.undo),
                label: Text(tr('dash.undo', _lang)),
              ),
              FilledButton.icon(
                onPressed: (state.isDirty && !state.busy)
                    ? () async {
                        final ok = await state.applyCanvas();
                        onMessage(ok
                            ? tr('msg.applied', _lang)
                            : '${tr("msg.applyFailed", _lang)}: ${state.lastMessage ?? ""}');
                      }
                    : null,
                icon: const Icon(Icons.check),
                label: Text(tr('dash.apply', _lang)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context, ColorScheme scheme, int count) {
    final selectedNumber = state.selectedKey == null
        ? null
        : state.canvasTargets.indexWhere(
                (t) => t.identityKey == state.selectedKey) +
            1;
    final selectedName = state.selectedKey == null
        ? null
        : state.monitors
            .where((m) => m.identity.identityKey == state.selectedKey)
            .firstOrNull
            ?.displayName;

    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Chip(
          avatar: Icon(Icons.monitor, size: 18, color: scheme.primary),
          label:
              Text(tr('dash.monitorCount', _lang, {'n': count.toString()})),
          visualDensity: VisualDensity.compact,
        ),
        if (state.activeTemplate != null && state.settings.autoRestore)
          Chip(
            avatar: Icon(Icons.auto_fix_high_outlined,
                size: 18, color: scheme.primary),
            label: Text(tr('dash.autoTemplate', _lang,
                {'name': state.activeTemplate!.name})),
            visualDensity: VisualDensity.compact,
          ),
        if (state.watchdogDisabled)
          ActionChip(
            avatar: Icon(Icons.pause_circle_outline,
                size: 18, color: scheme.error),
            label: Text(tr('dash.watchdogDisabled', _lang)),
            visualDensity: VisualDensity.compact,
            onPressed: state.resumeWatchdog,
          ),
        if (selectedNumber != null)
          Chip(
            avatar: Icon(Icons.select_all, size: 18, color: scheme.primary),
            label: Text(tr('dash.selected', _lang, {
              'n': selectedNumber.toString(),
              'name': selectedName ?? '',
            })),
            visualDensity: VisualDensity.compact,
          )
        else
          Text(
            tr('dash.noneSelected', _lang),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant),
          ),
        if (state.isDirty)
          Chip(
            avatar: Icon(Icons.edit, size: 18, color: scheme.tertiary),
            label: Text(tr('dash.dirty', _lang)),
            visualDensity: VisualDensity.compact,
          )
        else
          Chip(
            avatar: Icon(Icons.check_circle,
                size: 18, color: scheme.primaryFixedDim),
            label: Text(tr('dash.clean', _lang)),
            visualDensity: VisualDensity.compact,
          ),
        if (state.anyUnreliableIdentity)
          Chip(
            avatar: Icon(Icons.warning, size: 18, color: scheme.error),
            label: Text(tr('dash.unreliableWarn', _lang)),
            visualDensity: VisualDensity.compact,
          ),
        const SizedBox(width: 8),
        Text(
          tr('dash.keys.help', _lang),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
