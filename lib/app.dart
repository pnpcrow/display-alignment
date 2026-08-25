/// 앱 셸 — Material 3 테마 + NavigationRail 3탭.
library;

import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'ui/i18n.dart';
import 'ui/pages/dashboard_page.dart';
import 'ui/pages/settings_page.dart';
import 'ui/pages/templates_page.dart';

class DisplayAlignApp extends StatefulWidget {
  const DisplayAlignApp({super.key, required this.state});

  final AppState state;

  @override
  State<DisplayAlignApp> createState() => _DisplayAlignAppState();
}

class _DisplayAlignAppState extends State<DisplayAlignApp> {
  int _navIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onStateChanged);
  }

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
  }

  String? _shownMessage;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;

    return MaterialApp(
      title: tr('app.title', state.settings.language),
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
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
            final lang = state.settings.language;
            final page = switch (_navIndex) {
              0 => DashboardPage(state: state, onMessage: _showMessage),
              1 => TemplatesPage(state: state, onMessage: _showMessage),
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
                      icon: const Icon(Icons.settings_outlined),
                      selectedIcon: const Icon(Icons.settings),
                      label: Text(tr('nav.settings', lang)),
                    ),
                  ],
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: Theme.of(context).colorScheme.outlineVariant,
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
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.compact,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: brightness == Brightness.light
          ? scheme.surfaceContainerLowest
          : scheme.surface,
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: brightness == Brightness.light
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainerLowest,
        selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
        indicatorColor: scheme.secondaryContainer,
      ),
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
