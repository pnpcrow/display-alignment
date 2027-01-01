/// 창 도구 페이지 — 창 크기 프리셋 오버레이(안 A) + 실시간 자석 창 스냅(S2) 설정.
library;

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/window_tools_models.dart';
import '../i18n.dart';

class WindowToolsPage extends StatelessWidget {
  const WindowToolsPage({
    super.key,
    required this.state,
    required this.onMessage,
  });

  final AppState state;
  final void Function(String) onMessage;

  String get _lang => state.displayLang;
  WindowToolsSettings get _wt => state.settings.windowTools;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('wt.title', _lang),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 2),
          Text(
            tr('wt.subtitle', _lang),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 860;
              final overlayCard = _buildOverlayCard(context, scheme);
              final snapCard = _buildSnapCard(context, scheme);
              if (twoCol) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: overlayCard),
                    const SizedBox(width: 14),
                    Expanded(child: snapCard),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  overlayCard,
                  const SizedBox(height: 14),
                  snapCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayCard(BuildContext context, ColorScheme scheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.web_asset_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('wt.overlayTitle', _lang),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Switch(
                  key: const Key('switch_size_overlay'),
                  value: _wt.sizeOverlayEnabled,
                  onChanged: (v) =>
                      state.updateWindowTools(_wt.copyWith(sizeOverlayEnabled: v)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr('wt.overlayDesc', _lang),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _infoPill(scheme, tr('wt.specStyle', _lang)),
                _infoPill(scheme, tr('wt.specBounds', _lang)),
                _infoPill(scheme, tr('wt.specHotkey', _lang)),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('wt.presetsTitle', _lang),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  onPressed: () => state.updateWindowTools(
                    _wt.copyWith(presets: kDefaultWindowPresets),
                  ),
                  child: Text(tr('wt.resetPresets', _lang)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _buildSortToolbar(context, scheme),
            const SizedBox(height: 8),
            _buildPresetList(context, scheme),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('btn_add_preset'),
                  onPressed: () => _showPresetDialog(context),
                  icon: const Icon(Icons.add),
                  label: Text(tr('wt.addPreset', _lang)),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await state.addPresetFromActiveWindow();
                    if (!ok) {
                      onMessage(tr('wt.captureFailed', _lang));
                    } else {
                      final added = state.settings.windowTools.presets.last;
                      onMessage(tr('wt.presetAdded', _lang, {
                        'w': added.width.toString(),
                        'h': added.height.toString(),
                      }));
                    }
                  },
                  icon: const Icon(Icons.crop_free),
                  label: Text(tr('wt.captureActive', _lang)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSortToolbar(BuildContext context, ColorScheme scheme) {
    final isCustom = _wt.presetSortMode == PresetSortMode.custom;
    return Row(
      children: [
        Icon(Icons.swap_vert, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          tr('wt.sortLabel', _lang),
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<PresetSortMode>(
              key: const Key('dropdown_preset_sort'),
              value: _wt.presetSortMode,
              isDense: true,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
              items: [
                for (final mode in PresetSortMode.values)
                  DropdownMenuItem<PresetSortMode>(
                    value: mode,
                    child: Text(tr('wt.sort.${mode.name}', _lang)),
                  ),
              ],
              onChanged: (mode) {
                if (mode == null || mode == _wt.presetSortMode) return;
                state.updateWindowTools(_wt.copyWith(presetSortMode: mode));
              },
            ),
          ),
        ),
        if (isCustom) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('wt.reorderHint', _lang),
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPresetList(BuildContext context, ColorScheme scheme) {
    final displayPresets = _wt.effectivePresets;
    final isCustom = _wt.presetSortMode == PresetSortMode.custom;
    if (!isCustom) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < displayPresets.length; i++)
            _presetTile(
              context,
              scheme,
              displayPresets[i],
              i,
              totalCount: displayPresets.length,
              isCustomOrder: false,
            ),
        ],
      );
    }

    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: displayPresets.length,
      proxyDecorator: (child, index, animation) =>
          Material(color: Colors.transparent, child: child),
      onReorderItem: (oldIndex, newIndex) {
        state.updateWindowTools(
          _wt.copyWith(
            presets: moveWindowPreset(_wt.presets, oldIndex, newIndex),
          ),
        );
      },
      itemBuilder: (context, index) => _presetTile(
        context,
        scheme,
        displayPresets[index],
        index,
        totalCount: displayPresets.length,
        isCustomOrder: true,
      ),
    );
  }

  Widget _presetTile(
    BuildContext context,
    ColorScheme scheme,
    WindowSizePreset preset,
    int index, {
    required int totalCount,
    required bool isCustomOrder,
  }) {
    final isTall = preset.height > preset.width;
    return Container(
      key: ValueKey('preset_${preset.id}'),
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          if (isCustomOrder)
            ReorderableDragStartListener(
              index: index,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.drag_indicator,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          SizedBox(
            width: 34,
            height: 26,
            child: Center(
              child: Container(
                width: isTall ? 18 : 32,
                height: isTall ? 24 : 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: scheme.primary, width: 1.2),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    preset.aspectLabel,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${preset.width} × ${preset.height}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                if (preset.label.isNotEmpty)
                  Text(
                    preset.label,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (isCustomOrder) ...[
            IconButton(
              key: Key('btn_preset_up_${preset.id}'),
              tooltip: tr('wt.moveUp', _lang),
              icon: const Icon(Icons.keyboard_arrow_up, size: 18),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: index <= 0
                  ? null
                  : () => state.updateWindowTools(
                        _wt.copyWith(
                          presets:
                              moveWindowPreset(_wt.presets, index, index - 1),
                        ),
                      ),
            ),
            IconButton(
              key: Key('btn_preset_down_${preset.id}'),
              tooltip: tr('wt.moveDown', _lang),
              icon: const Icon(Icons.keyboard_arrow_down, size: 18),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              onPressed: index >= totalCount - 1
                  ? null
                  : () => state.updateWindowTools(
                        _wt.copyWith(
                          presets:
                              moveWindowPreset(_wt.presets, index, index + 1),
                        ),
                      ),
            ),
          ],
          IconButton(
            key: Key('btn_preset_edit_${preset.id}'),
            tooltip: tr('wt.editPreset', _lang),
            icon: const Icon(Icons.edit_outlined, size: 18),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            onPressed: () => _showPresetDialog(context, existing: preset),
          ),
          IconButton(
            key: Key('btn_preset_delete_${preset.id}'),
            tooltip: tr('wt.deletePreset', _lang),
            icon: const Icon(Icons.delete_outline, size: 18),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            onPressed: _wt.presets.length <= 1
                ? null
                : () {
                    final next =
                        _wt.presets.where((p) => p.id != preset.id).toList();
                    state.updateWindowTools(_wt.copyWith(presets: next));
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildSnapCard(BuildContext context, ColorScheme scheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.align_horizontal_left_rounded, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('wt.snapTitle', _lang),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Switch(
                  key: const Key('switch_magnetic_snap'),
                  value: _wt.magneticSnapEnabled,
                  onChanged: (v) => state
                      .updateWindowTools(_wt.copyWith(magneticSnapEnabled: v)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr('wt.snapDesc', _lang),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const Divider(height: 24),
            _sliderTile(
              context,
              scheme,
              label: tr('wt.threshold', _lang),
              valueText: '${_wt.snapThresholdPx} px',
              value: _wt.snapThresholdPx.toDouble(),
              min: 8,
              max: 32,
              divisions: 24,
              onChanged: (v) => state.updateWindowTools(
                _wt.copyWith(snapThresholdPx: v.round()),
              ),
            ),
            const SizedBox(height: 8),
            _sliderTile(
              context,
              scheme,
              label: tr('wt.gap', _lang),
              valueText: _wt.windowGapPx == 0
                  ? tr('wt.gapExact', _lang)
                  : '${_wt.windowGapPx} px',
              value: _wt.windowGapPx.toDouble(),
              min: 0,
              max: 16,
              divisions: 16,
              onChanged: (v) => state.updateWindowTools(
                _wt.copyWith(windowGapPx: v.round()),
              ),
            ),
            const SizedBox(height: 8),
            _switchSubTile(
              context,
              scheme,
              title: tr('wt.snapWindows', _lang),
              subtitle: tr('wt.snapWindowsDesc', _lang),
              value: _wt.snapToWindows,
              onChanged: (v) =>
                  state.updateWindowTools(_wt.copyWith(snapToWindows: v)),
            ),
            _switchSubTile(
              context,
              scheme,
              title: tr('wt.snapMonitors', _lang),
              subtitle: tr('wt.snapMonitorsDesc', _lang),
              value: _wt.snapToMonitors,
              onChanged: (v) =>
                  state.updateWindowTools(_wt.copyWith(snapToMonitors: v)),
            ),
            _switchSubTile(
              context,
              scheme,
              title: tr('wt.altBypass', _lang),
              subtitle: tr('wt.altBypassDesc', _lang),
              value: _wt.altBypass,
              onChanged: (v) =>
                  state.updateWindowTools(_wt.copyWith(altBypass: v)),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('wt.excludeTitle', _lang),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr('wt.excludeDesc', _lang),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _showAddExcludedAppDialog(context),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(tr('wt.excludeAdd', _lang)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_wt.excludedExecutables.isEmpty)
              Text(
                tr('wt.excludeEmpty', _lang),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final exe in _wt.excludedExecutables)
                    InputChip(
                      label: Text(exe),
                      onDeleted: () {
                        final next = [..._wt.excludedExecutables]..remove(exe);
                        state.updateWindowTools(
                          _wt.copyWith(excludedExecutables: next),
                        );
                      },
                    ),
                ],
              ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: scheme.tertiary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('wt.uipiNote', _lang),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sliderTile(
    BuildContext context,
    ColorScheme scheme, {
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
              Text(
                valueText,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _switchSubTile(
    BuildContext context,
    ColorScheme scheme, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
      subtitle: Text(
        subtitle,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _infoPill(ColorScheme scheme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }

  Future<void> _showPresetDialog(
    BuildContext context, {
    WindowSizePreset? existing,
  }) async {
    final saved = await showDialog<WindowSizePreset>(
      context: context,
      builder: (_) => _PresetEditorDialog(
        lang: _lang,
        existing: existing,
      ),
    );
    if (saved == null) return;
    final next = [..._wt.presets];
    if (existing != null) {
      final idx = next.indexWhere((p) => p.id == existing.id);
      if (idx >= 0) {
        next[idx] = saved;
      } else {
        next.add(saved);
      }
    } else {
      next.add(saved);
    }
    await state.updateWindowTools(_wt.copyWith(presets: next));
  }

  Future<void> _showAddExcludedAppDialog(BuildContext context) async {
    final running = await state.fetchRunningExecutables();
    if (!context.mounted) return;
    final ctrl = TextEditingController();
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('wt.excludeDialogTitle', _lang)),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: tr('wt.excludeManual', _lang),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (running.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  tr('wt.runningApps', _lang),
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final exe in running)
                        ListTile(
                          dense: true,
                          title: Text(exe),
                          onTap: () => Navigator.pop(ctx, exe),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('tpl.cancel', _lang)),
          ),
          FilledButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(ctx, text);
            },
            child: Text(tr('wt.excludeAdd', _lang)),
          ),
        ],
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    final lower = chosen.toLowerCase();
    if (_wt.excludedExecutables.any((e) => e.toLowerCase() == lower)) return;
    await state.updateWindowTools(
      _wt.copyWith(excludedExecutables: [..._wt.excludedExecutables, chosen]),
    );
  }
}

enum _PresetAxis { width, height }

class _PresetEditorDialog extends StatefulWidget {
  const _PresetEditorDialog({
    required this.lang,
    this.existing,
  });

  final String lang;
  final WindowSizePreset? existing;

  @override
  State<_PresetEditorDialog> createState() => _PresetEditorDialogState();
}

class _PresetEditorDialogState extends State<_PresetEditorDialog> {
  late final TextEditingController _wCtrl;
  late final TextEditingController _hCtrl;
  late final TextEditingController _labelCtrl;
  late final TextEditingController _ratioWCtrl;
  late final TextEditingController _ratioHCtrl;

  String _ratioId = 'none';
  _PresetAxis? _driverAxis;
  bool _syncing = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _wCtrl = TextEditingController(
      text: existing != null ? existing.width.toString() : '',
    );
    _hCtrl = TextEditingController(
      text: existing != null ? existing.height.toString() : '',
    );
    _labelCtrl = TextEditingController(text: existing?.label ?? '');
    _ratioWCtrl = TextEditingController();
    _ratioHCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _wCtrl.dispose();
    _hCtrl.dispose();
    _labelCtrl.dispose();
    _ratioWCtrl.dispose();
    _ratioHCtrl.dispose();
    super.dispose();
  }

  (double, double)? _activeRatio() {
    if (_ratioId == 'none') return null;
    if (_ratioId == 'custom') {
      final rw = double.tryParse(_ratioWCtrl.text.trim());
      final rh = double.tryParse(_ratioHCtrl.text.trim());
      if (rw == null ||
          rh == null ||
          rw <= 0 ||
          rh <= 0 ||
          !rw.isFinite ||
          !rh.isFinite) {
        return null;
      }
      return (rw, rh);
    }
    for (final opt in kPresetAspectRatioOptions) {
      if (opt.id == _ratioId && opt.ratioW != null && opt.ratioH != null) {
        return (opt.ratioW!, opt.ratioH!);
      }
    }
    return null;
  }

  void _setControllerText(TextEditingController ctrl, String value) {
    _syncing = true;
    try {
      ctrl.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    } finally {
      _syncing = false;
    }
  }

  void _onWidthChanged(String raw) {
    if (_syncing) return;
    _driverAxis = _PresetAxis.width;
    if (_errorText != null) setState(() => _errorText = null);
    final ratio = _activeRatio();
    if (ratio == null) return;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      _setControllerText(_hCtrl, '');
      return;
    }
    final w = int.tryParse(trimmed);
    if (w == null || w <= 0) return;
    final computedH = computeHeightFromAspectRatio(
      width: w,
      ratioW: ratio.$1,
      ratioH: ratio.$2,
    );
    if (computedH != null) {
      _setControllerText(_hCtrl, computedH.toString());
    }
  }

  void _onHeightChanged(String raw) {
    if (_syncing) return;
    _driverAxis = _PresetAxis.height;
    if (_errorText != null) setState(() => _errorText = null);
    final ratio = _activeRatio();
    if (ratio == null) return;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      _setControllerText(_wCtrl, '');
      return;
    }
    final h = int.tryParse(trimmed);
    if (h == null || h <= 0) return;
    final computedW = computeWidthFromAspectRatio(
      height: h,
      ratioW: ratio.$1,
      ratioH: ratio.$2,
    );
    if (computedW != null) {
      _setControllerText(_wCtrl, computedW.toString());
    }
  }

  void _recalculateFromRatioChange() {
    final ratio = _activeRatio();
    if (ratio == null) return;
    final wText = _wCtrl.text.trim();
    final hText = _hCtrl.text.trim();
    final w = int.tryParse(wText);
    final h = int.tryParse(hText);

    if (_driverAxis == _PresetAxis.width && w != null && w > 0) {
      final computedH = computeHeightFromAspectRatio(
        width: w,
        ratioW: ratio.$1,
        ratioH: ratio.$2,
      );
      if (computedH != null) {
        _setControllerText(_hCtrl, computedH.toString());
      }
    } else if (_driverAxis == _PresetAxis.height && h != null && h > 0) {
      final computedW = computeWidthFromAspectRatio(
        height: h,
        ratioW: ratio.$1,
        ratioH: ratio.$2,
      );
      if (computedW != null) {
        _setControllerText(_wCtrl, computedW.toString());
      }
    } else if (w != null && w > 0 && hText.isEmpty) {
      _driverAxis = _PresetAxis.width;
      final computedH = computeHeightFromAspectRatio(
        width: w,
        ratioW: ratio.$1,
        ratioH: ratio.$2,
      );
      if (computedH != null) {
        _setControllerText(_hCtrl, computedH.toString());
      }
    } else if (h != null && h > 0 && wText.isEmpty) {
      _driverAxis = _PresetAxis.height;
      final computedW = computeWidthFromAspectRatio(
        height: h,
        ratioW: ratio.$1,
        ratioH: ratio.$2,
      );
      if (computedW != null) {
        _setControllerText(_wCtrl, computedW.toString());
      }
    }
  }

  void _onSave() {
    final lang = widget.lang;
    final ratio = _activeRatio();
    if (_ratioId == 'custom' && ratio == null) {
      setState(() => _errorText = tr('wt.invalidRatio', lang));
      return;
    }

    var w = int.tryParse(_wCtrl.text.trim());
    var h = int.tryParse(_hCtrl.text.trim());
    if (ratio != null) {
      if (w != null && w > 0 && _hCtrl.text.trim().isEmpty) {
        h = computeHeightFromAspectRatio(
          width: w,
          ratioW: ratio.$1,
          ratioH: ratio.$2,
        );
      } else if (h != null && h > 0 && _wCtrl.text.trim().isEmpty) {
        w = computeWidthFromAspectRatio(
          height: h,
          ratioW: ratio.$1,
          ratioH: ratio.$2,
        );
      }
    }

    if (w == null || h == null || w < 200 || w > 16384 || h < 200 || h > 16384) {
      setState(() => _errorText = tr('wt.invalidSize', lang));
      return;
    }

    final preset = WindowSizePreset(
      id: widget.existing?.id ?? 'p_${DateTime.now().microsecondsSinceEpoch}',
      label: _labelCtrl.text.trim(),
      width: w,
      height: h,
    );
    Navigator.pop(context, preset);
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    final scheme = Theme.of(context).colorScheme;
    final ratio = _activeRatio();

    return AlertDialog(
      title: Text(
        widget.existing == null
            ? tr('wt.addPreset', lang)
            : tr('wt.editPreset', lang),
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InputDecorator(
                decoration: InputDecoration(
                  labelText: tr('wt.aspectRatio', lang),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('dropdown_preset_ratio'),
                    value: _ratioId,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      for (final opt in kPresetAspectRatioOptions)
                        DropdownMenuItem<String>(
                          value: opt.id,
                          child: Text(tr(opt.i18nKey, lang)),
                        ),
                    ],
                    onChanged: (nextId) {
                      if (nextId == null) return;
                      setState(() {
                        _ratioId = nextId;
                        _errorText = null;
                        _recalculateFromRatioChange();
                      });
                    },
                  ),
                ),
              ),
              if (_ratioId == 'custom') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('field_preset_ratio_w'),
                        controller: _ratioWCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr('wt.ratioWidth', lang),
                          hintText: '16',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {
                          _errorText = null;
                          _recalculateFromRatioChange();
                        }),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text(':'),
                    ),
                    Expanded(
                      child: TextField(
                        key: const Key('field_preset_ratio_h'),
                        controller: _ratioHCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr('wt.ratioHeight', lang),
                          hintText: '9',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {
                          _errorText = null;
                          _recalculateFromRatioChange();
                        }),
                      ),
                    ),
                  ],
                ),
              ],
              if (_ratioId != 'none') ...[
                const SizedBox(height: 6),
                Text(
                  (_ratioId == 'custom' && ratio == null)
                      ? tr('wt.ratioHintEnterFirst', lang)
                      : tr('wt.ratioHintCalc', lang),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('field_preset_width'),
                      controller: _wCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: tr('wt.width', lang),
                        hintText: '1920',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: _onWidthChanged,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('×'),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('field_preset_height'),
                      controller: _hCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: tr('wt.height', lang),
                        hintText: '1080',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: _onHeightChanged,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('field_preset_label'),
                controller: _labelCtrl,
                decoration: InputDecoration(
                  labelText: tr('wt.label', lang),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('tpl.cancel', lang)),
        ),
        FilledButton(
          key: const Key('btn_save_preset_dialog'),
          onPressed: _onSave,
          child: Text(tr('tpl.saveOk', lang)),
        ),
      ],
    );
  }
}
