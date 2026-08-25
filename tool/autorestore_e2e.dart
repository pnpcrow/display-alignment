// 자동 복원 E2E 검증 도구 (docs/05 수동테스트 E 항목 자동화).
//
//  prepare : 현재 배치 = 테스트 템플릿 작성 + 활성화 (앱 실행 전)
//  move    : 모니터를 +60px 이동(Windows 설정과 동일한 API 경로) 후 위치 폴링
//  cleanup : 설정 원복(활성 해제) + 테스트 템플릿 삭제
//
// dart run tool/autorestore_e2e.dart prepare|move|cleanup
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:display_alignment/core/edid.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import 'package:win32_registry/win32_registry.dart';

const appDir = String.fromEnvironment(
    'APP_DIR'); // dart run --define=APP_DIR=... 로 전달
const testTemplateId = 't-autorestore-probe';
const edFlagInterfaceName = 0x00000001;

class Mon {
  Mon(this.device, this.identityKey, this.name, this.x, this.y, this.w, this.h,
      this.orient, this.freq, this.primary);
  final String device, identityKey, name;
  final int x, y, w, h, orient, freq;
  final bool primary;
}

/// 앱의 backend_windows와 동일한 방식으로 EDID 신원 키를 만든다.
String identityOf(Pointer<Utf16> adapterName, int monitorIndex) {
  final iface = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  try {
    if (EnumDisplayDevices(adapterName, monitorIndex, iface,
            edFlagInterfaceName) ==
        0) {
      return 'instance:unknown';
    }
    final parts = iface.ref.DeviceID.split('#');
    if (parts.length < 3 || !parts[0].startsWith(r'\\?\')) {
      return 'instance:unknown';
    }
    final instance = '${parts[0].substring(4)}\\${parts[1]}\\${parts[2]}';
    try {
      final key = Registry.openPath(RegistryHive.localMachine,
          path: r'SYSTEM\CurrentControlSet\Enum'
              '\\$instance'
              r'\Device Parameters');
      final bytes = key.getBinaryValue('EDID');
      if (bytes != null) {
        final edid = parseEdid(bytes);
        if (edid != null) return edid.identityKey;
      }
    } on WindowsException {
      // EDID 없음 → fallback
    }
    return 'instance:$instance';
  } finally {
    calloc.free(iface);
  }
}

List<Mon> enumerate() {
  final out = <Mon>[];
  final adapter = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final monitor = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final dm = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
  try {
    for (var i = 0; EnumDisplayDevices(nullptr, i, adapter, 0) != 0; i++) {
      final name = adapter.ref.DeviceName.toNativeUtf16();
      try {
        if (EnumDisplayDevices(name, 0, monitor, 0) == 0 ||
            monitor.ref.StateFlags & DISPLAY_DEVICE_ACTIVE == 0) {
          continue;
        }
        if (EnumDisplaySettingsEx(name, ENUM_CURRENT_SETTINGS, dm, 0) == 0) {
          continue;
        }
        final m = dm.ref;
        out.add(Mon(
          adapter.ref.DeviceName,
          identityOf(name, 0),
          monitor.ref.DeviceString,
          m.dmPosition.x,
          m.dmPosition.y,
          m.dmPelsWidth,
          m.dmPelsHeight,
          m.dmDisplayOrientation,
          m.dmDisplayFrequency,
          m.dmPosition.x == 0 && m.dmPosition.y == 0,
        ));
      } finally {
        calloc.free(name);
      }
    }
  } finally {
    calloc.free(adapter);
    calloc.free(monitor);
    calloc.free(dm);
  }
  return out;
}

Mon? findByOffset({required int w, required int h}) {
  final list = enumerate();
  for (final m in list) {
    if (m.w == w && m.h == h && !m.primary) return m;
  }
  return list.isNotEmpty ? list.first : null;
}

/// [targetDevice] 위치를 (dx,dy)만큼 이동 — Windows 설정 앱과 동일한 경로.
/// 전체 모드 필드를 함께 기입해야 실제 적용된다(앱 backend와 동일).
/// [immediate]가 true면 NORESET 2단계 대신 단일 호출로 즉시 적용.
void moveBy(String targetDevice, int dx, int dy, {bool immediate = false}) {
  final dm = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
  final dev = targetDevice.toNativeUtf16();
  try {
    if (EnumDisplaySettingsEx(dev, ENUM_CURRENT_SETTINGS, dm, 0) == 0) {
      throw StateError('mode read failed');
    }
    dm.ref.dmPosition.x += dx;
    dm.ref.dmPosition.y += dy;
    dm.ref.dmFields = DM_POSITION |
        DM_PELSWIDTH |
        DM_PELSHEIGHT |
        DM_DISPLAYORIENTATION |
        DM_BITSPERPEL |
        DM_DISPLAYFREQUENCY;
    if (immediate) {
      final rc = ChangeDisplaySettingsEx(dev, dm, 0, CDS_UPDATEREGISTRY, nullptr);
      print('immediate move rc=$rc');
    } else {
      final rc1 = ChangeDisplaySettingsEx(
          dev, dm, 0, CDS_UPDATEREGISTRY | CDS_NORESET, nullptr);
      final rc2 = ChangeDisplaySettingsEx(nullptr, nullptr, 0, 0, nullptr);
      print('move rc=$rc1 apply rc=$rc2');
    }
  } finally {
    calloc.free(dev);
    calloc.free(dm);
  }
}

void prepare() {
  final monitors = enumerate();
  if (monitors.isEmpty) throw StateError('모니터 없음');
  final primary =
      monitors.firstWhere((m) => m.primary, orElse: () => monitors.first);
  final templates = Directory('$appDir\\templates')..createSync(recursive: true);
  final tpl = {
    'schemaVersion': 1,
    'id': testTemplateId,
    'name': '__자동복원_테스트__',
    'createdAt': DateTime.now().toIso8601String(),
    'monitors': [
      for (final m in monitors)
        {
          'identityKey': m.identityKey,
          'fallbackKey': 'instance:probe-${m.device}',
          'displayName': '${m.device} ${m.w}x${m.h}',
          'offsetX': m.x - primary.x,
          'offsetY': m.y - primary.y,
          'width': m.w,
          'height': m.h,
          'orientation': m.orient,
          'frequency': m.freq,
          'isPrimary': m.primary,
        }
    ],
  };
  File('${templates.path}\\$testTemplateId.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(tpl));
  File('$appDir\\settings.json').writeAsStringSync(jsonEncode({
    'autoRestore': true,
    'activeTemplateId': testTemplateId,
    'language': 'ko',
    'notifyOnRestore': true,
  }));
  print('prepared: template=${monitors.length}대 활성화');
  for (final m in monitors) {
    print('  ${m.device} (${m.w}x${m.h}) @(${m.x},${m.y}) '
        'orient=${m.orient} primary=${m.primary}');
  }
}

void move(String mode) {
  final int w, h;
  switch (mode) {
    case 'qhd':
      w = 960;
      h = 640;
    case 'immediate':
      w = 1920;
      h = 1080;
    default:
      w = 1920;
      h = 1080;
  }
  final target = findByOffset(w: w, h: h);
  if (target == null) throw StateError('대상 모니터 없음');
  final baseX = target.x;
  print('target=${target.device} base=($baseX,${target.y}) mode=$mode');
  moveBy(target.device, 60, 0, immediate: mode == 'immediate');

  // 초고해상도 관측(50ms×2s): 적용 자체가 무시되는지, 적용 후 외부
  // 프로세스(예: StarDesk)가 되돌리는지 구분한다.
  final sw = Stopwatch()..start();
  var movedSeen = false;
  var restoredAt = -1.0;
  for (var i = 0; i < 40; i++) {
    final cur = findByOffset(w: w, h: h);
    if (cur != null && cur.x != baseX && !movedSeen) {
      movedSeen = true;
      print('t+${(sw.elapsedMilliseconds / 1000.0).toStringAsFixed(2)}s '
          'MOVE OBSERVED x=${cur.x}');
    }
    sleep(const Duration(milliseconds: 50));
  }
  print('fast-scan(2s): movedObserved=$movedSeen');

  for (var i = 0; i < 66; i++) {
    final cur = findByOffset(w: w, h: h);
    if (cur != null) {
      final t = sw.elapsedMilliseconds / 1000.0;
      final moved = cur.x != baseX;
      if (moved) movedSeen = true;
      if (i % 4 == 0 || moved != movedSeen) {
        print('t+${t.toStringAsFixed(1)}s x=${cur.x}'
            '${moved ? '' : movedSeen ? ' == 복원됨!' : ' (미이동?)'}');
      }
      if (movedSeen && cur.x == baseX) {
        restoredAt = t;
        break;
      }
    }
    sleep(const Duration(milliseconds: 500));
  }
  if (!movedSeen) {
    print('RESULT: MOVE-UNOBSERVED — 이동이 관측되지 않음 (이동 실패 또는 즉시 복원)');
  } else if (restoredAt > 0) {
    print('RESULT: RESTORED at t+${restoredAt.toStringAsFixed(1)}s '
        '(이벤트 경로=${restoredAt <= 10 ? "빠름/정상" : "느림(폴링)"})');
  } else {
    print('RESULT: NOT-RESTORED within 35s — 자동 복원 실패');
  }
}

void observe(String mode) {
  final int w, h;
  switch (mode) {
    case 'qhd':
      w = 960;
      h = 640;
    default:
      w = 1920;
      h = 1080;
  }
  print('observe mode=$mode (이동 없이 위치만 폴링)');
  final sw = Stopwatch()..start();
  var last = -1;
  for (var i = 0; i < 60; i++) {
    final cur = findByOffset(w: w, h: h);
    if (cur != null && cur.x != last) {
      print('t+${(sw.elapsedMilliseconds / 1000.0).toStringAsFixed(1)}s x=${cur.x}');
      last = cur.x;
    }
    sleep(const Duration(milliseconds: 500));
  }
}

void cleanup() {
  final f = File('$appDir\\templates\\$testTemplateId.json');
  if (f.existsSync()) f.deleteSync();
  File('$appDir\\settings.json').writeAsStringSync(jsonEncode({
    'autoRestore': true,
    'activeTemplateId': null,
    'language': 'ko',
    'notifyOnRestore': true,
  }));
  for (final m in enumerate()) {
    print('  ${m.device} @(${m.x},${m.y}) ${m.w}x${m.h}');
  }
  print('cleanup 완료');
}

void main(List<String> args) {
  if (appDir.isEmpty) {
    stderr.writeln('APP_DIR 정의 필요: dart run --define=APP_DIR=<경로> ...');
    exit(2);
  }
  // DPI 비인식 프로세스의 디스플레이 API 좌표는 가상화될 수 있다 —
  // 앱(PerMonitorV2)과 동일 조건을 만들기 위해 선언.
  SetProcessDPIAware();
  switch (args.firstOrNull) {
    case 'prepare':
      prepare();
    case 'move':
      move(args.length > 1 ? args[1] : 'fhd');
    case 'observe':
      observe(args.length > 1 ? args[1] : 'fhd');
    case 'dump':
      for (final m in enumerate()) {
        print('${m.device} (${m.w}x${m.h}) @(${m.x},${m.y}) orient=${m.orient} primary=${m.primary}');
      }
    case 'cleanup':
      cleanup();
    default:
      stderr.writeln('usage: prepare|move|observe|cleanup');
      exit(2);
  }
}
