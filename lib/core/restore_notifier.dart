/// 숨김 상태(트레이)에서의 자동 복원 시스템 알림(토스트).
///
/// 창이 보일 때는 기존처럼 앱 내 스낵바로 충분하고, 창이 숨겨진 상태에서
/// 복원이 일어났을 때만 템플릿명 + 레이아웃 미리보기를 잠깐 띄운다.
/// 알림 설정(notifyOnRestore)이 꺼져 있으면 띄우지 않는다.
library;

import 'package:window_manager/window_manager.dart';
import 'package:windows_notification/notification_message.dart';
import 'package:windows_notification/windows_notification.dart';

import 'app_state.dart';
import 'layout_preview.dart';
import 'watchdog.dart' show WatchdogEvent;
import '../ui/i18n.dart';

/// 토스트 표시 조건 — 순수 함수(단위테스트 대상).
bool shouldToastRestore({
  required bool windowVisible,
  required bool notifyOnRestore,
}) =>
    !windowVisible && notifyOnRestore;

class RestoreNotifier {
  RestoreNotifier(this._state);

  final AppState _state;
  WindowsNotification? _plugin;

  /// 토스트 발신자가 될 AppUserModelID — 비패키지 앱 식별자.
  /// 앱 이름("Display Align") 표기는 러너가 시작 메뉴 바로가기에 이
  /// AUMID를 등록해 준다(windows/runner/app_shortcut.cpp).
  /// ⚠ 추후 MSIX 등 정식 패키지 전환 시 이 값과 바로가기 등록을 함께
  /// 바꿔야 한다 (docs/04-architecture §13).
  static const _aumid = 'dev.displayalign.DisplayAlign';

  void init() {
    _plugin = WindowsNotification(applicationId: _aumid);
    _state.watchdog.events.listen(_onWatchdogEvent);
  }

  Future<void> _onWatchdogEvent(WatchdogEvent e) async {
    final visible = await windowManager.isVisible();
    final lang = _state.settings.language;
    if (!shouldToastRestore(
        windowVisible: visible,
        notifyOnRestore: _state.settings.notifyOnRestore)) {
      return;
    }

    final title = e.restored
        ? tr('toast.restoredTitle', lang)
        : tr('toast.failedTitle', lang);
    final template = _state.activeTemplate?.name;
    var body = e.restored
        ? tr('toast.restoredBody', lang, {'name': template ?? ''})
        : (e.error ?? tr('toast.failedBody', lang));
    if (e.restored && e.changes.isNotEmpty) {
      final shown = e.changes.take(2).join('\n');
      final extra = e.changes.length > 2 ? '\n…${e.changes.length - 2}' : '';
      body = '$body\n$shown$extra';
    }

    // 미리보기 — 복원 '후' 배치로 그린다. 실패 시 텍스트만.
    String? preview;
    if (e.restored) {
      preview = await renderLayoutPreviewPng(_state.monitors);
    }

    final msg = NotificationMessage.fromPluginTemplate(
      'restore_${DateTime.now().millisecondsSinceEpoch}',
      title,
      body,
      largeImage: preview,
      image: preview,
      group: 'auto_restore',
    );
    try {
      _plugin?.showNotificationPluginTemplate(msg);
    } catch (_) {
      // 알림 실패가 복원 동작에 영향을 주지 않는다.
    }
  }

  void dispose() {
    _plugin = null;
  }
}
