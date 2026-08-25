/// Windows 백엔드 — win32 패키지(win32 5.15) 기반 구현.
///
/// 열거/신원/적용 전략은 docs/01-research.md 참조.
///  - 열거: EnumDisplayDevices(어댑터→모니터) + EnumDisplaySettingsEx(ENUM_CURRENT_SETTINGS)
///  - 신원: EDD_GET_DEVICE_INTERFACE_NAME 인스턴스 경로 → 레지스트리 EDID → edid 키
///  - 적용: CDS_TEST → CDS_UPDATEREGISTRY|CDS_NORESET(주 모니터 마지막, CDS_SET_PRIMARY)
///         → ChangeDisplaySettingsEx(NULL) 일괄 적용 → verify 루프
library;

import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart';
import 'package:win32_registry/win32_registry.dart';

import 'display_backend.dart';
import 'edid.dart';
import 'models.dart';

const _edFlagInterfaceName = 0x00000001; // EDD_GET_DEVICE_INTERFACE_NAME
const _spiGetDesktopWallpaper = 0x0073; // SPI_GETDESKTOPWALLPAPER

const _dispChangeNames = {
  0: '성공',
  1: '재시작 필요',
  -1: '그래픽 하위 시스템 실패',
  -2: '지원되지 않는 모드',
  -3: '레지스트리 갱신 실패',
  -4: '잘못된 플래그 조합',
  -5: '잘못된 파라미터',
  -6: '듀얼뷰 충돌',
};

/// 신원 조회 결과: 신원 + UI 표시명.
typedef IdentityLookup = ({MonitorIdentity identity, String displayName});

class WindowsDisplayBackend implements DisplayBackend {
  static const _eventChannel = MethodChannel('display_alignment/events');

  final _events = StreamController<String>.broadcast();
  var _channelBound = false;

  @override
  BackendCapabilities get capabilities => const BackendCapabilities(
        canChangePositions: true,
        canChangeOrientation: true,
        canChangeResolution: true,
        canSetPrimary: true,
        canWatchEvents: true,
        identityMethod: 'EDID',
      );

  void _bindChannel() {
    if (_channelBound) return;
    _channelBound = true;
    _eventChannel.setMethodCallHandler((call) async {
      if (call.method == 'onDisplayEvent') {
        _events.add(call.arguments as String? ?? 'unknown');
      }
      return null;
    });
  }

  @override
  Stream<String> get displayEvents {
    _bindChannel();
    return _events.stream;
  }

  @override
  Future<String?> wallpaperPath() async {
    // SPI_GETDESKTOPWALLPAPER는 실제 표시 중인 이미지(슬라이드쇼 트랜스코딩본
    // 포함)를 돌려준다. 실패 시 레지스트리 원본 경로로 폴백.
    final buf = calloc<Uint16>(MAX_PATH + 1);
    try {
      if (SystemParametersInfo(
              _spiGetDesktopWallpaper, MAX_PATH + 1, buf.cast(), 0) !=
          0) {
        final s = buf.cast<Utf16>().toDartString();
        if (s.isNotEmpty) return s;
      }
    } finally {
      calloc.free(buf);
    }
    try {
      final key = Registry.openPath(RegistryHive.currentUser,
          path: r'Control Panel\Desktop');
      return key.getStringValue('Wallpaper');
    } on WindowsException {
      return null;
    }
  }

  @override
  Future<List<MonitorInfo>> enumerate() async {
    final result = <MonitorInfo>[];

    final adapter = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
    final monitor = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
    final iface = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
    final devmode = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();

    try {
      for (var i = 0; EnumDisplayDevices(nullptr, i, adapter, 0) != 0; i++) {
        final adapterName = adapter.ref.DeviceName.toNativeUtf16();
        try {
          for (var j = 0;
              EnumDisplayDevices(adapterName, j, monitor, 0) != 0;
              j++) {
            if (monitor.ref.StateFlags & DISPLAY_DEVICE_ACTIVE == 0) continue;

            final instancePath = _instancePathOf(adapterName, j, iface);
            if (EnumDisplaySettingsEx(
                    adapterName, ENUM_CURRENT_SETTINGS, devmode, 0) ==
                0) {
              continue;
            }
            final m = devmode.ref;
            final lookup = _identityFor(instancePath, monitor.ref.DeviceString);

            result.add(MonitorInfo(
              identity: lookup.identity,
              deviceName: adapter.ref.DeviceName,
              displayName: lookup.displayName,
              x: m.dmPosition.x,
              y: m.dmPosition.y,
              width: m.dmPelsWidth,
              height: m.dmPelsHeight,
              orientation: Orientation.fromValue(m.dmDisplayOrientation),
              frequency: m.dmDisplayFrequency,
              isPrimary: m.dmPosition.x == 0 && m.dmPosition.y == 0,
            ));
          }
        } finally {
          calloc.free(adapterName);
        }
      }
    } finally {
      calloc.free(adapter);
      calloc.free(monitor);
      calloc.free(iface);
      calloc.free(devmode);
    }
    return result;
  }

