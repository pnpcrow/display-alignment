/// 테마 모드·다국어(시스템 설정) — 해석과 전환.
library;

import 'dart:io';

import 'package:display_alignment/app.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/ui/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveLang', () {
    test('명시 선택은 그대로', () {
      expect(resolveLang('ko'), 'ko');
      expect(resolveLang('en'), 'en');
    });

    test('system은 플랫폼 로케일로 해석', () {
      // flutter_test 기본 로케일은 en_US.
      expect(resolveLang('system'), 'en');
    });
  });

  testWidgets('테마 설정 변경 → MaterialApp themeMode에 즉시 반영', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('theme_lang');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final state = await AppState.forTesting(_FakeBackend(), tmp.path);
    addTearDown(state.dispose);

    await tester.pumpWidget(DisplayAlignApp(state: state));
    expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
        reason: '기본값은 시스템');

    await tester.runAsync(() => state.updateSettings(
        state.settings.copyWith(themeMode: 'dark')));
    await tester.pumpAndSettle();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
        reason: '설정 변경이 앱 크롴에 즉시 반영되어야 한다');

    await tester.runAsync(() => state.updateSettings(
        state.settings.copyWith(themeMode: 'light')));
    await tester.pumpAndSettle();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light);
  });
}

class _FakeBackend implements DisplayBackend {
  @override
  BackendCapabilities get capabilities => const BackendCapabilities(
        canChangePositions: true,
        canChangeOrientation: true,
        canChangeResolution: true,
        canSetPrimary: true,
        canWatchEvents: false,
        identityMethod: 'fake',
      );

  @override
  Future<List<m.MonitorInfo>> enumerate() async => [_mon()];

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async =>
      m.ApplyResult(success: true, appliedLayout: [_mon()]);

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  Future<String?> wallpaperPath() async => null;

  @override
  void dispose() {}
}

m.MonitorInfo _mon() => m.MonitorInfo(
      identity: const m.MonitorIdentity(
          identityKey: 'a', fallbackKey: 'fb', reliable: true),
      deviceName: r'\\.\DISPLAY1',
      displayName: 'a',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      orientation: m.Orientation.landscape,
      frequency: 60,
      isPrimary: true,
    );
