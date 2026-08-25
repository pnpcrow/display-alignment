import 'package:display_alignment/core/models.dart';
import 'package:display_alignment/core/template_match.dart';
import 'package:flutter_test/flutter_test.dart';

MonitorInfo mon(
  String key, {
  String? fallback,
  int x = 0,
  int y = 0,
  int w = 1920,
  int h = 1080,
  bool primary = false,
  int orientation = 0,
}) =>
    MonitorInfo(
      identity: MonitorIdentity(
          identityKey: key, fallbackKey: fallback, reliable: true),
      deviceName: r'\\.\DISPLAY1',
      displayName: 'test',
      x: x,
      y: y,
      width: w,
      height: h,
      orientation: Orientation.fromValue(orientation),
      frequency: 60,
      isPrimary: primary,
    );

MonitorTemplateEntry entry(String key,
        {int dx = 0, int dy = 0, bool primary = false, int w = 1920, int h = 1080}) =>
    MonitorTemplateEntry(
      identityKey: key,
      displayName: 'test',
      offsetX: dx,
      offsetY: dy,
      width: w,
      height: h,
      orientation: Orientation.landscape,
      frequency: 60,
      isPrimary: primary,
    );

void main() {
  test('exact — 동일 집합', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [entry('A', primary: true), entry('B', dx: 1920)],
    );
    final current = [mon('A', primary: true), mon('B', x: 1920)];
    final m = matchTemplate(t, current);
    expect(m.kind, MatchKind.exact);
    expect(m.canAutoRestore, isTrue);
    expect(m.mapping.length, 2);
  });

  test('subset — 템플릿 모니터는 모두 있음, 여분 존재', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [entry('A', primary: true)],
    );
    final current = [mon('A', primary: true), mon('B', x: 1920)];
    final m = matchTemplate(t, current);
    expect(m.kind, MatchKind.subset);
    expect(m.canApply, isTrue);
    expect(m.canAutoRestore, isFalse); // 자동 복원은 exact만
    expect(m.extraMonitors.length, 1);
  });

  test('none — 요구 모니터 부재 (요구사항 F4)', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [entry('A', primary: true), entry('Z', dx: 3840)],
    );
    final current = [mon('A', primary: true), mon('B', x: 1920)];
    final m = matchTemplate(t, current);
    expect(m.kind, MatchKind.none);
    expect(m.canApply, isFalse);
  });

  test('ambiguous — 동일 키 다중', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [entry('A', primary: true)],
    );
    final current = [mon('A', primary: true), mon('A', x: 1920)];
    final m = matchTemplate(t, current);
    expect(m.kind, MatchKind.ambiguous);
    expect(m.canAutoRestore, isFalse);
  });

  test('fallback 키로 매칭 (포트 기반)', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [
        MonitorTemplateEntry(
          identityKey: 'edid:X-1-0', // EDID 키가 바뀌어도
          fallbackKey: 'instance:DISPLAY\\X\\PORT5',
          displayName: 'x',
          offsetX: 1920,
          offsetY: 0,
          width: 1920,
          height: 1080,
          orientation: Orientation.landscape,
          frequency: 60,
          isPrimary: false,
        ),
        entry('P', primary: true),
      ],
    );
    final current = [
      mon('P', primary: true),
      mon('edid:Y-2-9', fallback: 'instance:DISPLAY\\X\\PORT5', x: 1920),
    ];
    final m = matchTemplate(t, current);
    expect(m.kind, MatchKind.exact);
  });

  test('buildTargets — 주 모니터 재기준 (0,0)', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [
        entry('A', primary: true),
        entry('B', dx: 2560, dy: 500, w: 960, h: 640),
      ],
    );
    final current = [
      mon('A', x: 500, y: 300, primary: true),
      mon('B', x: 3060, y: 800, w: 960, h: 640),
    ];
    final m = matchTemplate(t, current);
    final targets = m.buildTargets(t)..sort((a, b) => a.x.compareTo(b.x));
    expect(targets[0].x, 0);
    expect(targets[0].y, 0);
    expect(targets[0].isPrimary, isTrue);
    expect(targets[1].x, 2560);
    expect(targets[1].y, 500);
    expect(targets[1].width, 960);
  });

  test('layoutMatches — 절대 좌표 동일 시 일치', () {
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [entry('A', primary: true), entry('B', dx: 1920)],
    );
    final ok = [mon('A', primary: true), mon('B', x: 1920)];
    final moved = [mon('A', primary: true), mon('B', x: 2000)];
    expect(layoutMatches(t, ok, matchTemplate(t, ok)), isTrue);
    expect(layoutMatches(t, moved, matchTemplate(t, moved)), isFalse);
  });

  test('layoutMatches — 드라이버 반올림 수준(≤2px)의 차이는 일치로 본다', () {
    // 실제 사례: AYANEO 가상 데스크톱에서 QHD y가 템플릿 1600 ↔ 실제 1599.
    final t = LayoutTemplate(
      id: 't1',
      name: 'n',
      createdAt: DateTime(2026),
      monitors: [
        entry('A', primary: true),
        entry('B', dx: 3040, dy: 1600, w: 960, h: 640),
      ],
    );
    final rounded =
        [mon('A', primary: true), mon('B', x: 3040, y: 1599, w: 960, h: 640)];
    expect(layoutMatches(t, rounded, matchTemplate(t, rounded)), isTrue,
        reason: '1px 차이는 드라이버 반올림 — 이미 정렬된 상태로 봐야 한다');

    final edge =
        [mon('A', primary: true), mon('B', x: 3038, y: 1602, w: 960, h: 640)];
    expect(layoutMatches(t, edge, matchTemplate(t, edge)), isTrue,
        reason: '허용 오차 경계(2px)도 일치');

    final off =
        [mon('A', primary: true), mon('B', x: 3045, y: 1599, w: 960, h: 640)];
    expect(layoutMatches(t, off, matchTemplate(t, off)), isFalse,
        reason: '5px 차이는 실제 불일치');
  });

  test('직렬화 왕복', () {
    final t = LayoutTemplate(
      id: 't9',
      name: '작업실',
      createdAt: DateTime(2026, 8, 25),
      monitors: [entry('A', primary: true), entry('B', dx: 1920)],
    );
    final restored = LayoutTemplate.fromJson(t.toJson());
    expect(restored.id, 't9');
    expect(restored.name, '작업실');
    expect(restored.monitors.length, 2);
    expect(restored.monitors[1].offsetX, 1920);
  });
}