  String _instancePathOf(
      Pointer<Utf16> adapterName, int monitorIndex, Pointer<DISPLAY_DEVICE> iface) {
    if (EnumDisplayDevices(
            adapterName, monitorIndex, iface, _edFlagInterfaceName) ==
        0) {
      return '';
    }
    // \\?\DISPLAY#AYA0109#5&b3fed07&0&UID256#{guid} → DISPLAY\AYA0109\5&b3fed07&0&UID256
    final parts = iface.ref.DeviceID.split('#');
    if (parts.length >= 3 && parts[0].startsWith(r'\\?\')) {
      return '${parts[0].substring(4)}\\${parts[1]}\\${parts[2]}';
    }
    return '';
  }

  IdentityLookup _identityFor(String instancePath, String genericName) {
    if (instancePath.isEmpty) {
      return (
        identity: MonitorIdentity.unreliable('instance:<empty>'),
        displayName: genericName
      );
    }
    EdidInfo? edid;
    try {
      final key = Registry.openPath(RegistryHive.localMachine,
          path: r'SYSTEM\CurrentControlSet\Enum'
              '\\$instancePath'
              r'\Device Parameters');
      final bytes = key.getBinaryValue('EDID');
      if (bytes != null) edid = parseEdid(bytes);
    } on WindowsException {
      // EDID 없는 가상 디스플레이 등 — fallback 키로.
    }
    if (edid == null) {
      return (
        identity: MonitorIdentity.unreliable('instance:$instancePath'),
        displayName: genericName
      );
    }
    return (
      identity: MonitorIdentity(
        identityKey: edid.identityKey,
        fallbackKey: 'instance:$instancePath',
        reliable: edid.hasSerial,
      ),
      displayName: edid.modelName.isNotEmpty ? edid.modelName : genericName,
    );
  }

  @override
  Future<ApplyResult> apply(List<MonitorTarget> targets) async {
    final validationError = _validate(targets);
    if (validationError != null) {
      return ApplyResult(success: false, error: validationError);
    }

    // 주 모니터가 마지막에 등록되도록 정렬(재기준 안정성, docs/04 §5).
    final ordered = [...targets]..sort(
        (a, b) => (a.isPrimary ? 1 : 0).compareTo(b.isPrimary ? 1 : 0));

    for (final t in ordered) {
      final devmode = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
      final devicePtr = t.deviceName.toNativeUtf16();
      try {
        if (EnumDisplaySettingsEx(
                devicePtr, ENUM_CURRENT_SETTINGS, devmode, 0) ==
            0) {
          return ApplyResult(
              success: false,
              error: '현재 모드를 읽지 못했습니다',
              failedDevice: t.deviceName);
        }
        _writeTarget(devmode.ref, t, includeFrequency: true);
        var rc = ChangeDisplaySettingsEx(
            devicePtr, devmode, 0, CDS_TEST, nullptr);
        if (rc != DISP_CHANGE_SUCCESSFUL) {
          // 목표 주사율이 새 배치·회전에서 불가능할 수 있다 → 주사율 유지로 재시도.
          _writeTarget(devmode.ref, t, includeFrequency: false);
          rc = ChangeDisplaySettingsEx(devicePtr, devmode, 0, CDS_TEST, nullptr);
          if (rc != DISP_CHANGE_SUCCESSFUL) {
            return ApplyResult(
                success: false,
                error: '모드 검증 실패: ${_dispChangeNames[rc] ?? '코드 $rc'}',
                failedDevice: t.deviceName);
          }
          _register(devicePtr, devmode, t, includeFrequency: false);
        } else {
          _register(devicePtr, devmode, t, includeFrequency: true);
        }
      } finally {
        calloc.free(devicePtr);
        calloc.free(devmode);
      }
    }

    // 일괄 적용.
    final applied =
        ChangeDisplaySettingsEx(nullptr, nullptr, 0, 0, nullptr);
    if (applied != DISP_CHANGE_SUCCESSFUL) {
      return ApplyResult(
          success: false,
          error: '일괄 적용 실패: ${_dispChangeNames[applied] ?? '코드 $applied'}');
    }

    // verify 루프 — 적용은 비동기로 확정된다 (리스크 R1 완화).
    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(
          Duration(milliseconds: attempt == 0 ? 800 : 1200));
      final current = await enumerate();
      if (_matches(current, targets)) {
        return ApplyResult(success: true, appliedLayout: current);
      }
      ChangeDisplaySettingsEx(nullptr, nullptr, 0, 0, nullptr);
    }
    final finalState = await enumerate();
    return ApplyResult(
        success: false,
        error: '적용 후 상태가 목표와 일치하지 않습니다',
        appliedLayout: finalState);
  }

