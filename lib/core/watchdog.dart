/// 배치 감시 상태머신 — 이벤트 → 디바운스 → 비교 → (불일치 시) 자동 복원.
///
/// 자기 적용 방지/쿨다운/연속 실패 정지로 이벤트 폭주·재귀를 방어한다
/// (docs/04-architecture §6, 리스크 R1·R4).
library;

import 'dart:async';

import 'alignment_log.dart' show describeMonitorChanges;
import 'display_backend.dart';
import 'models.dart';
import 'template_match.dart';

enum WatchdogStatus {
  idle,
  debouncing,
  comparing,
  restoring,
  disabledByFailures,
}

/// 복원을 유발한 경로 — 로그 표시용.
enum WatchdogTrigger { displayEvent, startup, poll }

class WatchdogEvent {
  const WatchdogEvent({
    required this.restored,
    this.error,
    required this.at,
    this.trigger = WatchdogTrigger.poll,
    this.changes = const [],
  });
  final bool restored;
  final String? error;
  final DateTime at;
  final WatchdogTrigger trigger;

  /// 복원으로 실제로 바뀐 내용(모니터별 요약) — 로그 판정에 사용.
  /// 워치독만 아는 '깨진 배치 → 복원 배치' 비교 결과다 (AppState의
  /// 마지막 열거 상태는 깨지기 전이라 비교하면 항상 변화가 없어 보인다).
  final List<String> changes;
}

class WatchdogConfig {
  const WatchdogConfig({
    this.debounce = const Duration(milliseconds: 1500),
    this.selfApplyGuard = const Duration(seconds: 5),
    this.cooldown = const Duration(seconds: 10),
    this.pollInterval = const Duration(seconds: 30),
    this.startupDelay = const Duration(seconds: 2),
    this.maxConsecutiveFailures = 3,
  });

  final Duration debounce;
  final Duration selfApplyGuard;
  final Duration cooldown;
  final Duration pollInterval;

  /// 시작 직후 즉시 복원 전 표시 환경 안정 대기(부팅/자동시작 중
  /// 디스플레이 열거가 아직 진행 중일 수 있다).
  final Duration startupDelay;
  final int maxConsecutiveFailures;
}

class Watchdog {
  Watchdog({
    required this.backend,
    required this.config,
  });

  final DisplayBackend backend;
  final WatchdogConfig config;

  final _controller = StreamController<WatchdogEvent>.broadcast();
  Stream<WatchdogEvent> get events => _controller.stream;

  WatchdogStatus status = WatchdogStatus.idle;
  int _consecutiveFailures = 0;
  DateTime? _lastApplyAt;
  DateTime? _lastAutoRestoreAt;
  Timer? _debounceTimer;
  Timer? _pollTimer;
  Timer? _startupTimer;
  StreamSubscription<String>? _eventSub;

  /// 자동 복원 대상 템플릿/스위치 — AppState가 주입한다.
  LayoutTemplate? Function() activeTemplateProvider = () => null;
  bool Function() autoRestoreEnabled = () => false;
  bool Function() startupRestoreEnabled = () => false;

  void start() {
    _eventSub?.cancel();
    _eventSub = backend.displayEvents.listen((_) => onDisplayEvent());
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
        config.pollInterval, (_) => _compare(WatchdogTrigger.poll));
    // 시작 즉시 복원 — 활성 템플릿과 다른 배치로 부팅/재시작된 경우
    // 30초 폴링을 기다리지 않고 안정 대기 후 바로 맞춘다.
    _startupTimer?.cancel();
    if (startupRestoreEnabled()) {
      _startupTimer =
          Timer(config.startupDelay, () => _compare(WatchdogTrigger.startup));
    }
  }

  void stop() {
    _eventSub?.cancel();
    _debounceTimer?.cancel();
    _pollTimer?.cancel();
    _startupTimer?.cancel();
    status = WatchdogStatus.idle;
  }

  /// 적용 성공 후 호출 — 자기 적용 유발 이벤트를 무시한다.
  void notifyAppliedExternally() {
    _lastApplyAt = DateTime.now();
  }

  void onDisplayEvent() {
    if (status == WatchdogStatus.disabledByFailures) return;
    status = WatchdogStatus.debouncing;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
        config.debounce, () => _compare(WatchdogTrigger.displayEvent));
  }

  Future<void> _compare(WatchdogTrigger trigger) async {
    if (status == WatchdogStatus.disabledByFailures) return;
    final template = activeTemplateProvider();
    if (template == null) {
      status = WatchdogStatus.idle;
      return;
    }

    status = WatchdogStatus.comparing;
    final current = await backend.enumerate();
    final match = matchTemplate(template, current);

    if (match.canAutoRestore && layoutMatches(template, current, match)) {
      status = WatchdogStatus.idle;
      return; // 이미 원하는 상태 — 재귀 방지 핵심 (R4).
    }
    if (!match.canAutoRestore || !autoRestoreEnabled()) {
      status = WatchdogStatus.idle;
      return;
    }

    // 쿨다운/자기 적용 가드.
    final now = DateTime.now();
    if (_lastAutoRestoreAt != null &&
        now.difference(_lastAutoRestoreAt!) < config.cooldown) {
      status = WatchdogStatus.idle;
      return;
    }
    if (_lastApplyAt != null &&
        now.difference(_lastApplyAt!) < config.selfApplyGuard) {
      status = WatchdogStatus.idle;
      return;
    }

    status = WatchdogStatus.restoring;
    _lastAutoRestoreAt = now;
    final result = await backend.apply(match.buildTargets(template));
    if (result.success) {
      _consecutiveFailures = 0;
      _lastApplyAt = DateTime.now();
      status = WatchdogStatus.idle;
      _controller.add(WatchdogEvent(
        restored: true,
        at: now,
        trigger: trigger,
        // 복원 전후를 워치독의 열거 기준으로 비교해야 실제 이동이 보인다.
        changes: describeMonitorChanges(
            current, result.appliedLayout ?? current),
      ));
    } else {
      _consecutiveFailures++;
      if (_consecutiveFailures >= config.maxConsecutiveFailures) {
        status = WatchdogStatus.disabledByFailures;
      } else {
        status = WatchdogStatus.idle;
      }
      _controller.add(WatchdogEvent(
          restored: false, error: result.error, at: now, trigger: trigger));
    }
  }

  /// 연속 실패 정지 후 사용자가 재가동할 때 호출.
  void resetFailures() => _consecutiveFailures = 0;

  /// 연속 실패로 정지된 감시를 재가동하고 즉시 재검사한다.
  /// (onDisplayEvent는 정지 상태에서 무시되므로 별도 진입점이 필요하다.)
  void resume() {
    resetFailures();
    status = WatchdogStatus.idle;
    onDisplayEvent();
  }

  void dispose() {
    stop();
    _controller.close();
  }
}
