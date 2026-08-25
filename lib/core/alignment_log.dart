/// 정렬 동작 로그 — JSONL 라인 추가 방식, 개인정보 미포함(암호화 불필요).
///
/// 이벤트 빈도가 시간당 수 건 수준이라 파일 DB 대신 단순 JSONL이면 충분하고,
/// append는 동기 I/O로 처리해 fake-async 위젯 테스트에서도 교착하지 않는다.
/// 용량 폭주 방지를 위해 [maxEntries]를 넘으면 오래된 항목을 잘라 재작성한다.
library;

import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// 로그에 남을 동작 종류.
enum AlignmentLogKind {
  manualApply('manualApply'),
  templateApply('templateApply'),
  autoRestore('autoRestore'),
  undo('undo');

  const AlignmentLogKind(this.code);
  final String code;

  static AlignmentLogKind? fromCode(String? code) =>
      AlignmentLogKind.values.where((k) => k.code == code).firstOrNull;
}

class AlignmentLogEntry {
  const AlignmentLogEntry({
    required this.at,
    required this.kind,
    required this.success,
    required this.monitorCount,
    this.templateName,
    this.trigger,
    this.error,
    this.changes = const [],
  });

  final DateTime at;
  final AlignmentLogKind kind;
  final bool success;
  final int monitorCount;
  final String? templateName;
  final String? trigger; // user | event | startup | poll
  final String? error;
  final List<String> changes;

  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        'kind': kind.code,
        'success': success,
        'monitorCount': monitorCount,
        'templateName': templateName,
        'trigger': trigger,
        'error': error,
        'changes': changes,
      };

  static AlignmentLogEntry? fromJson(Map<String, dynamic> j) {
    final kind = AlignmentLogKind.fromCode(j['kind'] as String?);
    final at = DateTime.tryParse(j['at'] as String? ?? '');
    if (kind == null || at == null) return null;
    return AlignmentLogEntry(
      at: at,
      kind: kind,
      success: j['success'] as bool? ?? false,
      monitorCount: j['monitorCount'] as int? ?? 0,
      templateName: j['templateName'] as String?,
      trigger: j['trigger'] as String?,
      error: j['error'] as String?,
      changes: [
        if (j['changes'] is List)
          for (final c in j['changes'] as List) c.toString(),
      ],
    );
  }
}

/// 적용 전후 모니터 목록으로 사람이 읽는 변경 요약을 만든다.
List<String> describeMonitorChanges(
    List<MonitorInfo> before, List<MonitorInfo> after) {
  final out = <String>[];
  for (final a in after) {
    final b = before
        .where((m) => m.identity.identityKey == a.identity.identityKey)
        .firstOrNull;
    if (b == null) {
      out.add('+ ${a.displayName}');
      continue;
    }
    final moved = b.x != a.x || b.y != a.y;
    final rotated = b.orientation != a.orientation;
    final primaryChanged = b.isPrimary != a.isPrimary;
    if (!moved && !rotated && !primaryChanged) continue;
    final parts = <String>[];
    if (moved) parts.add('(${b.x}, ${b.y}) → (${a.x}, ${a.y})');
    if (rotated) parts.add('회전 ${b.orientation.name}→${a.orientation.name}');
    if (primaryChanged) parts.add(a.isPrimary ? '주 모니터로' : '주 모니터 해제');
    out.add('${a.displayName}: ${parts.join(' · ')}');
  }
  for (final b in before) {
    final gone = after
        .where((m) => m.identity.identityKey == b.identity.identityKey)
        .isEmpty;
    if (gone) out.add('- ${b.displayName}');
  }
  return out;
}

class AlignmentLog {
  AlignmentLog(this.baseDir, {this.maxEntries = 2000}) {
    _file = File('$baseDir\\alignment_log.jsonl');
  }

  final String baseDir;
  final int maxEntries;
  late final File _file;

  List<AlignmentLogEntry> _entries = [];
  bool _loaded = false;

  /// 파일 순서 그대로(오래된→최신).
  List<AlignmentLogEntry> get entries {
    if (!_loaded) _load();
    return List.unmodifiable(_entries);
  }

  /// 최신→오래된 순 (UI 표시용).
  List<AlignmentLogEntry> get entriesNewestFirst => entries.reversed.toList();

  void _load() {
    _loaded = true;
    final loaded = <AlignmentLogEntry>[];
    List<String> lines;
    try {
      lines = _file.readAsLinesSync();
    } on FileSystemException {
      return; // 아직 로그 없음.
    }
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      try {
        final e = AlignmentLogEntry.fromJson(
            jsonDecode(t) as Map<String, dynamic>);
        if (e != null) loaded.add(e);
      } on FormatException {
        // 손상 라인(예: 크래시 중 반쯤 쓰인 줄)은 건너뛴다.
      }
    }
    _entries = loaded;
  }

  /// 한 줄 추가 — 동기 I/O(짧은 한 줄) 후 메모리 캐시에 반영.
  void append(AlignmentLogEntry e) {
    if (!_loaded) _load();
    _entries.add(e);
    final raf = _file.openSync(mode: FileMode.append);
    try {
      raf.writeStringSync('${jsonEncode(e.toJson())}\n');
    } finally {
      raf.closeSync();
    }
    if (_entries.length > maxEntries) _trim();
  }

  void _trim() {
    final kept = _entries.sublist(_entries.length - maxEntries);
    _atomicWrite([for (final e in kept) jsonEncode(e.toJson())].join('\n'));
    _entries = kept;
  }

  Future<void> clear() async {
    _entries = [];
    _loaded = true;
    if (await _file.exists()) await _file.delete();
  }

  void _atomicWrite(String content) {
    final tmp = File('${_file.path}.tmp');
    tmp.writeAsStringSync(content, flush: true);
    try {
      tmp.renameSync(_file.path);
    } on FileSystemException {
      // Windows에서 파일이 잠긴 드문 경우 — 다음 append에서 재시도된다.
      try {
        tmp.deleteSync();
      } on FileSystemException {
        // 무시.
      }
    }
  }
}
