/// 정렬 로그 — 저장소 동작, 변경 요약, AppState 연결.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:display_alignment/core/alignment_log.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('align_log');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // 잔여 핸들이 있어도 무시(휘발성 임시 디렉터리).
    }
  });

  group('describeMonitorChanges', () {
    test('이동한 모니터만 좌표 변화로 남는다', () {
      final changes = describeMonitorChanges(
        [_mon('a', x: 2200), _mon('b', x: 1920)],
        [_mon('a', x: 1920), _mon('b', x: 1920)],
      );
      expect(changes, hasLength(1));
      expect(changes.single, contains('(2200, 0) → (1920, 0)'));
    });

    test('연결/제거도 표시된다', () {
      final changes = describeMonitorChanges(
        [_mon('a')],
        [_mon('a'), _mon('b')],
      );
      expect(changes.single, startsWith('+ '));
      final removed = describeMonitorChanges(
        [_mon('a'), _mon('b')],
        [_mon('a')],
      );
      expect(removed.single, startsWith('- '));
    });

    test('변화가 없으면 빈 목록', () {
      expect(describeMonitorChanges([_mon('a')], [_mon('a')]), isEmpty);
    });
  });

  group('AlignmentLog', () {
    test('append → 파일 순(오래된→최신), newestFirst는 역순', () {
      final log = AlignmentLog(tmp.path);
      for (var i = 0; i < 3; i++) {
        log.append(_entry(kind: AlignmentLogKind.manualApply, seq: i));
      }
      expect(log.entries.map((e) => e.at.minute), [0, 1, 2]);
      expect(log.entriesNewestFirst.map((e) => e.at.minute), [2, 1, 0]);

      // 새 인스턴스(재시작)에서도 파일에서 복원된다.
      final reloaded = AlignmentLog(tmp.path);
      expect(reloaded.entries, hasLength(3));
    });

    test('JSONL 라운드트립 — 모든 필드 보존', () {
      final log = AlignmentLog(tmp.path);
      log.append(AlignmentLogEntry(
        at: DateTime(2026, 8, 26, 10, 30, 5),
        kind: AlignmentLogKind.autoRestore,
        success: false,
        monitorCount: 3,
        templateName: '작업실',
        trigger: 'event',
        error: '적용 실패: 그래픽 하위 시스템',
        changes: ['AYA0109 FHD: (2200, 0) → (1920, 0)'],
      ));
      final e = AlignmentLog(tmp.path).entries.single;
      expect(e.kind, AlignmentLogKind.autoRestore);
      expect(e.success, isFalse);
      expect(e.templateName, '작업실');
      expect(e.trigger, 'event');
      expect(e.error, contains('그래픽'));
      expect(e.changes.single, contains('1920'));
      expect(e.monitorCount, 3);
    });

    test('손상 라인은 건너뛴다', () {
      File('${tmp.path}\\alignment_log.jsonl').writeAsStringSync(
        'not-json\n'
        '{"kind":"unknown-kind","at":"2026-01-01T00:00:00"}\n'
        '${_entryJson(kind: AlignmentLogKind.undo)}\n',
      );
      final entries = AlignmentLog(tmp.path).entries;
      expect(entries, hasLength(1));
      expect(entries.single.kind, AlignmentLogKind.undo);
    });

    test('maxEntries 초과 시 오래된 항목을 잘라 재작성', () {
      final log = AlignmentLog(tmp.path, maxEntries: 3);
      for (var i = 0; i < 5; i++) {
        log.append(_entry(kind: AlignmentLogKind.manualApply, seq: i));
      }
      expect(log.entries.map((e) => e.at.minute), [2, 3, 4]);
      // 잘린 상태가 파일에도 반영된다.
      expect(AlignmentLog(tmp.path).entries, hasLength(3));
    });

    test('clear — 메모리와 파일 모두 비움', () async {
      final log = AlignmentLog(tmp.path);
      log.append(_entry(kind: AlignmentLogKind.manualApply));
      await log.clear();
      expect(log.entries, isEmpty);
      expect(AlignmentLog(tmp.path).entries, isEmpty);
    });
  });

  group('AppState 연동', () {
    test('수동 적용 성공 → kind/trigger/변경 요약이 로그에 남는다', () async {
      final backend = _StatefulBackend([_mon('a'), _mon('b', x: 1920)]);
      final state = await AppState.forTesting(backend, tmp.path);
      state.moveTarget('b', 2200, 0);
      final ok = await state.applyCanvas();
      expect(ok, isTrue);

      final e = state.logEntries.single;
      expect(e.kind, AlignmentLogKind.manualApply);
      expect(e.success, isTrue);
      expect(e.trigger, 'user');
      expect(e.monitorCount, 2);
      expect(e.changes.single, contains('(1920, 0) → (2200, 0)'));
      state.dispose();
    });

    test('수동 적용 실패 → error와 함께 기록', () async {
      final backend =
          _StatefulBackend([_mon('a')], failWith: '지원되지 않는 모드');
      final state = await AppState.forTesting(backend, tmp.path);
      state.moveTarget('a', 100, 0);
      final ok = await state.applyCanvas();
      expect(ok, isFalse);

      final e = state.logEntries.single;
      expect(e.kind, AlignmentLogKind.manualApply);
      expect(e.success, isFalse);
      expect(e.error, contains('지원되지 않는'));
      expect(e.changes, isEmpty);
      state.dispose();
    });

    test('변경이 없는 적용(no-op)은 기록하지 않는다', () async {
      final backend = _StatefulBackend([_mon('a'), _mon('b', x: 1920)]);
      final state = await AppState.forTesting(backend, tmp.path);
      // 같은 좌표로 "이동" — 실제 변화가 없다.
      state.moveTarget('b', 1920, 0);
      final ok = await state.applyCanvas();
      expect(ok, isTrue);
      expect(state.logEntries, isEmpty,
          reason: '이미 정렬된 상태의 no-op 적용은 기록에 남지 않아야 한다');
      state.dispose();
    });

    test('실패한 적용이 되돌리기 가능 상태를 오염하지 않는다', () async {
      final backend =
          _StatefulBackend([_mon('a')], failWith: '지원되지 않는 모드');
      final state = await AppState.forTesting(backend, tmp.path);
      state.moveTarget('a', 100, 0);
      final ok = await state.applyCanvas();
      expect(ok, isFalse);
      expect(state.canUndo, isFalse,
          reason: '적용에 실패했으면 되돌리기 스냅샷도 만들지 않는다');
      state.dispose();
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
      width: 1920,
      height: 1080,
      orientation: m.Orientation.landscape,
      frequency: 60,
      isPrimary: key == 'a',
    );

AlignmentLogEntry _entry({required AlignmentLogKind kind, int seq = 0}) =>
    AlignmentLogEntry(
      at: DateTime(2026, 1, 1, 10, seq),
      kind: kind,
      success: true,
      monitorCount: 1,
    );

String _entryJson({required AlignmentLogKind kind}) =>
    '{"at":"2026-01-01T00:00:00","kind":"${kind.code}","success":true,'
    '"monitorCount":1,"changes":[]}';

/// 적용 결과를 열거에 반영하는 가짜 백엔드(OS처럼).
class _StatefulBackend implements DisplayBackend {
  _StatefulBackend(this.current, {this.failWith});

  List<m.MonitorInfo> current;
  final String? failWith;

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
  Future<List<m.MonitorInfo>> enumerate() async =>
      List.of(current);

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async {
    if (failWith != null) {
      return m.ApplyResult(success: false, error: failWith);
    }
    current = [
      for (final t in targets)
        current
            .firstWhere((c) => c.identity.identityKey == t.identityKey)
            .copyWith(x: t.x, y: t.y)
    ];
    return m.ApplyResult(success: true, appliedLayout: List.of(current));
  }

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  Future<String?> wallpaperPath() async => null;

  @override
  void dispose() {}
}
