/// 진입점 — 싱글 인스턴스 검사 → 상태 초기화 → 트레이 → 앱 실행.
library;

import 'dart:io';

import 'package:flutter/material.dart' show runApp, WidgetsFlutterBinding;
import 'package:flutter_alone/flutter_alone.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/app_state.dart';
import 'core/restore_notifier.dart';
import 'core/tray_controller.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // 싱글 인스턴스 — 네임드 뮤텍스. 중복 실행 시 기존 인스턴스 활성화 후 종료.
  const mutexId = r'Global\dev.displayalign.DisplayAlign.v1';
  final firstInstance = await FlutterAlone.instance.checkAndRun(
    config: FlutterAloneConfig.forWindows(
      windowsConfig: CustomWindowsMutexConfig(
        customMutexName: mutexId,
      ),
      messageConfig: const KoMessageConfig(showMessageBox: true),
    ),
  );
  if (!firstInstance) {
    exit(0);
  }

  await windowManager.ensureInitialized();
  // 자동 시작(--hidden)이면 트레이 상주로 시작한다(러너가 창을 숨긴다).
  LaunchAtStartup.instance.setup(
    appName: 'DisplayAlign',
    appPath: Platform.resolvedExecutable,
    args: const ['--hidden'],
  );

  final state = await AppState.create();
  final tray = AppTrayController(state);
  await tray.init();
  RestoreNotifier(state).init();

  runApp(DisplayAlignApp(state: state));
}
