// AYANEOFHD(1920x1080) 이동 특이성 진단 — 방향별 시도 + 전체 열거.
// dart run tool/probe_move_fhd.dart
// ignore_for_file: avoid_print

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

void dump(String tag) {
  final adapter = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final monitor = calloc<DISPLAY_DEVICE>()..ref.cb = sizeOf<DISPLAY_DEVICE>();
  final dm = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
  print('--- $tag ---');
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
        print('${adapter.ref.DeviceName} ${monitor.ref.DeviceID} '
            '@(${m.dmPosition.x},${m.dmPosition.y}) '
            '${m.dmPelsWidth}x${m.dmPelsHeight} orient=${m.dmDisplayOrientation}');
      } finally {
        calloc.free(name);
      }
    }
  } finally {
    calloc.free(adapter);
    calloc.free(monitor);
    calloc.free(dm);
  }
}

void tryMove(String device, int dx, int dy, String label) {
  final dm = calloc<DEVMODE>()..ref.dmSize = sizeOf<DEVMODE>();
  final dev = device.toNativeUtf16();
  try {
    if (EnumDisplaySettingsEx(dev, ENUM_CURRENT_SETTINGS, dm, 0) == 0) return;
    dm.ref.dmPosition.x += dx;
    dm.ref.dmPosition.y += dy;
    dm.ref.dmFields = DM_POSITION |
        DM_PELSWIDTH |
        DM_PELSHEIGHT |
        DM_DISPLAYORIENTATION |
        DM_BITSPERPEL |
        DM_DISPLAYFREQUENCY;
    final test = ChangeDisplaySettingsEx(dev, dm, 0, CDS_TEST, nullptr);
    final rc1 = ChangeDisplaySettingsEx(
        dev, dm, 0, CDS_UPDATEREGISTRY | CDS_NORESET, nullptr);
    final rc2 = ChangeDisplaySettingsEx(nullptr, nullptr, 0, 0, nullptr);
    print('$label: test=$test reg=$rc1 apply=$rc2');
  } finally {
    calloc.free(dev);
    calloc.free(dm);
  }
}

String? findDevice(int w, int h) {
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
        if (dm.ref.dmPelsWidth == w && dm.ref.dmPelsHeight == h) {
          return adapter.ref.DeviceName;
        }
      } finally {
        calloc.free(name);
      }
    }
  } finally {
    calloc.free(adapter);
    calloc.free(monitor);
    calloc.free(dm);
  }
  return null;
}

void main() {
  SetProcessDPIAware();
  dump('시작 상태');
  final fhd = findDevice(1920, 1080);
  if (fhd == null) {
    print('1920x1080 없음');
    return;
  }
  sleep(const Duration(milliseconds: 500));
  tryMove(fhd, 0, 60, 'FHD y+60'); // 아래로
  sleep(const Duration(milliseconds: 700));
  dump('FHD y+60 후');
  tryMove(fhd, 0, -60, 'FHD y-60 원복');
  sleep(const Duration(milliseconds: 700));
  dump('원복 후');
}
