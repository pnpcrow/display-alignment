/// 템플릿/설정 저장소 — JSON 파일, 원자적 쓰기(리스크 R9).
library;

import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'window_tools_models.dart';

class AppSettings {
  const AppSettings({
    this.autoRestore = true,
    this.startupRestore = true,
    this.activeTemplateId,
    this.language = 'system',
    this.notifyOnRestore = true,
    this.themeMode = 'system',
    this.windowTools = const WindowToolsSettings(),
  });

  final bool autoRestore;

  /// 앱 시작 시 활성 템플릿과 다르면 즉시 복원한다.
  final bool startupRestore;
  final String? activeTemplateId;

  /// 표시 언어 — 'system'(플랫폼 로케일) | 'ko' | 'en'.
  final String language;
  final bool notifyOnRestore;

  /// 테마 — 'system' | 'light' | 'dark'.
  final String themeMode;

  /// 창 크기 프리셋 오버레이 및 실시간 자석 창 스냅 설정.
  final WindowToolsSettings windowTools;

  AppSettings copyWith({
    bool? autoRestore,
    bool? startupRestore,
    String? activeTemplateId,
    bool clearActiveTemplate = false,
    String? language,
    String? themeMode,
    bool? notifyOnRestore,
    WindowToolsSettings? windowTools,
  }) =>
      AppSettings(
        autoRestore: autoRestore ?? this.autoRestore,
        startupRestore: startupRestore ?? this.startupRestore,
        activeTemplateId: clearActiveTemplate
            ? null
            : activeTemplateId ?? this.activeTemplateId,
        language: language ?? this.language,
        themeMode: themeMode ?? this.themeMode,
        notifyOnRestore: notifyOnRestore ?? this.notifyOnRestore,
        windowTools: windowTools ?? this.windowTools,
      );

  Map<String, dynamic> toJson() => {
        'autoRestore': autoRestore,
        'startupRestore': startupRestore,
        'activeTemplateId': activeTemplateId,
        'language': language,
        'notifyOnRestore': notifyOnRestore,
        'themeMode': themeMode,
        'windowTools': windowTools.toJson(),
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        autoRestore: j['autoRestore'] as bool? ?? true,
        startupRestore: j['startupRestore'] as bool? ?? true,
        activeTemplateId: j['activeTemplateId'] as String?,
        // 기존 저장값은 'ko'/'en' — 그대로 존중되고, 없으면 시스템 설정.
        language: j['language'] as String? ?? 'system',
        notifyOnRestore: j['notifyOnRestore'] as bool? ?? true,
        themeMode: j['themeMode'] as String? ?? 'system',
        windowTools: j['windowTools'] is Map<String, dynamic>
            ? WindowToolsSettings.fromJson(
                j['windowTools'] as Map<String, dynamic>)
            : const WindowToolsSettings(),
      );
}

class TemplateStore {
  TemplateStore(this.baseDir) {
    _templatesDir = Directory('$baseDir\\templates')
      ..createSync(recursive: true);
  }

  final String baseDir;
  late final Directory _templatesDir;

  File get _settingsFile => File('$baseDir\\settings.json');

  static String newId() {
    final t = DateTime.now();
    final rand = t.microsecondsSinceEpoch ^ t.millisecondsSinceEpoch;
    return 't${t.year}${_two(t.month)}${_two(t.day)}${_two(t.hour)}${_two(t.minute)}'
        '${_two(t.second)}${(rand % 100000).toString().padLeft(5, '0')}';
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  // ---- 설정 ----

  AppSettings loadSettings() {
    try {
      final text = _settingsFile.readAsStringSync();
      return AppSettings.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } on FileSystemException {
      return const AppSettings();
    } on FormatException {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) =>
      _atomicWrite(_settingsFile, jsonEncode(settings.toJson()));

  // ---- 템플릿 ----

  List<LayoutTemplate> listTemplates() {
    final templates = <LayoutTemplate>[];
    for (final f in _templatesDir.listSync()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        if (j['schemaVersion'] == 1) {
          templates.add(LayoutTemplate.fromJson(j));
        } else {
          _backupCorrupt(f);
        }
      } on FormatException {
        _backupCorrupt(f);
      }
    }
    templates.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return templates;
  }

  Future<void> saveTemplate(LayoutTemplate t) =>
      _atomicWrite(File('${_templatesDir.path}\\${t.id}.json'),
          const JsonEncoder.withIndent('  ').convert(t.toJson()));

  Future<void> deleteTemplate(String id) async {
    final f = File('${_templatesDir.path}\\$id.json');
    if (await f.exists()) await f.delete();
  }

  void _backupCorrupt(FileSystemEntity f) {
    if (f is! File) return;
    try {
      f.renameSync('${f.path}.bak');
    } on FileSystemException {
      // 백업 실패는 무시(다음 시작에서 재시도됨).
    }
  }

  Future<void> _atomicWrite(File file, String content) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(file.path);
  }
}
