/// OS 중립 데이터 모델.
///
/// 모든 좌표/크기는 '제시된(presented, 회전 반영) 데스크톱 물리 픽셀'을 의미한다.
/// 백엔드 구현은 이 모델로만 UI/서비스 계층과 통신한다 (docs/04-architecture 참조).
library;

/// 모니터 회전 방향. Windows DEVMODE dmDisplayOrientation 값과 일치.
enum Orientation {
  landscape(0),
  portrait90(1),
  landscape180(2),
  portrait270(3);

  const Orientation(this.value);
  final int value;

  static Orientation fromValue(int v) =>
      Orientation.values.firstWhere((o) => o.value == v,
          orElse: () => Orientation.landscape);

  bool get isSideways => this == portrait90 || this == portrait270;

  /// 회전 시 제시되는 가로/세로 크기.
  (int, int) applyToSize(int w, int h) =>
      isSideways ? (h, w) : (w, h);
}

/// 모니터의 안정적 신원.
class MonitorIdentity {
  const MonitorIdentity({
    required this.identityKey,
    this.fallbackKey,
    required this.reliable,
  });

  /// 1순위 키: "edid:<제조사>-<제품코드>-<시리얼|시리얼문자열>"
  final String identityKey;

  /// fallback 키: "instance:<인스턴스 경로>" (포트 의존)
  final String? fallbackKey;

  /// EDID 시리얼 확보 여부. false면 포트 기반 매칭(신뢰도 낮음)임을 UI에 알린다.
  final bool reliable;

  factory MonitorIdentity.unreliable(String fallbackKey) => MonitorIdentity(
        identityKey: fallbackKey,
        fallbackKey: fallbackKey,
        reliable: false,
      );
}

/// 열거된 모니터 한 대의 스냅샷.
class MonitorInfo {
  const MonitorInfo({
    required this.identity,
    required this.deviceName,
    required this.displayName,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.orientation,
    required this.frequency,
    required this.isPrimary,
  });

  final MonitorIdentity identity;

  /// GDI 장치 이름("\\.\DISPLAY1") — 세션 내에서만 유효한 조인 키. 저장 금지.
  final String deviceName;
  final String displayName;

  final int x;
  final int y;
  final int width;
  final int height;
  final Orientation orientation;
  final int frequency;
  final bool isPrimary;

  MonitorInfo copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    Orientation? orientation,
    int? frequency,
    bool? isPrimary,
  }) =>
      MonitorInfo(
        identity: identity,
        deviceName: deviceName,
        displayName: displayName,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        orientation: orientation ?? this.orientation,
        frequency: frequency ?? this.frequency,
        isPrimary: isPrimary ?? this.isPrimary,
      );
}

/// 템플릿에 저장되는 모니터 항목. 위치는 템플릿 주 모니터 기준 상대 오프셋.
class MonitorTemplateEntry {
  const MonitorTemplateEntry({
    required this.identityKey,
    this.fallbackKey,
    required this.displayName,
    required this.offsetX,
    required this.offsetY,
    required this.width,
    required this.height,
    required this.orientation,
    required this.frequency,
    required this.isPrimary,
  });

  final String identityKey;
  final String? fallbackKey;
  final String displayName;
  final int offsetX;
  final int offsetY;
  final int width;
  final int height;
  final Orientation orientation;
  final int frequency;
  final bool isPrimary;

  factory MonitorTemplateEntry.fromMonitor(MonitorInfo m, int anchorX,
          int anchorY) =>
      MonitorTemplateEntry(
        identityKey: m.identity.identityKey,
        fallbackKey: m.identity.fallbackKey,
        displayName: m.displayName,
        offsetX: m.x - anchorX,
        offsetY: m.y - anchorY,
        width: m.width,
        height: m.height,
        orientation: m.orientation,
        frequency: m.frequency,
        isPrimary: m.isPrimary,
      );

  Map<String, dynamic> toJson() => {
        'identityKey': identityKey,
        'fallbackKey': fallbackKey,
        'displayName': displayName,
        'offsetX': offsetX,
        'offsetY': offsetY,
        'width': width,
        'height': height,
        'orientation': orientation.value,
        'frequency': frequency,
        'isPrimary': isPrimary,
      };

