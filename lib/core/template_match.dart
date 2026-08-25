/// 템플릿-현재 구성 매칭 (순수 함수 — 단위테스트 대상).
///
/// 판정 3단계(신원 매칭 → 유일성 → 결과)는 docs/04-architecture §4,
/// 동일 모델 다중 연결 방어는 리스크 R3.
library;

import 'models.dart';

enum MatchKind {
  /// 템플릿과 현재 모니터 집합이 정확히 일치 — 자동 복원 대상.
  exact,

  /// 템플릿 모니터는 모두 있음(나머지 여분) — 수동 적용만 가능.
  subset,

  /// 템플릿이 요구하는 모니터가 없음 — 적용 불가(요구사항 F4).
  none,

  /// 매칭이 유일하지 않음(동일 키 다중 등) — 자동 적용 금지.
  ambiguous,
}

class MatchResult {
  const MatchResult({
    required this.kind,
    this.mapping = const {},
    this.unmatchedEntries = const [],
    this.extraMonitors = const [],
  });

  final MatchKind kind;

  /// entry.identityKey → 현재 모니터.
  final Map<String, MonitorInfo> mapping;
  final List<MonitorTemplateEntry> unmatchedEntries;
  final List<MonitorInfo> extraMonitors;

  bool get canApply => kind == MatchKind.exact || kind == MatchKind.subset;
  bool get canAutoRestore => kind == MatchKind.exact;

  /// 매핑 기준 절대 배치 목표(재기준: 주 모니터 (0,0)).
  List<MonitorTarget> buildTargets(LayoutTemplate template) {
    return [
      for (final entry in template.monitors)
        if (mapping[entry.identityKey] != null)
          MonitorTarget.fromTemplate(
              entry, mapping[entry.identityKey]!.deviceName),
    ];
  }
}

MatchResult matchTemplate(
    LayoutTemplate template, List<MonitorInfo> current) {
  final used = <MonitorInfo>{};
  final mapping = <String, MonitorInfo>{};

  for (final entry in template.monitors) {
    MonitorInfo? found;
    // 1) EDID 안정 키 우선
    final byKey = current
        .where((m) => m.identity.identityKey == entry.identityKey)
        .toList();
    if (byKey.length == 1 && !used.contains(byKey.first)) {
      found = byKey.first;
    } else if (byKey.length > 1) {
      // 동일 키 다중(동일 모델+시리얼 없음 등) → 애매 (R3)
      return MatchResult(kind: MatchKind.ambiguous);
    }
    // 2) fallback 키(포트 기반)
    found ??= current
        .where((m) =>
            m.identity.fallbackKey != null &&
            m.identity.fallbackKey == entry.fallbackKey &&
            !used.contains(m))
        .firstOrNull;
    if (found == null) {
      return MatchResult(
        kind: MatchKind.none,
        unmatchedEntries: [entry],
      );
    }
    used.add(found);
    mapping[entry.identityKey] = found;
  }

  final extras = current.where((m) => !used.contains(m)).toList();
  return MatchResult(
    kind: extras.isEmpty ? MatchKind.exact : MatchKind.subset,
    mapping: mapping,
    extraMonitors: extras,
  );
}

/// 현재 상태가 템플릿의 배치와 이미 일치하는가(자동 복원 건너뛰기 판정).
bool layoutMatches(
    LayoutTemplate template, List<MonitorInfo> current, MatchResult match) {
  if (!match.canApply) return false;
  for (final entry in template.monitors) {
    final m = match.mapping[entry.identityKey];
    if (m == null) return false;
    final tx = entry.isPrimary ? 0 : entry.offsetX;
    final ty = entry.isPrimary ? 0 : entry.offsetY;
    // 위치는 드라이버 반올림을 고려해 근사 비교(kPositionTolerance).
    if (!positionNear(m.x, tx) ||
        !positionNear(m.y, ty) ||
        m.width != entry.width ||
        m.height != entry.height ||
        m.orientation != entry.orientation ||
        m.isPrimary != entry.isPrimary) {
      return false;
    }
  }
  return true;
}