  void _register(Pointer<Utf16> devicePtr, Pointer<DEVMODE> devmode,
      MonitorTarget t, {required bool includeFrequency}) {
    final flags =
        CDS_UPDATEREGISTRY | CDS_NORESET | (t.isPrimary ? CDS_SET_PRIMARY : 0);
    final rc = ChangeDisplaySettingsEx(devicePtr, devmode, 0, flags, nullptr);
    if (rc != DISP_CHANGE_SUCCESSFUL) {
      throw BackendException(
          '레지스트리 등록 실패: ${_dispChangeNames[rc] ?? '코드 $rc'}');
    }
  }

  /// devmode에 목표값을 반영한다. 제시(presented) 크기를 그대로 기입한다
  /// (회전 인코딩 규칙은 docs/01-research.md 3.2절 — 제시 크기가 dmPels*다).
  void _writeTarget(DEVMODE dm, MonitorTarget t,
      {required bool includeFrequency}) {
    dm.dmFields = DM_POSITION |
        DM_PELSWIDTH |
        DM_PELSHEIGHT |
        DM_DISPLAYORIENTATION |
        DM_BITSPERPEL |
        (includeFrequency ? DM_DISPLAYFREQUENCY : 0);
    dm.dmPosition
      ..x = t.x
      ..y = t.y;
    dm.dmPelsWidth = t.width;
    dm.dmPelsHeight = t.height;
    dm.dmDisplayOrientation = t.orientation.value;
    if (includeFrequency) dm.dmDisplayFrequency = t.frequency;
  }

  String? _validate(List<MonitorTarget> targets) {
    if (targets.isEmpty) return '적용할 모니터가 없습니다';
    final primaries = targets.where((t) => t.isPrimary).length;
    if (primaries != 1) return '주 모니터가 정확히 한 대여야 합니다 (현재 $primaries대)';
    for (var i = 0; i < targets.length; i++) {
      final a = targets[i];
      for (var j = i + 1; j < targets.length; j++) {
        final b = targets[j];
        final overlapX = a.x < b.x + b.width && b.x < a.x + a.width;
        final overlapY = a.y < b.y + b.height && b.y < a.y + a.height;
        if (overlapX && overlapY) return '모니터 ${i + 1}과(와) ${j + 1}이(가) 겹칩니다';
      }
    }
    return null;
  }

  bool _matches(List<MonitorInfo> current, List<MonitorTarget> targets) {
    if (current.length != targets.length) return false;
    for (final t in targets) {
      final m =
          current.where((c) => c.identity.identityKey == t.identityKey).toList();
      if (m.length != 1) return false;
      final c = m.first;
      // 위치는 드라이버 반올림을 고려해 근사 비교(kPositionTolerance).
      if (!positionNear(c.x, t.x) ||
          !positionNear(c.y, t.y) ||
          c.width != t.width ||
          c.height != t.height ||
          c.orientation != t.orientation) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _events.close();
  }
}
