/// OS 중립 디스플레이 백엔드 인터페이스.
///
/// Windows/macOS/Linux 구현이 같은 계약을 공유한다 (docs/04-architecture §1).
/// UI와 서비스 계층은 이 인터페이스만 의존하며, OS별 기능 차이는
/// [BackendCapabilities]로 선언적으로 처리한다 (리스크 R10).
library;

import 'models.dart';

/// 백엔드가 제공할 수 있는 기능.
class BackendCapabilities {
  const BackendCapabilities({
    required this.canChangePositions,
    required this.canChangeOrientation,
    required this.canChangeResolution,
    required this.canSetPrimary,
    required this.canWatchEvents,
    required this.identityMethod,
  });

  final bool canChangePositions;
  final bool canChangeOrientation;
  final bool canChangeResolution;
  final bool canSetPrimary;
  final bool canWatchEvents;

  /// 신원 식별 방식 설명(예: "EDID", "포트") — UI 표시용.
  final String identityMethod;
}

/// 디스플레이 백엔드 오류.
class BackendException implements Exception {
  BackendException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => code == null ? message : '$message (code=$code)';
}

abstract class DisplayBackend {
  BackendCapabilities get capabilities;

  /// 현재 활성 모니터를 열거한다. 좌표는 물리 픽셀(회전 반영).
  Future<List<MonitorInfo>> enumerate();

  /// 목표 배치를 적용한다. 검증→CDS 등록→일괄 적용→verify를 백엔드/적용 계층이 수행한다.
  Future<ApplyResult> apply(List<MonitorTarget> targets);

  /// OS 원본 이벤트 스트림(있는 경우). Watchdog이 소비한다.
  Stream<String> get displayEvents;

  /// 현재 바탕화면 이미지 파일 경로(캔버스 미리보기용). 없으면 null.
  /// 기본 구현은 미지원(null) — Windows 구현이 제공한다.
  Future<String?> wallpaperPath() async => null;

  /// 백엔드 리소스 해제.
  void dispose() {}
}
