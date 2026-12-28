import 'dart:io';

import 'package:display_alignment/app.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/core/template_store.dart';
import 'package:display_alignment/core/window_tools_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  Future<List<m.MonitorInfo>> enumerate() async => const [
        m.MonitorInfo(
          identity: m.MonitorIdentity(identityKey: 'a', reliable: true),
          deviceName: r'\\.\DISPLAY1',
          displayName: 'Primary',
          x: 0,
          y: 0,
          width: 2560,
          height: 1440,
          orientation: m.Orientation.landscape,
          frequency: 60,
          isPrimary: true,
        ),
      ];

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async =>
      const m.ApplyResult(success: true);

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  Future<String?> wallpaperPath() async => null;

  @override
  void dispose() {}
}

void main() {
  group('computeClampedVisibleBounds', () {
    test('현재 위치에서 모니터 안에 들어가면 좌상단을 유지', () {
      final out = computeClampedVisibleBounds(
        currentVisible: const Rect.fromLTWH(120, 80, 900, 600),
        targetWidth: 1280,
        targetHeight: 720,
        monitorWorkArea: const Rect.fromLTWH(0, 0, 2560, 1400),
      );
      expect(out, const Rect.fromLTWH(120, 80, 1280, 720));
    });

    test('우하단 경계를 벗어나면 모니터 안으로 최소 이동', () {
      final out = computeClampedVisibleBounds(
        currentVisible: const Rect.fromLTWH(1800, 900, 600, 400),
        targetWidth: 1280,
        targetHeight: 720,
        monitorWorkArea: const Rect.fromLTWH(0, 0, 2560, 1400),
      );
      expect(out, const Rect.fromLTWH(1280, 680, 1280, 720));
    });

    test('음수 좌표 보조 모니터에서도 작업 영역 내 유지', () {
      final out = computeClampedVisibleBounds(
        currentVisible: const Rect.fromLTWH(-400, 200, 800, 600),
        targetWidth: 1280,
        targetHeight: 720,
        monitorWorkArea: const Rect.fromLTWH(-1920, -100, 1920, 1040),
      );
      expect(out, const Rect.fromLTWH(-1280, 200, 1280, 720));
    });

    test('프리셋이 작업 영역보다 크면 작업 영역 크기로 클램핑', () {
      final out = computeClampedVisibleBounds(
        currentVisible: const Rect.fromLTWH(200, 150, 800, 600),
        targetWidth: 2560,
        targetHeight: 1440,
        monitorWorkArea: const Rect.fromLTWH(0, 0, 1920, 1040),
      );
      expect(out, const Rect.fromLTWH(0, 0, 1920, 1040));
    });
  });

  group('compensateDwmOuterRect', () {
    test('Windows 11 투명 테두리(-7, 0, +7, +7) 역산 보정', () {
      final outer = compensateDwmOuterRect(
        desiredVisible: const Rect.fromLTWH(100, 50, 1280, 720),
        sampleOuterRect: const Rect.fromLTRB(93, 50, 907, 657),
        sampleVisibleRect: const Rect.fromLTRB(100, 50, 900, 650),
      );
      expect(outer.left, 93);
      expect(outer.top, 50);
      expect(outer.width, 1294);
      expect(outer.height, 727);
    });
  });

  group('computeWindowMagneticSnap', () {
    const workAreas = [Rect.fromLTWH(0, 0, 2560, 1400)];
    const neighbors = [Rect.fromLTWH(0, 0, 800, 900)];

    test('주변 창 우측 외곽선에 0px 밀착 스냅', () {
      final res = computeWindowMagneticSnap(
        rawVisible: const Rect.fromLTWH(812, 10, 600, 500),
        neighborVisibles: neighbors,
        monitorWorkAreas: workAreas,
        threshold: 16,
        gap: 0,
      );
      expect(res.snappedX, isTrue);
      expect(res.left, 800);
      expect(res.guideX, 800);
      expect(res.snappedY, isTrue);
      expect(res.top, 0);
      expect(res.guideY, 0);
    });

    test('창 사이 여백(gap=8px) 반영', () {
      final res = computeWindowMagneticSnap(
        rawVisible: const Rect.fromLTWH(816, 100, 600, 500),
        neighborVisibles: neighbors,
        monitorWorkAreas: workAreas,
        threshold: 16,
        gap: 8,
      );
      expect(res.snappedX, isTrue);
      expect(res.left, 808);
    });

    test('임계값 밖이면 자유 이동 유지', () {
      final res = computeWindowMagneticSnap(
        rawVisible: const Rect.fromLTWH(900, 200, 600, 500),
        neighborVisibles: neighbors,
        monitorWorkAreas: workAreas,
        threshold: 16,
      );
      expect(res.snappedX, isFalse);
      expect(res.snappedY, isFalse);
      expect(res.left, 900);
      expect(res.top, 200);
    });

    test('모니터 하단 작업 표시줄 경계(1400)에 스냅', () {
      final res = computeWindowMagneticSnap(
        rawVisible: const Rect.fromLTWH(1000, 892, 600, 500),
        neighborVisibles: neighbors,
        monitorWorkAreas: workAreas,
        threshold: 16,
      );
      expect(res.snappedY, isTrue);
      expect(res.top, 900);
      expect(res.guideY, 1400);
    });
  });

  group('TemplateStore windowTools 영속화', () {
    test('저장/로드 왕복 및 구버전 호환', () async {
      final tmp = Directory.systemTemp.createTempSync('wt_store_test');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final store = TemplateStore(tmp.path);
      final custom = const AppSettings(
        windowTools: WindowToolsSettings(
          sizeOverlayEnabled: false,
          magneticSnapEnabled: true,
          snapThresholdPx: 22,
          windowGapPx: 6,
          excludedExecutables: ['Game.exe'],
          presets: [
            WindowSizePreset(id: 'c1', label: 'Wide', width: 1720, height: 720),
          ],
        ),
      );
      await store.saveSettings(custom);
      final loaded = store.loadSettings();
      expect(loaded.windowTools.sizeOverlayEnabled, isFalse);
      expect(loaded.windowTools.snapThresholdPx, 22);
      expect(loaded.windowTools.windowGapPx, 6);
      expect(loaded.windowTools.excludedExecutables, ['Game.exe']);
      expect(loaded.windowTools.presets.single.width, 1720);

      // 구버전 settings.json (windowTools 없음) → 기본값 복원.
      File('${tmp.path}\\settings.json')
          .writeAsStringSync('{"autoRestore":true,"language":"ko"}');
      final legacy = store.loadSettings();
      expect(legacy.windowTools.sizeOverlayEnabled, isTrue);
      expect(legacy.windowTools.magneticSnapEnabled, isTrue);
      expect(legacy.windowTools.presets.length, kDefaultWindowPresets.length);
    });
  });

  testWidgets('창 도구 탭 — 토글 및 프리셋 추가가 저장된다', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('wt_widget_test');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        // 비동기 rename 직후 Windows 핸들 해제 대기 무시.
      }
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = await AppState.forTesting(_FakeBackend(), tmp.path);
    state.settings = state.settings.copyWith(language: 'ko', notifyOnRestore: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('창 도구'));
    await tester.pumpAndSettle();

    expect(find.text('1280 × 720'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget);

    await tester.tap(find.byKey(const Key('switch_size_overlay')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(state.settings.windowTools.sizeOverlayEnabled, isFalse);

    await tester.tap(find.byKey(const Key('btn_add_preset')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('field_preset_width')), '1440');
    await tester.enterText(find.byKey(const Key('field_preset_height')), '900');
    await tester.enterText(find.byKey(const Key('field_preset_label')), 'Laptop');
    await tester.tap(find.byKey(const Key('btn_save_preset_dialog')));
    // 다이얼로그 pop + saveSettings 완료까지 여러 차례 실제 I/O 플러시 대기.
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(state.settings.windowTools.presets.any((p) => p.label == 'Laptop'), isTrue);
    expect(find.text('1440 × 900'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);
  });
}
