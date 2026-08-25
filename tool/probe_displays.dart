// 개발용 프로브 — 이 머신의 디스플레이 열거 결과를 덤프한다.
// dart run tool/probe_displays.dart
// ignore_for_file: avoid_print

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import 'package:win32_registry/win32_registry.dart';

const eddGetDeviceInterfaceName = 0x00000001;

/// EDID에서 안정적 신원을 추출한다.
({String manufacturer, int product, int serial, String serialStr, String model}) parseEdid(
    List<int> e) {
  String mfr(int v) => String.fromCharCodes([
        0x40 + ((v >> 10) & 0x1f),
        0x40 + ((v >> 5) & 0x1f),
        0x40 + (v & 0x1f),
      ]);
  final manufacturer = mfr((e[8] << 8) | e[9]);
  final product = e[10] | (e[11] << 8);
  final serial = e[12] | (e[13] << 8) | (e[14] << 16) | (e[15] << 24);
  var serialStr = '';
  var model = '';
  for (var d = 54; d + 18 <= 128; d += 18) {
    if (e[d] == 0 && e[d + 1] == 0 && e[d + 2] == 0) {
      final s = String.fromCharCodes(e.sublist(d + 5, d + 18))
          .replaceAll(RegExp(r'[\x00-\x1f\r\n]'), '')
          .trim();
      if (e[d + 3] == 0xff) serialStr = s;
      if (e[d + 3] == 0xfc) model = s;
    }
  }
  return (
    manufacturer: manufacturer,
    product: product,
    serial: serial,
    serialStr: serialStr,
    model: model
  );
}

void dumpEdid(String ifaceDeviceId) {
  // \\?\DISPLAY#AYA0109#5&b3fed07&0&UID256#{guid} → 인스턴스 경로 조립
  final parts = ifaceDeviceId.split('#');
  if (parts.length < 3 || parts[0] != r'\\?\DISPLAY') return;
  final instancePath = 'DISPLAY\\${parts[1]}\\${parts[2]}';
  final keyPath =
      r'SYSTEM\CurrentControlSet\Enum' '\\$instancePath';
  try {
    final key = Registry.openPath(RegistryHive.localMachine,
        path: keyPath + r'\Device Parameters');
    final edid = key.getBinaryValue('EDID');
    if (edid == null) {
      print('      EDID: <null>');
    } else {
      final id = parseEdid(edid);
      print('      EDID[${edid.length}B] $instancePath');
      print('        mfr=${id.manufacturer} product=0x${id.product.toRadixString(16)} '
          'serial=${id.serial} serialStr="${id.serialStr}" model="${id.model}"');
    }
  } on WindowsException catch (ex) {
    print('      EDID read failed: $ex');
  }
}

void dumpDevice(String tag, DISPLAY_DEVICE d) {
  print('$tag name=${d.DeviceName}');
  print('  string=${d.DeviceString}');
  print('  DeviceID=${d.DeviceID}');
  print('  DeviceKey=${d.DeviceKey}');
  print('  flags=0x${d.StateFlags.toRadixString(16)} '
      '(ATTACHED=${d.StateFlags & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP != 0} '
      'ACTIVE=${d.StateFlags & DISPLAY_DEVICE_ACTIVE != 0})');
}

void main() {
  final adapter = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final monitor = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final devmode = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();

  for (var i = 0; EnumDisplayDevices(nullptr, i, adapter, 0) != 0; i++) {
    final adapterNamePtr = adapter.ref.DeviceName.toNativeUtf16();
    print('[adapter $i] ${adapter.ref.DeviceName} | ${adapter.ref.DeviceString}');

    for (var j = 0;
        EnumDisplayDevices(adapterNamePtr, j, monitor, 0) != 0;
        j++) {
      dumpDevice('  [monitor $j]', monitor.ref);

      final ifDev =
          calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
      if (EnumDisplayDevices(
              adapterNamePtr, j, ifDev, eddGetDeviceInterfaceName) !=
          0) {
        print('  IFACE: ${ifDev.ref.DeviceID}');
        dumpEdid(ifDev.ref.DeviceID);
      }
      calloc.free(ifDev);
    }

    if (EnumDisplaySettingsEx(
            adapterNamePtr, ENUM_CURRENT_SETTINGS, devmode, 0) !=
        0) {
      final m = devmode.ref;
      print('  mode: pos=(${m.dmPosition.x},${m.dmPosition.y}) '
          'size=${m.dmPelsWidth}x${m.dmPelsHeight} '
          'orient=${m.dmDisplayOrientation} freq=${m.dmDisplayFrequency} '
          'bpp=${m.dmBitsPerPel} fields=0x${m.dmFields.toRadixString(16)}');
    }
    calloc.free(adapterNamePtr);
  }

  print('=== HMONITOR rects ===');
  final results = <String>[];
  final cb = NativeCallable<MONITORENUMPROC>.isolateLocal(
      (int hMonitor, int hdc, Pointer<NativeType> rect, int data) {
    final mi = calloc<MONITORINFOEX>()..ref.monitorInfo.cbSize = sizeOf<MONITORINFOEX>();
    if (GetMonitorInfo(hMonitor, mi.cast<MONITORINFO>()) != 0) {
      final r = mi.ref.monitorInfo.rcMonitor;
      results.add('hmon=0x${hMonitor.toRadixString(16)} '
          'device=${mi.ref.szDevice} '
          'rect=(${r.left},${r.top})-(${r.right},${r.bottom}) '
          'primary=${mi.ref.monitorInfo.dwFlags & MONITORINFOF_PRIMARY != 0}');
    }
    calloc.free(mi);
    return 1;
  }, exceptionalReturn: 0);
  EnumDisplayMonitors(0, nullptr, cb.nativeFunction, 0);
  cb.close();
  for (final r in results) {
    print(r);
  }

  calloc.free(adapter);
  calloc.free(monitor);
  calloc.free(devmode);
}
