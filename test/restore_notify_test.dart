/// 사용 편의 기능 — 숨김 시작 인자, 복원 토스트 조건, 미리보기 렌더링.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:display_alignment/core/layout_preview.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/core/restore_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('shouldToastRestore', () {
    test('창이 숨겨져 있고 알림 켜짐일 때만 토스트', () {
      expect(
          shouldToastRestore(
              windowVisible: false, notifyOnRestore: true),
          isTrue);
      expect(
          shouldToastRestore(windowVisible: true, notifyOnRestore: true),
          isFalse,
          reason: '창이 보이면 앱 내 알림으로 충분');
      expect(
          shouldToastRestore(windowVisible: false, notifyOnRestore: false),
          isFalse,
          reason: '알림 설정이 꺼져 있으면 시스템 알림도 없음');
    });
  });

  group('renderLayoutPreviewPng', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('layout_preview');
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        // 무시(휘발성 임시 디렉터리).
      }
    });

    testWidgets('모니터 배치를 PNG 파일로 렌더링한다', (tester) async {
      final path = await tester.runAsync(() =>
          renderLayoutPreviewPng([_mon('a'), _mon('b', x: 2560)],
              outputDir: tmp));
      expect(path, isNotNull);
      final bytes = File(path!).readAsBytesSync();
      // PNG 매직.
      expect(bytes.sublist(0, 8),
          const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(bytes.length, greaterThan(1000));
    });

    testWidgets('빈 목록이면 null', (tester) async {
      final path =
          await tester.runAsync(() => renderLayoutPreviewPng([], outputDir: tmp));
      expect(path, isNull);
    });
  });
}

m.MonitorInfo _mon(String key, {int x = 0, int y = 0}) => m.MonitorInfo(
      identity: m.MonitorIdentity(
          identityKey: key, fallbackKey: 'fb:$key', reliable: true),
      deviceName: r'\\.\DISPLAY1',
      displayName: 'Mon $key',
      x: x,
      y: y,
      width: key == 'b' ? 960 : 2560,
      height: key == 'b' ? 640 : 1600,
      orientation: m.Orientation.landscape,
      frequency: 120,
      isPrimary: key == 'a',
    );
