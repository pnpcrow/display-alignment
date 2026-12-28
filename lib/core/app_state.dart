/// 앱 전체 상태 오케스트레이터 — UI/트레이/워치독을 잇는 단일 소스.
library;

import 'dart:async';
import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/widgets.dart' hide Orientation;
import 'package:path_provider/path_provider.dart';

import 'backend_windows.dart';
import 'alignment_log.dart';
import 'display_backend.dart';
import 'models.dart';
import 'template_match.dart';
import 'template_store.dart';
import 'watchdog.dart';
import 'window_tools_channel.dart';
import 'window_tools_models.dart';
import '../ui/i18n.dart' show resolveLang;

enum CanvasEditKind { none, moved, rotated, primaryChanged }

class AppState extends ChangeNotifier {
  AppState._(this.backend, this.store, this.log);

  final DisplayBackend backend;
  final TemplateStore store;
  final AlignmentLog log;

  static AppState? _instance;

  late final Watchdog watchdog;
  late final WindowToolsBridge windowToolsBridge;
  late AppSettings settings;
  List<LayoutTemplate> templates = [];
  List<MonitorInfo> monitors = [];

  /// 캔버스 편집 상태 — 실제 상태에서 파생된 편집 배치.
  List<MonitorTarget> _canvasTargets = [];
  List<MonitorTarget> get canvasTargets => _canvasTargets;
  String? selectedKey;

  /// 적용 직전 상태로 되돌리기용 스냅샷.
  List<MonitorInfo>? _undoSnapshot;

  bool busy = false;
  String? lastMessage;
  WatchdogEvent? lastWatchdogEvent;

  /// 캔버스 미리보기용 바탕화면 이미지(디코딩된 것). 없으면 단색 채움.
  ui.Image? wallpaperPreview;
  String? _wallpaperPath;

  static Future<AppState> create() async {
    if (_instance != null) return _instance!;
    final backend = WindowsDisplayBackend();
    final dir = await _appSupportDir();
    final state = AppState._(backend, TemplateStore(dir), AlignmentLog(dir));
    await state._init();
    _instance = state;
    return state;
  }

  static Future<String> _appSupportDir() async {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }

  /// 위젯 테스트용 — path_provider 없이 초기화(워치독 타이머는 시작 안 함).
  @visibleForTesting
  static Future<AppState> forTesting(
    DisplayBackend backend,
    String dir, {
    WatchdogConfig watchdogConfig = const WatchdogConfig(),
  }) async {
    final state = AppState._(
        backend, TemplateStore(dir), AlignmentLog(dir));
    await state._init(startWatchdog: false, watchdogConfig: watchdogConfig);
    return state;
  }

  Future<void> _init(
      {bool startWatchdog = true,
      WatchdogConfig watchdogConfig = const WatchdogConfig()}) async {
    settings = store.loadSettings();
    templates = store.listTemplates();
    watchdog = Watchdog(
      backend: backend,
      config: watchdogConfig,
    );
    watchdog.activeTemplateProvider = () => activeTemplate;
    watchdog.autoRestoreEnabled = () => settings.autoRestore;
    watchdog.startupRestoreEnabled = () => settings.startupRestore;
    watchdog.events.listen((e) async {
      lastWatchdogEvent = e;
      if (e.restored) {
        lastMessage = '템플릿이 자동 복원되었습니다';
        // 열거가 끝난 뒤에 알려야 대시보드가 복원된 배치로 갱신된다
        // (알림을 먼저 보내면 갱신 전 상태로 재빌드되는 레이스 발생).
        await refresh(silent: true);
        // 변경 요약은 워치독이 비교한 '깨진 배치 → 복원 배치'를 쓴다.
        // AppState의 마지막 열거 상태와 비교하면 복원이 제자리 돌아온
        // 것처럼 보여 실제 복원도 no-op로 오판한다.
        _record(
          kind: AlignmentLogKind.autoRestore,
          success: true,
          isUserInitiated: false,
          templateName: activeTemplate?.name,
          trigger: e.trigger,
          changes: e.changes,
        );
      } else {
        lastMessage = '자동 복원 실패: ${e.error ?? "알 수 없는 오류"}';
        // 실패로 보고되어도 부분 적용으로 실제 배치가 바뀌었을 수 있다 —
        // 대시보드는 열거 결과로 갱신한다.
        await refresh(silent: true);
        _record(
          kind: AlignmentLogKind.autoRestore,
          success: false,
          isUserInitiated: false,
          templateName: activeTemplate?.name,
          trigger: e.trigger,
          error: e.error,
        );
      }
      notifyListeners();
    });
    await refresh(silent: true);
    windowToolsBridge = WindowToolsBridge(
      onSaveCurrentWindowPreset: (w, h, title) async {
        await addWindowPreset(
          width: w,
          height: h,
          label: title.trim().isEmpty ? '$w×$h' : _truncateLabel(title),
        );
      },
    );
    if (startWatchdog) {
      windowToolsBridge.bind();
      watchdog.start();
      unawaited(syncWindowToolsToNative());
    }
  }

