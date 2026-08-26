import 'dart:io';

import 'package:display_alignment/app.dart';
import 'package:display_alignment/core/alignment_log.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/core/watchdog.dart'
    show WatchdogConfig, WatchdogStatus;
import 'package:display_alignment/ui/pages/dashboard_page.dart';
import 'package:display_alignment/ui/pages/history_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// 앱 셸 반응성 회귀 테스트 — AppState 알림이 화면 재빌드로 이어지는지.
/// (동일 위젯 인스턴스 재사용으로 재빌드가 건너뛰어지던 버그 방지)
class _FakeBackend implements DisplayBackend {
  _FakeBackend(this.current, {this.failWith});

  List<m.MonitorInfo> current;
  final String? failWith;
  int applyCalls = 0;
  final List<List<m.MonitorTarget>> applyTargets = [];

  /// apply 진입 시점 훅 — 적용이 유발한 디스플레이 이벤트 시뮬레이션.
  void Function()? onApplyStart;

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
  Future<List<m.MonitorInfo>> enumerate() async => current;

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async {
    applyCalls++;
    applyTargets.add(targets);
    onApplyStart?.call();
    // 실제 OS처럼 적용 결과를 열거에 반영한다. 실패 시에도 부분 적용으로
    // 물리 배치가 바뀔 수 있다(검증 실패 = 목표와 다르지만 이동은 됨).
    current = [
      for (final t in targets)
        current
            .firstWhere((c) => c.identity.identityKey == t.identityKey)
            .copyWith(x: t.x, y: t.y)
    ];
    if (failWith != null) {
      return m.ApplyResult(
          success: false, error: failWith, appliedLayout: current);
    }
    return m.ApplyResult(success: true, appliedLayout: current);
  }

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  Future<String?> wallpaperPath() async => null;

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

/// a(주,0,0) + b(1920,0) 두 모니터 템플릿.
m.LayoutTemplate _tpl() => m.LayoutTemplate(
      id: 'tt',
      name: 'T',
      createdAt: DateTime(2026),
      monitors: const [
        m.MonitorTemplateEntry(
          identityKey: 'a',
          displayName: 'a',
          offsetX: 0,
          offsetY: 0,
          width: 1920,
          height: 1080,
          orientation: m.Orientation.landscape,
          frequency: 60,
          isPrimary: true,
        ),
        m.MonitorTemplateEntry(
          identityKey: 'b',
          displayName: 'b',
          offsetX: 1920,
          offsetY: 0,
          width: 1920,
          height: 1080,
          orientation: m.Orientation.landscape,
          frequency: 60,
          isPrimary: false,
        ),
      ],
    );

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('shell_reactivity');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // 무시.
    }
  });

  /// 기본 언어가 'system'이 되어 테스트 로케일(en)로 해석되므로, 한국어
  /// UI 문구를 찾는 이 파일의 테스트는 언어를 명시적으로 고정한다.
  AppState koFixed(AppState state) {
    state.settings = state.settings.copyWith(language: 'ko');
    return state;
  }

  testWidgets('선택 변경 알림 → 대시보드가 즉시 재빌드된다', (tester) async {
    final state = koFixed(await AppState.forTesting(
        _FakeBackend([_mon("a")]), tmp.path));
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

  testWidgets('기록 탭 — 수동 적용 이력이 목록에 표시된다', (tester) async {
    final state = koFixed(await AppState.forTesting(
        _FakeBackend([_mon("a")]), tmp.path));
    state.moveTarget('a', 100, 0);
    await state.applyCanvas();

    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();

    expect(find.text('수동 적용'), findsOneWidget);
    expect(find.byType(HistoryPage), findsOneWidget);
  });

  testWidgets('템플릿 저장 → 목록에 탭 전환 없이 즉시 반영', (tester) async {
    final state = koFixed(await AppState.forTesting(
        _FakeBackend([_mon("a")]), tmp.path));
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

  testWidgets('자동 복원 발생 → 대시보드가 복원된 배치로 갱신된다', (tester) async {
    // 템플릿: a(주,0,0) + b(1920,0). 현재는 b가 2200에 있음(깨진 상태).
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 2200)]);
    final state = koFixed(await AppState.forTesting(backend, tmp.path,
        watchdogConfig: const WatchdogConfig(
          debounce: Duration(milliseconds: 10),
          selfApplyGuard: Duration(milliseconds: 10),
          cooldown: Duration(milliseconds: 10),
          pollInterval: Duration(minutes: 30),
        )));
    state.templates = [
      m.LayoutTemplate(
        id: 'tt',
        name: 'T',
        createdAt: DateTime(2026),
        monitors: const [
          m.MonitorTemplateEntry(
            identityKey: 'a',
            displayName: 'a',
            offsetX: 0,
            offsetY: 0,
            width: 1920,
            height: 1080,
            orientation: m.Orientation.landscape,
            frequency: 60,
            isPrimary: true,
          ),
          m.MonitorTemplateEntry(
            identityKey: 'b',
            displayName: 'b',
            offsetX: 1920,
            offsetY: 0,
            width: 1920,
            height: 1080,
            orientation: m.Orientation.landscape,
            frequency: 60,
            isPrimary: false,
          ),
        ],
      ),
    ];
    state.settings =
        state.settings.copyWith(activeTemplateId: 'tt', startupRestore: false);

    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();
    expect(state.canvasTargets.last.x, 2200, reason: '초기에는 깨진 배치 표시');

    // 외부 변경 이벤트 → 워치독 복원 → AppState 갱신 → UI 재빌드.
    state.watchdog.onDisplayEvent();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(state.canvasTargets.last.x, 1920,
        reason: '복원 후 열거 결과가 캔버스 타깃에 반영되어야 한다');
    expect(state.lastMessage, contains('자동 복원'));

    // 자동 복원이 로그에 남는다 (kind/트리거/템플릿명).
    final entry = state.logEntries.first;
    expect(entry.kind, AlignmentLogKind.autoRestore);
    expect(entry.success, isTrue);
    expect(entry.trigger, 'event');
    expect(entry.templateName, 'T');
    expect(entry.changes.single, contains('2200'));

    // 스낵바 타이머 정리.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('실행 중 배치가 깨졌다가 복원되면 기록된다 (마지막 열거 상태와 무관하게)', (tester) async {
    // 회귀: AppState의 마지막 열거(깨지기 전 정상 배치)와 복원 결과를
    // 비교하면 변화가 없어 보여 실제 복원이 no-op로 오판되었다.
    // 워치독이 비교한 '깨진 배치 → 복원 배치'가 기록에 와야 한다.
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 1920)]);
    final state = koFixed(await AppState.forTesting(backend, tmp.path,
        watchdogConfig: const WatchdogConfig(
          debounce: Duration(milliseconds: 10),
          selfApplyGuard: Duration(milliseconds: 10),
          cooldown: Duration(milliseconds: 10),
          pollInterval: Duration(minutes: 30),
        )));
    state.templates = [_tpl()];
    state.settings = state.settings.copyWith(
        activeTemplateId: 'tt', startupRestore: false, notifyOnRestore: false);

    // 앱이 인지한 상태 = 템플릿과 일치하는 정상 배치.
    expect(state.monitors.last.x, 1920);

    // 외부에서 배치가 깨짐 (b가 2200으로 이동).
    backend.current = [
      _mon('a', primary: true),
      _mon('b', x: 2200, primary: false),
    ];
    state.watchdog.onDisplayEvent();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(state.canvasTargets.last.x, 1920, reason: '복원됨');
    final entry = state.logEntries.single;
    expect(entry.kind, AlignmentLogKind.autoRestore);
    expect(entry.success, isTrue);
    expect(entry.trigger, 'event');
    expect(entry.changes.single, contains('(2200, 0) → (1920, 0)'),
        reason: '깨진 배치→복원 배치의 실제 이동이 기록되어야 한다');
    state.dispose();
  });

  testWidgets('자동 복원 실패는 기록에 남기지 않는다', (tester) async {    // 적용이 계속 실패하는 백엔드 — 바탕 화면은 이미 원하는 배치라
    // 실제 정렬이 일어나지 않는 상황과 같다.
    final backend = _FakeBackend([_mon('a'), _mon('b', x: 2200)],
        failWith: '적용 후 상태가 목표와 일치하지 않습니다');
    final state = koFixed(await AppState.forTesting(backend, tmp.path,
        watchdogConfig: const WatchdogConfig(
          debounce: Duration(milliseconds: 10),
          selfApplyGuard: Duration(milliseconds: 10),
          cooldown: Duration(milliseconds: 10),
          pollInterval: Duration(minutes: 30),
        )));
    state.templates = [
      m.LayoutTemplate(
        id: 'tt',
        name: 'T',
        createdAt: DateTime(2026),
        monitors: const [
          m.MonitorTemplateEntry(
            identityKey: 'a',
            displayName: 'a',
            offsetX: 0,
            offsetY: 0,
            width: 1920,
            height: 1080,
            orientation: m.Orientation.landscape,
            frequency: 60,
            isPrimary: true,
          ),
          m.MonitorTemplateEntry(
            identityKey: 'b',
            displayName: 'b',
            offsetX: 1920,
            offsetY: 0,
            width: 1920,
            height: 1080,
            orientation: m.Orientation.landscape,
            frequency: 60,
            isPrimary: false,
          ),
        ],
      ),
    ];
    state.settings = state.settings.copyWith(
        activeTemplateId: 'tt', startupRestore: false, notifyOnRestore: false);

    state.watchdog.onDisplayEvent();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(backend.applyCalls, greaterThan(0), reason: '복원 시도는 실제로 일어남');
    expect(state.lastMessage, contains('자동 복원 실패'),
        reason: '실패는 알림으로는 전달');
    expect(state.logEntries, isEmpty,
        reason: '정렬이 실제로 작동하지 않은 자동 실패는 기록하지 않는다');
    expect(state.canvasTargets.last.x, 1920,
        reason: '검증 실패(부분 적용)라도 실제 배치가 바뀌었으면 '
            '대시보드는 갱신되어야 한다');
    state.dispose();
  });

  testWidgets('적용이 유발한 디스플레이 이벤트가 진행 중 적용과 충돌하지 않는다', (tester) async {
    // 회귀: 자기 적용 가드가 적용 '후'에만 걸리면, 적용이 유발한 이벤트가
    // 디바운스(생산 1.5s) 끝에 아직 진행 중인 적용과 경합해 이중 적용된다.
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 1920)]);
    final state = koFixed(await AppState.forTesting(backend, tmp.path,
        watchdogConfig: const WatchdogConfig(
          debounce: Duration(milliseconds: 10),
          selfApplyGuard: Duration(seconds: 5), // 생산 값과 동일한 가드 창
          cooldown: Duration(milliseconds: 10),
          pollInterval: Duration(minutes: 30),
        )));
    state.templates = [_tpl()];
    state.settings = state.settings.copyWith(
        activeTemplateId: 'tt', startupRestore: false, notifyOnRestore: false);
    // 적용 시작 직후(아직 적용 완료 전) 디스플레이 이벤트가 쏟아진다.
    backend.onApplyStart = () => state.watchdog.onDisplayEvent();

    // 캔버스에서 b를 템플릿과 다른 위치로 옮기고 적용.
    state.moveTarget('b', 2200, 0);
    await state.applyCanvas();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(backend.applyCalls, 1,
        reason: '진행 중 적용을 워치독이 재적용(템플릿 되돌리기)해서는 안 된다');
    expect(state.canvasTargets.last.x, 2200, reason: '사용자 적용 결과 유지');
    state.dispose();
  });

  testWidgets('감시 정지 상태가 대시보드에 보이고 탭으로 재개된다', (tester) async {
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 1920)]);
    final state = koFixed(await AppState.forTesting(backend, tmp.path,
        watchdogConfig: const WatchdogConfig(
          debounce: Duration(milliseconds: 10),
          selfApplyGuard: Duration(milliseconds: 10),
          cooldown: Duration(milliseconds: 10),
          pollInterval: Duration(minutes: 30),
        )));
    state.templates = [_tpl()];
    state.settings = state.settings.copyWith(
        activeTemplateId: 'tt', startupRestore: false, notifyOnRestore: false);

    await tester.pumpWidget(DisplayAlignApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('자동 복원 대상: T'), findsOneWidget,
        reason: '활성 템플릿이 대시보드에 보여야 한다');

    // 연속 실패로 정지된 상황 시뮬레이션(실제로는 복원 실패 이벤트가 알림).
    state.watchdog.status = WatchdogStatus.disabledByFailures;
    state.select(null);
    await tester.pump();
    final pauseChip = find.textContaining('자동 복원 일시 정지');
    expect(pauseChip, findsOneWidget, reason: '정지 상태가 대시보드에 보여야 한다');

    await tester.tap(pauseChip);
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(state.watchdog.status, isNot(WatchdogStatus.disabledByFailures),
        reason: '칩을 탭하면 재가동되어 정지 상태에서 벗어난다');
    state.dispose();
  });
}