  factory MonitorTemplateEntry.fromJson(Map<String, dynamic> j) =>
      MonitorTemplateEntry(
        identityKey: j['identityKey'] as String,
        fallbackKey: j['fallbackKey'] as String?,
        displayName: j['displayName'] as String? ?? '',
        offsetX: j['offsetX'] as int? ?? 0,
        offsetY: j['offsetY'] as int? ?? 0,
        width: j['width'] as int? ?? 0,
        height: j['height'] as int? ?? 0,
        orientation: Orientation.fromValue(j['orientation'] as int? ?? 0),
        frequency: j['frequency'] as int? ?? 60,
        isPrimary: j['isPrimary'] as bool? ?? false,
      );
}

/// 저장된 배치 템플릿.
class LayoutTemplate {
  const LayoutTemplate({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.monitors,
    this.schemaVersion = 1,
  });

  final int schemaVersion;
  final String id;
  final String name;
  final DateTime createdAt;
  final List<MonitorTemplateEntry> monitors;

  MonitorTemplateEntry? get primary =>
      monitors.firstWhere((m) => m.isPrimary, orElse: () => monitors.first);

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'monitors': monitors.map((m) => m.toJson()).toList(),
      };

  factory LayoutTemplate.fromJson(Map<String, dynamic> j) => LayoutTemplate(
        schemaVersion: j['schemaVersion'] as int? ?? 1,
        id: j['id'] as String,
        name: j['name'] as String? ?? j['id'],
        createdAt:
            DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
        monitors: (j['monitors'] as List<dynamic>? ?? [])
            .map((e) => MonitorTemplateEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// 캔버스 편집 결과 — 적용 대상 절대 배치.
class MonitorTarget {
  const MonitorTarget({
    required this.identityKey,
    required this.deviceName,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.orientation,
    required this.frequency,
    required this.isPrimary,
  });

  final String identityKey;
  final String deviceName;
  final int x;
  final int y;
  final int width;
  final int height;
  final Orientation orientation;
  final int frequency;
  final bool isPrimary;

  factory MonitorTarget.fromInfo(MonitorInfo m) => MonitorTarget(
        identityKey: m.identity.identityKey,
        deviceName: m.deviceName,
        x: m.x,
        y: m.y,
        width: m.width,
        height: m.height,
        orientation: m.orientation,
        frequency: m.frequency,
        isPrimary: m.isPrimary,
      );

  /// 템플릿 재기준: 주 모니터는 (0,0), 나머지는 저장된 오프셋 그대로.
  /// entry의 width/height는 이미 제시(회전 반영) 크기이므로 그대로 사용한다.
  factory MonitorTarget.fromTemplate(
          MonitorTemplateEntry e, String deviceName) =>
      MonitorTarget(
        identityKey: e.identityKey,
        deviceName: deviceName,
        x: e.isPrimary ? 0 : e.offsetX,
        y: e.isPrimary ? 0 : e.offsetY,
        width: e.width,
        height: e.height,
        orientation: e.orientation,
        frequency: e.frequency,
        isPrimary: e.isPrimary,
      );
}

/// 적용 결과.
class ApplyResult {
  const ApplyResult({
    required this.success,
    this.error,
    this.failedDevice,
    this.appliedLayout,
  });

  final bool success;
  final String? error;
  final String? failedDevice;
  final List<MonitorInfo>? appliedLayout;
}

/// 위치 비교 허용 오차(px).
/// 일부 드라이버는 요청 좌표를 인접 픽셀로 반올림한다(예: AYANEO 가상
/// 데스크톱에서 y가 1px 어긋남). 시각적으로 동일한 배치를 '불일치'로
/// 오판하면 복원이 영구 실패·무한 재시도가 되므로 근사 일치를 허용한다.
const int kPositionTolerance = 2;

/// 두 위치가 허용 오차 안에서 같은지.
bool positionNear(int a, int b) => (a - b).abs() <= kPositionTolerance;
