/// 정렬 기록 페이지 — 언제 어떤 정렬이 작동했는지 로그 표시.
library;

import 'package:flutter/material.dart';

import '../../core/alignment_log.dart';
import '../../core/app_state.dart';
import '../i18n.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.state, required this.onMessage});

  final AppState state;
  final void Function(String) onMessage;

  String get _lang => state.settings.language;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = state.logEntries;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('hist.title', _lang),
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      tr('hist.subtitle', _lang),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (entries.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        content: Text(tr('hist.clearConfirm', _lang)),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: Text(tr('tpl.cancel', _lang)),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: Text(tr('hist.clear', _lang)),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await state.clearLog();
                      onMessage(tr('hist.cleared', _lang));
                    }
                  },
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: Text(tr('hist.clear', _lang)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(tr('hist.empty', _lang),
                        style: Theme.of(context).textTheme.bodyLarge),
                  )
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) =>
                        _entryCard(context, entries[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _entryCard(BuildContext context, AlignmentLogEntry e) {
    final scheme = Theme.of(context).colorScheme;
    final ok = e.success;
    final icon = switch (e.kind) {
      AlignmentLogKind.manualApply => Icons.edit,
      AlignmentLogKind.templateApply => Icons.playlist_play,
      AlignmentLogKind.autoRestore => Icons.auto_fix_high,
      AlignmentLogKind.undo => Icons.undo,
    };
    final kindLabel = switch (e.kind) {
      AlignmentLogKind.manualApply => tr('hist.kind.manualApply', _lang),
      AlignmentLogKind.templateApply => tr('hist.kind.templateApply', _lang),
      AlignmentLogKind.autoRestore => tr('hist.kind.autoRestore', _lang),
      AlignmentLogKind.undo => tr('hist.kind.undo', _lang),
    };
    final time =
        '${e.at.year}-${_two(e.at.month)}-${_two(e.at.day)} '
        '${_two(e.at.hour)}:${_two(e.at.minute)}:${_two(e.at.second)}';
    final triggerLabel = e.trigger == null
        ? null
        : tr('hist.trigger.${e.trigger}', _lang);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? icon : Icons.error_outline,
              color: ok ? scheme.primary : scheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(
                        e.templateName == null
                            ? kindLabel
                            : '$kindLabel · ${e.templateName}',
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _badge(scheme,
                        ok ? tr('hist.success', _lang) : tr('hist.failure', _lang),
                        ok ? scheme.primary : scheme.error),
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    [
                      time,
                      ?triggerLabel,
                      tr('hist.monitors', _lang, {'n': e.monitorCount.toString()}),
                    ].join(' · '),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (e.error != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      e.error!,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: scheme.error),
                    ),
                  ],
                  if (e.changes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    for (final c in e.changes)
                      Text(
                        c,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  Widget _badge(ColorScheme scheme, String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}
