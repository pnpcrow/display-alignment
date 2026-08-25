import 'dart:io';

import 'package:display_alignment/app.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/ui/pages/dashboard_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// 앱 셸 반응성 회귀 테스트 — AppState 알림이 화면 재빌드로 이어지는지.
/// (동일 위젯 인스턴스 재사용으로 재빌드가 건너뛰어지던 버그 방지)
class _FakeBackend implements DisplayBackend {
  _FakeBackend(this._monitors);

  final List<m.MonitorInfo> _monitors;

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
  Future<List<m.MonitorInfo>> enumerate() async => _monitors;

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async =>
      m.ApplyResult(success: true, appliedLayout: _monitors);

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  void dispose() {}
}

m.MonitorInfo _mon(String key, {int x = 0, int y = 0, bool primary = true}) =>
    m.MonitorInfo(
      identity: m.MonitorIdentity(identityKey: key, reliable: true),
      deviceName: r'\\.\DISPLAY1',
      displayName: 'Test $key',
      x: x,
      y: y,
      width: 1920,
      height: 1080,
      orientation: m.Orientation.landscape,
      frequency: 60,
      isPrimary: primary,
    );

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('shell_reactivity');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  testWidgets('선택 변경 알림 → 대시보드가 즉시 재빌드된다', (tester) async {
    final state = await AppState.forTesting(
        _FakeBackend([_mon('a')]), tmp.path);
    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();

    final before = tester.widget<DashboardPage>(find.byType(DashboardPage));
    state.select(state.canvasTargets.first.identityKey);
    await tester.pump();
    final after = tester.widget<DashboardPage>(find.byType(DashboardPage));

    expect(identical(before, after), isFalse,
        reason: 'AppState 알림 후에는 새 위젯 인스턴스로 재빌드되어야 한다 '
            '(동일 인스턴스면 Flutter가 재빌드를 건너뛴다)');
  });

  testWidgets('템플릿 저장 → 목록에 탭 전환 없이 즉시 반영', (tester) async {
    final state = await AppState.forTesting(
        _FakeBackend([_mon('a')]), tmp.path);
    // 앱 내 알림(스낵바)은 테스트 프레임 루프에서 무한 pump를 유발하므로 끈다.
    // testWidgets의 fake-async에서는 실제 파일 I/O가 완료되지 않으므로
    // 저장소 쓰기를 수반하는 호출은 runAsync로 실행한다.
    await tester.runAsync(() => state.updateSettings(
        state.settings.copyWith(notifyOnRestore: false)));
    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();

    await tester.runAsync(() => state.saveTemplate('리액티브'));
    await tester.pump();
    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('리액티브'), findsOneWidget,
        reason: '저장 직후 상태 갱신이 목록에 반영되어야 한다');
  });
}