  static String _truncateLabel(String s) {
    final trimmed = s.trim();
    if (trimmed.length <= 18) return trimmed;
    return trimmed.substring(0, 18);
  }

  LayoutTemplate? get activeTemplate {
    final id = settings.activeTemplateId;
    if (id == null) return null;
    return templates.where((t) => t.id == id).firstOrNull;
  }

  /// 표시 언어 — 'system'이면 플랫폼 로케일로 해석한 실제 언어.
  String get displayLang => resolveLang(settings.language);

  /// 테마 모드 설정값 → MaterialApp ThemeMode.
  ThemeMode get themeMode => switch (settings.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  // ---- 열거/캔버스 ----

  Future<void> refresh({bool silent = false}) async {
    monitors = await backend.enumerate();
    _canvasTargets = [for (final m in monitors) MonitorTarget.fromInfo(m)];
    await _refreshWallpaper();
    if (!silent) {
      lastMessage = null;
      notifyListeners();
    }
  }

  /// 바탕화면 미리보기 — 경로가 바뀐 경우에만 다시 디코딩한다(메모리 절약).
  Future<void> _refreshWallpaper() async {
    final path = await backend.wallpaperPath();
    if (path == _wallpaperPath) return;
    _wallpaperPath = path;
    final old = wallpaperPreview;
    ui.Image? next;
    if (path != null) {
      try {
        final bytes = await io.File(path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1600);
        next = (await codec.getNextFrame()).image;
      } catch (_) {
        // 슬라이드쇼 전환 중 일시적 접근 실패 등 — 미리보기 없이 계속.
      }
    }
    wallpaperPreview = next;
    if (old != null && old != next) {
      // 이번 프레임이 그리기를 마친 뒤 해제한다.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  bool get isDirty {
    if (monitors.length != _canvasTargets.length) return true;
    for (final t in _canvasTargets) {
      final m = monitors
          .where((m) => m.identity.identityKey == t.identityKey)
          .firstOrNull;
      if (m == null) return true;
      if (m.x != t.x || m.y != t.y || m.orientation != t.orientation ||
          m.width != t.width || m.height != t.height ||
          m.isPrimary != t.isPrimary) {
        return true;
      }
    }
    return false;
  }

  // ---- 정렬 로그 ----

  List<AlignmentLogEntry> get logEntries => log.entriesNewestFirst;

  Future<void> clearLog() async {
    await log.clear();
    notifyListeners();
  }

  void _record({
    required AlignmentLogKind kind,
    required bool success,
    required bool isUserInitiated,
    String? templateName,
    WatchdogTrigger? trigger,
    String? error,
    List<MonitorInfo>? before,
    List<MonitorInfo>? after,
    List<String>? changes,
  }) {
    // 실제로 배치가 변한 적용만 남긴다 — 이미 정렬된 상태에서의 no-op
    // 적용은 기록하지 않는다. 실패는 사용자가 직접 요청한 적용만 진단
    // 용도로 남긴다(자동 복원 실패는 알림·상태로 충분).
    final effective = changes ??
        (before != null
            ? describeMonitorChanges(before, after ?? monitors)
            : const <String>[]);
    if (effective.isEmpty && !(isUserInitiated && !success)) return;
    try {
      log.append(AlignmentLogEntry(
        at: DateTime.now(),
        kind: kind,
        success: success,
        monitorCount: (after ?? monitors).length,
        templateName: templateName,
        trigger: switch (trigger) {
          WatchdogTrigger.displayEvent => 'event',
          WatchdogTrigger.startup => 'startup',
          WatchdogTrigger.poll => 'poll',
          null => 'user',
        },
        error: error,
        changes: effective,
      ));
    } catch (_) {
      // 로그 실패가 정렬 동작 자체를 방해하지 않는다.
    }
  }

  MonitorTarget? targetOf(String identityKey) =>
      _canvasTargets.where((t) => t.identityKey == identityKey).firstOrNull;

  void select(String? key) {
    selectedKey = key;
    notifyListeners();
  }

  /// 캔버스 드래그/키보드 이동 반영.
  void moveTarget(String key, int x, int y) {
    final idx = _canvasTargets.indexWhere((t) => t.identityKey == key);
    if (idx < 0) return;
    _canvasTargets[idx] = _canvasTargets[idx].copyWith(x: x, y: y);
    notifyListeners();
  }

  /// 회전 90° 토글 — 제시 크기 스왑.
  void rotateTarget(String key) {
    final idx = _canvasTargets.indexWhere((t) => t.identityKey == key);
    if (idx < 0) return;
    final t = _canvasTargets[idx];
    final next = Orientation
        .values[(t.orientation.index + 1) % Orientation.values.length];
    _canvasTargets[idx] = t.copyWith(
      orientation: next,
      width: next.isSideways ? t.height : t.width,
      height: next.isSideways ? t.width : t.height,
    );
    notifyListeners();
  }

  /// 주 모니터 변경 — 전체 배치를 새 주 모니터 기준 재기준한다.
  void setPrimary(String key) {
    final target = targetOf(key);
    if (target == null || target.isPrimary) return;
    final dx = target.x;
    final dy = target.y;
    _canvasTargets = [
      for (final t in _canvasTargets)
        t.copyWith(
          x: t.x - dx,
          y: t.y - dy,
          isPrimary: t.identityKey == key,
        ),
    ];
    notifyListeners();
  }

  void revertCanvas() {
    _canvasTargets = [for (final m in monitors) MonitorTarget.fromInfo(m)];
    notifyListeners();
  }

  // ---- 적용 ----

  Future<bool> applyCanvas() async {
    if (busy) return false;
    busy = true;
    notifyListeners();
    try {
      final before = monitors;
      // 적용 '시작'을 워치독에 알린다 — 적용이 유발한 디스플레이 이벤트가
      // 디바운스(1.5s) 끝에 아직 진행 중인 적용과 충돌하는 것을 막는다.
      // (성공 후 재차 알려 가드 창을 이어간다.)
      watchdog.notifyAppliedExternally();
      final result = await backend.apply(_canvasTargets);
      if (result.success) {
        monitors = result.appliedLayout ?? monitors;
        await refresh(silent: true);
        watchdog.notifyAppliedExternally();
        watchdog.resetFailures();
        _undoSnapshot = before;
        lastMessage = '배치가 적용되었습니다';
        _record(
          kind: AlignmentLogKind.manualApply,
          success: true,
          isUserInitiated: true,
          before: before,
          after: result.appliedLayout,
        );
      } else {
        lastMessage = '적용 실패: ${result.error}';
        _record(
          kind: AlignmentLogKind.manualApply,
          success: false,
          isUserInitiated: true,
          error: result.error);
      }
      return result.success;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> undoApply() async {
    if (_undoSnapshot == null) return false;
    if (busy) return false;
    busy = true;
    notifyListeners();
    try {
      final targets = [
        for (final m in _undoSnapshot!) MonitorTarget.fromInfo(m)
      ];
      final before = await backend.enumerate();
      watchdog.notifyAppliedExternally();
      final result = await backend.apply(targets);
      if (result.success) {
        await refresh(silent: true);
        watchdog.notifyAppliedExternally();
        _undoSnapshot = null;
        lastMessage = '이전 상태로 되돌렸습니다';
        _record(
          kind: AlignmentLogKind.undo,
          success: true,
          isUserInitiated: true,
          before: before,
          after: result.appliedLayout,
        );
      } else {
        lastMessage = '되돌리기 실패: ${result.error}';
        _record(
          kind: AlignmentLogKind.undo,
          success: false,
          isUserInitiated: true,
          error: result.error);
      }
      return result.success;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  bool get canUndo => _undoSnapshot != null;

  // ---- 템플릿 ----

  MatchResult matchFor(LayoutTemplate t) => matchTemplate(t, monitors);

  Future<bool> saveTemplate(String name) async {
    final primary = _canvasTargets.where((t) => t.isPrimary).firstOrNull ??
        _canvasTargets.first;
    final template = LayoutTemplate(
      id: TemplateStore.newId(),
      name: name,
      createdAt: DateTime.now(),
      monitors: [
        for (final t in _canvasTargets)
          MonitorTemplateEntry(
            identityKey: t.identityKey,
            fallbackKey: _fallbackKeyOf(t.identityKey),
            displayName: _displayNameOf(t.identityKey),
            offsetX: t.x - primary.x,
            offsetY: t.y - primary.y,
            width: t.width,
            height: t.height,
            orientation: t.orientation,
            frequency: t.frequency,
            isPrimary: t.identityKey == primary.identityKey,
          ),
      ],
    );
    await store.saveTemplate(template);
    templates = store.listTemplates();
    lastMessage = '템플릿 "${template.name}" 저장됨';
    notifyListeners();
    return true;
  }

  String? _fallbackKeyOf(String identityKey) => monitors
      .where((m) => m.identity.identityKey == identityKey)
      .firstOrNull
      ?.identity
      .fallbackKey;

  String _displayNameOf(String identityKey) => monitors
          .where((m) => m.identity.identityKey == identityKey)
          .firstOrNull
          ?.displayName ??
      '';

  Future<bool> applyTemplate(LayoutTemplate t) async {
    if (busy) return false;
    busy = true;
    notifyListeners();
    try {
      final current = await backend.enumerate();
      final match = matchTemplate(t, current);
      if (!match.canApply) {
        lastMessage = match.kind == MatchKind.ambiguous
            ? '동일한 모니터가 여러 대 감지되어 자동 매칭이 불확실합니다'
            : '장치 구성이 달라 적용할 수 없습니다';
        return false;
      }
      watchdog.notifyAppliedExternally();
      final result = await backend.apply(match.buildTargets(t));
      if (result.success) {
        monitors = result.appliedLayout ?? current;
        await refresh(silent: true);
        watchdog.notifyAppliedExternally();
        watchdog.resetFailures();
        _undoSnapshot = current;
        lastMessage = '템플릿 "${t.name}" 적용됨';
        _record(
          kind: AlignmentLogKind.templateApply,
          success: true,
          isUserInitiated: true,
          templateName: t.name,
          before: current,
          after: result.appliedLayout,
        );
      } else {
        lastMessage = '적용 실패: ${result.error}';
        _record(
          kind: AlignmentLogKind.templateApply,
          success: false,
          isUserInitiated: true,
          templateName: t.name,
          error: result.error,
        );
      }
      return result.success;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> activateTemplate(String? id) async {
    settings = settings.copyWith(activeTemplateId: id, clearActiveTemplate: id == null);
    await store.saveSettings(settings);
    watchdog.resetFailures();
    notifyListeners();
  }

  Future<void> deleteTemplate(String id) async {
    await store.deleteTemplate(id);
    if (settings.activeTemplateId == id) {
      await activateTemplate(null);
    }
    templates = store.listTemplates();
    notifyListeners();
  }

  // ---- 설정 ----

  Future<void> updateSettings(AppSettings next) async {
    settings = next;
    // UI는 설정 변경 즉시 갱신하고, 파일 쓰기/네이티브 동기화는 완료 시 재확인.
    notifyListeners();
    await store.saveSettings(next);
    await syncWindowToolsToNative();
  }

  // ---- 창 도구 (프리셋 오버레이 + 실시간 자석 창 스냅 S2) ----

  bool get _resolvedIsDark => switch (settings.themeMode) {
        'dark' => true,
        'light' => false,
        _ =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              ui.Brightness.dark,
      };

  Future<void> syncWindowToolsToNative() => windowToolsBridge.syncConfig(
        settings: settings.windowTools,
        lang: displayLang,
        isDark: _resolvedIsDark,
      );

  Future<void> updateWindowTools(WindowToolsSettings next) =>
      updateSettings(settings.copyWith(windowTools: next));

  Future<void> addWindowPreset({
    required int width,
    required int height,
    String label = '',
  }) async {
    final w = width.clamp(200, 16384);
    final h = height.clamp(200, 16384);
    final cleanLabel = label.trim().isEmpty ? '${w}x$h' : label.trim();
    final id = 'p_${DateTime.now().microsecondsSinceEpoch}';
    final nextPresets = [
      ...settings.windowTools.presets,
      WindowSizePreset(id: id, label: cleanLabel, width: w, height: h),
    ];
    await updateWindowTools(
        settings.windowTools.copyWith(presets: nextPresets));
  }

  Future<bool> addPresetFromActiveWindow() async {
    final info = await windowToolsBridge.captureLastActiveWindow();
    if (info == null) return false;
    final label = info.exeName.isNotEmpty
        ? info.exeName.replaceAll(RegExp(r'\.exe$', caseSensitive: false), '')
        : (info.title.isNotEmpty ? _truncateLabel(info.title) : '${info.width}x${info.height}');
    await addWindowPreset(width: info.width, height: info.height, label: label);
    return true;
  }

  Future<List<String>> fetchRunningExecutables() =>
      windowToolsBridge.listRunningExecutables();

  bool get anyUnreliableIdentity =>
      monitors.any((m) => !m.identity.reliable);

  /// 워치독이 연속 실패로 자동 정지된 상태인가(대시보드 경고 표시용).
  bool get watchdogDisabled =>
      watchdog.status == WatchdogStatus.disabledByFailures;

  /// 정지된 자동 복원을 재가동한다 — 실패 카운트 초기화 + 즉시 재검사.
  void resumeWatchdog() {
    watchdog.resume();
    notifyListeners();
  }

  @override
  void dispose() {
    windowToolsBridge.dispose();
    watchdog.dispose();
    backend.dispose();
    wallpaperPreview?.dispose();
    wallpaperPreview = null;
    super.dispose();
  }
}

extension _MonitorTargetCopy on MonitorTarget {
  MonitorTarget copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    Orientation? orientation,
    int? frequency,
    bool? isPrimary,
  }) =>
      MonitorTarget(
        identityKey: identityKey,
        deviceName: deviceName,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        orientation: orientation ?? this.orientation,
        frequency: frequency ?? this.frequency,
        isPrimary: isPrimary ?? this.isPrimary,
      );
}
