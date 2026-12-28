/// 트레이 아이콘 + 창 닫힘 → 트레이 숨김 처리.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../ui/i18n.dart';
import 'app_state.dart';

class AppTrayController with TrayListener, WindowListener {
  AppTrayController(this._state);

  final AppState _state;
  String? _iconPath;
  StreamSubscription<String>? _eventSub;
  bool _disposed = false;

  Future<void> init() async {
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    _iconPath = await _materializeIcon();
    if (_iconPath != null) {
      await TrayManager.instance.setIcon(_iconPath!);
    }
    TrayManager.instance.addListener(this);
    await _rebuildMenu();

    // 외부 정상 종료 요청(RS Installer 업데이트 등)을 받으면 트레이를 정리하고 종료한다.
    _eventSub = _state.backend.displayEvents.listen((kind) async {
      if (kind == 'external-close') {
        await disposeAsync();
        await windowManager.destroy();
      }
    });

    // 설정 변경 시 메뉴 갱신.
    _state.addListener(_onStateChanged);
  }

  String get _lang => _state.displayLang;

  Future<void> _rebuildMenu() async {
    await TrayManager.instance.setToolTip(tr('app.title', _lang));
    await TrayManager.instance.setContextMenu(Menu(items: [
      MenuItem(key: 'open', label: tr('tray.open', _lang)),
      MenuItem(key: 'restore', label: tr('tray.restore', _lang)),
      MenuItem.checkbox(
        key: 'autoRestore',
        label: tr('tray.autoRestore', _lang),
        checked: _state.settings.autoRestore,
      ),
      MenuItem.separator(),
      MenuItem.checkbox(
        key: 'sizeOverlay',
        label: tr('tray.sizeOverlay', _lang),
        checked: _state.settings.windowTools.sizeOverlayEnabled,
      ),
      MenuItem.checkbox(
        key: 'magneticSnap',
        label: tr('tray.magneticSnap', _lang),
        checked: _state.settings.windowTools.magneticSnapEnabled,
      ),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: tr('tray.quit', _lang)),
    ]));
  }

  void _onStateChanged() {
    // 자동 복원 토글 반영(체크 상태).
    _rebuildMenu();
  }

  /// 에셋 아이콘을 실제 파일로 꺼내 절대 경로를 넘긴다(트레이 네이티브 요구).
  Future<String?> _materializeIcon() async {
    try {
      final data = await rootBundle.load('assets/app_icon.ico');
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}\\app_icon.ico');
      await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  @override
  void onTrayIconMouseDown() => windowManager.show();

  @override
  void onTrayIconRightMouseDown() => TrayManager.instance.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'open':
        await windowManager.show();
      case 'restore':
        final t = _state.activeTemplate;
        if (t != null) await _state.applyTemplate(t);
      case 'autoRestore':
        await _state.updateSettings(_state.settings
            .copyWith(autoRestore: !_state.settings.autoRestore));
        await _rebuildMenu();
      case 'sizeOverlay':
        final wt = _state.settings.windowTools;
        await _state.updateWindowTools(
            wt.copyWith(sizeOverlayEnabled: !wt.sizeOverlayEnabled));
        await _rebuildMenu();
      case 'magneticSnap':
        final wt = _state.settings.windowTools;
        await _state.updateWindowTools(
            wt.copyWith(magneticSnapEnabled: !wt.magneticSnapEnabled));
        await _rebuildMenu();
      case 'quit':
        await disposeAsync();
        await windowManager.destroy();
    }
  }

  @override
  void onWindowClose() async {
    await windowManager.hide();
  }

  Future<void> disposeAsync() async {
    if (_disposed) return;
    _disposed = true;
    await _eventSub?.cancel();
    _eventSub = null;
    _state.removeListener(_onStateChanged);
    TrayManager.instance.removeListener(this);
    windowManager.removeListener(this);
    await TrayManager.instance.destroy();
  }
}
