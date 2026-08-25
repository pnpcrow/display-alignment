/// 템플릿 관리 페이지 — 저장/목록/적용 가능성 판정/활성화.
library;

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/template_match.dart';
import '../i18n.dart';

class TemplatesPage extends StatelessWidget {
  const TemplatesPage({
    super.key,
    required this.state,
    required this.onMessage,
  });

  final AppState state;
  final void Function(String) onMessage;

  String get _lang => state.settings.language;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                    Text(tr('tpl.title', _lang),
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(tr('tpl.subtitle', _lang),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: () => _promptSave(context),
                icon: const Icon(Icons.save_outlined),
                label: Text(tr('tpl.save', _lang)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: state.templates.isEmpty
                ? Center(
                    child: Text(tr('tpl.empty', _lang),
                        style: Theme.of(context).textTheme.bodyLarge),
                  )
                : ListView.separated(
                    itemCount: state.templates.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) =>
                        _templateCard(context, state.templates[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _promptSave(BuildContext context) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('tpl.save', _lang)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('tpl.saveName', _lang),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('tpl.cancel', _lang)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(tr('tpl.saveOk', _lang)),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await state.saveTemplate(name);
    onMessage(tr('msg.templateSaved', _lang));
  }

  Widget _templateCard(BuildContext context, LayoutTemplate t) {
    final scheme = Theme.of(context).colorScheme;
    final match = state.matchFor(t);
    final isActive = state.settings.activeTemplateId == t.id;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              isActive ? Icons.push_pin : Icons.grid_view_outlined,
              color: isActive ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(t.name,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 8),
                      _badge(scheme, tr('tpl.active', _lang), scheme.primary),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    '${tr('tpl.monitors', _lang, {'n': t.monitors.length.toString()})}'
                    ' · ${_matchLabel(match.kind)}',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t.monitors.map((m) => m.displayName).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: match.canApply && !state.busy
                  ? () async {
                      final ok = await state.applyTemplate(t);
                      if (!ok) onMessage(state.lastMessage ?? '');
                    }
                  : null,
              child: Text(tr('tpl.apply', _lang)),
            ),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'activate',
                  child: Text(isActive
                      ? tr('tpl.deactivate', _lang)
                      : tr('tpl.activate', _lang)),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(tr('tpl.delete', _lang)),
                ),
              ],
              onSelected: (value) async {
                switch (value) {
                  case 'activate':
                    await state.activateTemplate(
                        isActive ? null : t.id);
                  case 'delete':
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        content: Text(tr('tpl.deleteConfirm', _lang,
                            {'name': t.name})),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: Text(tr('tpl.cancel', _lang)),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: Text(tr('tpl.delete', _lang)),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await state.deleteTemplate(t.id);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  String _matchLabel(MatchKind kind) => switch (kind) {
        MatchKind.exact => tr('tpl.match.exact', _lang),
        MatchKind.subset => tr('tpl.match.subset', _lang),
        MatchKind.none => tr('tpl.match.none', _lang),
        MatchKind.ambiguous => tr('tpl.match.ambiguous', _lang),
      };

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
