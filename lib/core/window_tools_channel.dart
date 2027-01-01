/// Flutter ↔ 네이티브 WindowToolsEngine(MethodChannel) 브리지.
library;

import 'package:flutter/services.dart';

import 'window_tools_models.dart';

typedef ActiveWindowInfo = ({int width, int height, String title, String exeName});

class WindowToolsBridge {
  WindowToolsBridge({this.onSaveCurrentWindowPreset});

  static const _channel = MethodChannel('display_alignment/window_tools');

  /// 네이티브 플라이아웃에서 '+ 현재 창 저장' 클릭 시 호출.
  Future<void> Function(int width, int height, String title)?
      onSaveCurrentWindowPreset;

  bool _bound = false;

  void bind() {
    if (_bound) return;
    _bound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSaveCurrentWindowPreset' && call.arguments is Map) {
        final map = call.arguments as Map;
        final w = (map['width'] as num?)?.round() ?? 0;
        final h = (map['height'] as num?)?.round() ?? 0;
        final title = (map['title'] as String?) ?? '';
        if (w >= 200 && h >= 200 && onSaveCurrentWindowPreset != null) {
          await onSaveCurrentWindowPreset!(w, h, title);
        }
      }
      return null;
    });
  }

  static Map<String, dynamic> buildNativeSyncPayload({
    required WindowToolsSettings settings,
    required String lang,
    required bool isDark,
  }) =>
      {
        ...settings.toJson(),
        'presets': settings.effectivePresets.map((p) => p.toJson()).toList(),
        'lang': lang,
        'isDark': isDark,
      };

  Future<void> syncConfig({
    required WindowToolsSettings settings,
    required String lang,
    required bool isDark,
  }) async {
    if (!_bound) return;
    try {
      await _channel.invokeMethod<void>(
        'syncConfig',
        buildNativeSyncPayload(
          settings: settings,
          lang: lang,
          isDark: isDark,
        ),
      );
    } on MissingPluginException {
      // 단위/위젯 테스트 환경 등 네이티브 채널 미등록 시 무시.
    } on PlatformException {
      // 네이티브 동기화 일시 실패는 앱 동작을 막지 않는다.
    }
  }

  Future<ActiveWindowInfo?> captureLastActiveWindow() async {
    if (!_bound) return null;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'captureLastActiveWindow',
      );
      if (res == null) return null;
      final w = (res['width'] as num?)?.round() ?? 0;
      final h = (res['height'] as num?)?.round() ?? 0;
      if (w < 200 || h < 200) return null;
      return (
        width: w,
        height: h,
        title: (res['title'] as String?) ?? '',
        exeName: (res['exeName'] as String?) ?? '',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<String>> listRunningExecutables() async {
    if (!_bound) return const [];
    try {
      final res = await _channel.invokeListMethod<String>(
        'listRunningExecutables',
      );
      return res ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  void dispose() {
    if (_bound) {
      _channel.setMethodCallHandler(null);
      _bound = false;
    }
  }
}
