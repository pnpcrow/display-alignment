/// 앱 셸 — Material 3 테마 + NavigationRail 3탭.
library;

import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'ui/i18n.dart';
import 'ui/pages/dashboard_page.dart';
import 'ui/pages/history_page.dart';
import 'ui/pages/settings_page.dart';
import 'ui/pages/templates_page.dart';
import 'ui/pages/window_tools_page.dart';

class DisplayAlignApp extends StatefulWidget {
  const DisplayAlignApp({super.key, required this.state});

  final AppState state;

  @override
  State<DisplayAlignApp> createState() => _DisplayAlignAppState();
}

class _DisplayAlignAppState extends State<DisplayAlignApp> {
  int _navIndex = 0;

  // MaterialApp(테마·제목)은 크롬 값이 바뀔 때만 재빌드 — 캔버스 드래그 등
  // 잦은 상태 알림마다 앱 전체를 다시 만들지 않는다.
  String? _appliedChrome;

  @override
  void initState() {
    super.initState();
    _appliedChrome = _chromeKey();
    widget.state.addListener(_onStateChanged);
  }

  String _chromeKey() =>
      '${widget.state.settings.themeMode}|${widget.state.settings.language}';

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    final msg = widget.state.lastMessage;
    if (msg != null && msg != _shownMessage &&
        widget.state.settings.notifyOnRestore) {
      _shownMessage = msg;
      _showMessage(msg);
    }
    final chrome = _chromeKey();
    if (chrome != _appliedChrome) {
      _appliedChrome = chrome;
      setState(() {});
    }
  }

  String? _shownMessage;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;

    return MaterialApp(
      title: tr('app.title', state.displayLang),
      debugShowCheckedModeBanner: false,
      themeMode: state.themeMode,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      builder: (context, child) => child!,
      home: Scaffold(
        // AppState 변경(드래그/선택/템플릿/설정)마다 본문을 다시 빌드한다.
        // 주의: 페이지 위젯은 빌더 '안에서' 새로 생성해야 한다 — 바깥에서 만들어
        // 클로저로 captured 되면 동일 인스턴스 재사용으로 재빌드가 건너뛰어져
        // 화면이 갱신되지 않는다.
        body: ListenableBuilder(
          listenable: state,
          builder: (context, _) {
            final lang = state.displayLang;
            final page = switch (_navIndex) {
              0 => DashboardPage(state: state, onMessage: _showMessage),
              1 => TemplatesPage(state: state, onMessage: _showMessage),
              2 => WindowToolsPage(state: state, onMessage: _showMessage),
              3 => HistoryPage(state: state, onMessage: _showMessage),
              _ => SettingsPage(state: state, onMessage: _showMessage),
            };
            return Row(
              children: [
                NavigationRail(
                  selectedIndex: _navIndex,
                  onDestinationSelected: (i) => setState(() => _navIndex = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    NavigationRailDestination(
                      icon: const Icon(Icons.dashboard_outlined),
                      selectedIcon: const Icon(Icons.dashboard),
                      label: Text(tr('nav.dashboard', lang)),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.playlist_add_check_outlined),
                      selectedIcon: const Icon(Icons.playlist_add_check),
                      label: Text(tr('nav.templates', lang)),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.auto_awesome_mosaic_outlined),
                      selectedIcon: const Icon(Icons.auto_awesome_mosaic),
                      label: Text(tr('nav.windowTools', lang)),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.history_outlined),
                      selectedIcon: const Icon(Icons.history),
                      label: Text(tr('nav.history', lang)),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.settings_outlined),
                      selectedIcon: const Icon(Icons.settings),
                      label: Text(tr('nav.settings', lang)),
                    ),
                  ],
                ),
                Expanded(child: page),
              ],
            );
          },
        ),
      ),
    );
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0061A4), // 인디고 계열 시드
      brightness: brightness,
    );
    // '깔끔한' 크롬: 배경 톤 차이로 영역을 구분하고 선은 최소화한다.
    // (캔버스의 모니터 외곽선은 사용자 요구대로 유지·강화 — monitor_canvas.dart)
    final scaffold = brightness == Brightness.light
        ? scheme.surfaceContainerLowest
        : scheme.surface;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.compact,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: scaffold,
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scaffold, // 본문과 한 덩어리로
        selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
        indicatorColor: scheme.secondaryContainer,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      chipTheme: const ChipThemeData(side: BorderSide.none),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.5),
        thickness: 1,
        space: 16,
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        width: 420,
      ),
    );
  }
}
