import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/ui/widgets/monitor_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 캔버스 상호작용 통합 테스트 — 드래그/스냅/선택/키보드.
/// (제스처 경합 재발 방지 회귀 테스트이기도 하다.)
void main() {
  final monitorA = m.MonitorTarget(
    identityKey: 'a',
    deviceName: r'\\.\DISPLAY1',
    x: 0,
    y: 0,
    width: 1920,
    height: 1080,
    orientation: m.Orientation.landscape,
    frequency: 60,
    isPrimary: true,
  );
  final monitorB = m.MonitorTarget(
    identityKey: 'b',
    deviceName: r'\\.\DISPLAY2',
    x: 2200, // A(0..1920)와 280px 간격 — 스냅 임계값 밖
    y: 0,
    width: 960,
    height: 640,
    orientation: m.Orientation.landscape,
    frequency: 60,
    isPrimary: false,
  );

  late _HarnessState harness;

  Future<void> pumpCanvas(WidgetTester tester) async {
    await tester.pumpWidget(_Harness(
      a: monitorA,
      b: monitorB,
      onReady: (s) => harness = s,
    ));
    await tester.pumpAndSettle();
  }

  /// 월드(데스크톱 픽셀) 좌표 → 테스트 표면의 글로벌 좌표.
  Offset screenOf(WidgetTester tester, Offset world) {
    final rect = tester.getRect(canvasPaintFinder);
    final scale = rect.width / (3160 + 240); // worldSize = bounds + padding*2
    final child = world - const Offset(-120, -120); // world - (b.left - pad)
    return rect.topLeft + child * scale;
  }

  testWidgets('모니터 드래그 — 위치 이동 호출', (tester) async {
    await pumpCanvas(tester);
    final bCenter = screenOf(tester, const Offset(1920 + 480, 320));
    expect(bCenter, isNotNull);

    final gesture = await tester.startGesture(bCenter);
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.moves, isNotEmpty);
    final last = harness.moves.last;
    expect(last.$1, 'b');
    expect(last.$2, greaterThan(2200), reason: '드래그 후 x가 증가해야 한다');
    // A와 겹치면 안 된다.
    final rect = harness.targetRect('b');
    expect(rect.intersect(harness.targetRect('a')).isEmpty, isTrue);
  });

  testWidgets('빈 공간 드래그 — 모니터 이동 없음(캔버스 팬)', (tester) async {
    await pumpCanvas(tester);
    // 월드 (500, 200) — A 내부가 아니라... A는 0..1920이므로 모니터 밖은
    // y>1080 영역. A 아래쪽 빈 공간.
    final empty = screenOf(tester, const Offset(500, 1200));
    final gesture = await tester.startGesture(empty);
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.moves.where((m) => m.$1 == 'a' || m.$1 == 'b'), isEmpty,
        reason: '빈 공간 드래그는 모니터를 움직이지 않는다');
  });

  testWidgets('클릭 선택 → 화살표 키 1px / Shift 10px 이동', (tester) async {
    await pumpCanvas(tester);
    await tester.tapAt(screenOf(tester, const Offset(2680, 320)));
    await tester.pumpAndSettle();
    expect(harness.selected, 'b', reason: 'B 클릭으로 선택되어야 한다');

    harness.moves.clear();
    await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(harness.moves.last, ('b', 2201, 0));

    await simulateKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(harness.moves.last, ('b', 2211, 0));
    await simulateKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  testWidgets('자석 스냅 — 가까운 가장자리에 흡착', (tester) async {
    await pumpCanvas(tester);
    // B를 살짝 아래로 드래그(y≈12px) → A.top(0)과의 거리가 임계값(24) 이내라
    // 다시 y=0으로 흡착된다.
    final bCenter = screenOf(tester, const Offset(2680, 320));
    final scale = tester.getRect(canvasPaintFinder).width / (3160 + 240);
    final gesture = await tester.startGesture(bCenter);
    await gesture.moveBy(Offset(0, 12 * scale));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(harness.moves.last.$3, 0, reason: 'y가 0으로 스냅되어야 한다');
  });

  testWidgets('회전 — 가로/세로 스왑', (tester) async {
    await pumpCanvas(tester);
    harness.rotate('b');
    await tester.pumpAndSettle();
    final t = harness.targetOf('b');
    expect(t.width, 640);
    expect(t.height, 960);
    expect(t.orientation, m.Orientation.portrait90);
  });

  testWidgets('주 모니터 변경 — 전체 재기준', (tester) async {
    await pumpCanvas(tester);
    harness.setPrimary('b');
    await tester.pumpAndSettle();
    final b = harness.targetOf('b');
    final a = harness.targetOf('a');
    expect(b.x, 0);
    expect(b.y, 0);
    expect(b.isPrimary, isTrue);
    expect(a.x, lessThan(0), reason: 'A는 B 왼쪽으로 재기준');
    expect(a.isPrimary, isFalse);
  });
}

typedef MoveRecord = (String, int, int);

/// 프레임워크가 그리는 다른 CustomPaint와 구분하기 위한 파인더.
final canvasPaintFinder = find
    .descendant(
        of: find.byType(MonitorCanvas), matching: find.byType(CustomPaint))
    .first;

class _Harness extends StatefulWidget {
  const _Harness({
    required this.a,
    required this.b,
    required this.onReady,
  });

  final m.MonitorTarget a;
  final m.MonitorTarget b;
  final void Function(_HarnessState) onReady;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late final List<m.MonitorTarget> targets;
  String? selected;
  final List<MoveRecord> moves = [];

  @override
  void initState() {
    super.initState();
    targets = [widget.a, widget.b];
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady(this));
  }

  m.MonitorTarget targetOf(String key) =>
      targets.firstWhere((t) => t.identityKey == key);

  Rect targetRect(String key) {
    final t = targetOf(key);
    return Rect.fromLTWH(
        t.x.toDouble(), t.y.toDouble(), t.width.toDouble(), t.height.toDouble());
  }

  void _move(String key, int x, int y) {
    moves.add((key, x, y));
    setState(() {
      final i = targets.indexWhere((t) => t.identityKey == key);
      targets[i] = m.MonitorTarget(
        identityKey: key,
        deviceName: targets[i].deviceName,
        x: x,
        y: y,
        width: targets[i].width,
        height: targets[i].height,
        orientation: targets[i].orientation,
        frequency: targets[i].frequency,
        isPrimary: targets[i].isPrimary,
      );
    });
  }

  void rotate(String key) {
    setState(() {
      final i = targets.indexWhere((t) => t.identityKey == key);
      final t = targets[i];
      final next =
          m.Orientation.values[(t.orientation.index + 1) % Orientation.values.length];
      targets[i] = m.MonitorTarget(
        identityKey: key,
        deviceName: t.deviceName,
        x: t.x,
        y: t.y,
        width: next.isSideways ? t.height : t.width,
        height: next.isSideways ? t.width : t.height,
        orientation: next,
        frequency: t.frequency,
        isPrimary: t.isPrimary,
      );
    });
  }

  void setPrimary(String key) {
    setState(() {
      final dx = targetOf(key).x;
      final dy = targetOf(key).y;
      for (var i = 0; i < targets.length; i++) {
        targets[i] = m.MonitorTarget(
          identityKey: targets[i].identityKey,
          deviceName: targets[i].deviceName,
          x: targets[i].x - dx,
          y: targets[i].y - dy,
          width: targets[i].width,
          height: targets[i].height,
          orientation: targets[i].orientation,
          frequency: targets[i].frequency,
          isPrimary: targets[i].identityKey == key,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: MonitorCanvas(
          monitors: [
            CanvasMonitor(
                target: targets[0], number: 1, displayName: 'A', identityReliable: true),
            CanvasMonitor(
                target: targets[1], number: 2, displayName: 'B', identityReliable: true),
          ],
          selectedKey: selected,
          onSelect: (k) => setState(() => selected = k),
          onMove: _move,
          onRotate: rotate,
          onSetPrimary: setPrimary,
          onApply: () {},
        ),
      ),
    );
  }
}
