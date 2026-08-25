import 'dart:async';

import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/core/watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBackend implements DisplayBackend {
  _FakeBackend(this.current);

  List<m.MonitorInfo> current;
  int applyCalls = 0;
  List<List<m.MonitorTarget>> applyTargets = [];
  final _events = StreamController<String>.broadcast();

  void emit(String e) => _events.add(e);

  @override
  BackendCapabilities get capabilities => const BackendCapabilities(
        canChangePositions: true,
        canChangeOrientation: true,
        canChangeResolution: true,
        canSetPrimary: true,
        canWatchEvents: true,
        identityMethod: 'fake',
      );

  @override
  Future<List<m.MonitorInfo>> enumerate() async => current;

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async {
    applyCalls++;
    applyTargets.add(targets);
    return m.ApplyResult(success: true, appliedLayout: current);
  }

  @override
  Stream<String> get displayEvents => _events.stream;

  @override
  Future<String?> wallpaperPath() async => null;

  @override
  void dispose() => _events.close();
}

m.MonitorInfo _mon(String key,
        {int x = 0, int y = 0, bool primary = false}) =>
    m.MonitorInfo(
      identity: m.MonitorIdentity(identityKey: key, reliable: true),
      deviceName: r'\\.\DISPLAY1',
      displayName: key,
      x: x,
      y: y,
      width: 1920,
      height: 1080,
      orientation: m.Orientation.landscape,
      frequency: 60,
      isPrimary: primary,
    );

m.LayoutTemplate _template() => m.LayoutTemplate(
      id: 't',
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

Watchdog _watchdog(
  _FakeBackend backend, {
  m.LayoutTemplate? active,
  bool autoRestore = true,
  bool startupRestore = true,
}) {
  final wd = Watchdog(
    backend: backend,
    config: const WatchdogConfig(
      debounce: Duration(milliseconds: 10),
      selfApplyGuard: Duration(milliseconds: 10),
      cooldown: Duration(milliseconds: 10),
      pollInterval: Duration(minutes: 30),
      startupDelay: Duration(milliseconds: 10),
    ),
  );
  wd.activeTemplateProvider = () => active;
  wd.autoRestoreEnabled = () => autoRestore;
  wd.startupRestoreEnabled = () => startupRestore;
  return wd;
}

void main() {
  test('시작 복원 — 배치 불일치 시 시작 직후 재적용', () async {
    final backend = _FakeBackend([
      _mon('a', primary: true),
      _mon('b', x: 2000), // 템플릿(1920)과 불일치
    ]);
    final wd = _watchdog(backend, active: _template());
    wd.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(backend.applyCalls, 1, reason: '시작 10ms 후 즉시 복원되어야 한다');
    final b = backend.applyTargets.first
        .firstWhere((t) => t.identityKey == 'b');
    expect(b.x, 1920);
    wd.stop();
    backend.dispose();
  });

  test('시작 복원 — 활성 템플릿 없으면 적용 안 함', () async {
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 2000)]);
    final wd = _watchdog(backend, active: null);
    wd.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(backend.applyCalls, 0);
    wd.stop();
    backend.dispose();
  });

  test('시작 복원 — 설정이 꺼져 있으면 적용 안 함', () async {
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 2000)]);
    final wd = _watchdog(backend, active: _template(), startupRestore: false);
    wd.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(backend.applyCalls, 0);
    wd.stop();
    backend.dispose();
  });

  test('시작 복원 — 이미 일치하면 적용하지 않는다', () async {
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 1920)]);
    final wd = _watchdog(backend, active: _template());
    wd.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(backend.applyCalls, 0);
    wd.stop();
    backend.dispose();
  });

  test('이벤트 복원 — 실행 중 변경은 디바운스 후 재적용', () async {
    final backend = _FakeBackend([_mon('a', primary: true), _mon('b', x: 1920)]);
    final wd = _watchdog(backend, active: _template(), startupRestore: false);
    wd.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // 외부(설정 앱 등)에서 배치가 깨진 상황 시뮬레이션
    backend.current = [ _mon('a', primary: true), _mon('b', x: 2200) ];
    backend.emit('display-change');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(backend.applyCalls, 1);
    wd.stop();
    backend.dispose();
  });
}
