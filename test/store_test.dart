import 'dart:io';

import 'package:display_alignment/core/models.dart';
import 'package:display_alignment/core/template_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('display_alignment_test');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  test('설정 저장/로드 왕복', () async {
    final store = TemplateStore(tmp.path);
    await store.saveSettings(
        const AppSettings(autoRestore: false, activeTemplateId: 't1'));
    final loaded = store.loadSettings();
    expect(loaded.autoRestore, isFalse);
    expect(loaded.activeTemplateId, 't1');
  });

  test('설정 파일 없으면 기본값', () {
    final store = TemplateStore(tmp.path);
    expect(store.loadSettings().autoRestore, isTrue);
  });

  test('템플릿 저장/목록/삭제', () async {
    final store = TemplateStore(tmp.path);
    final t = LayoutTemplate(
      id: 't1',
      name: '작업실 3모니터',
      createdAt: DateTime(2026, 8, 25),
      monitors: [
        const MonitorTemplateEntry(
          identityKey: 'edid:A-1-1',
          displayName: 'A',
          offsetX: 0,
          offsetY: 0,
          width: 2560,
          height: 1600,
          orientation: Orientation.landscape,
          frequency: 120,
          isPrimary: true,
        ),
      ],
    );
    await store.saveTemplate(t);
    var list = store.listTemplates();
    expect(list.length, 1);
    expect(list.first.name, '작업실 3모니터');
    expect(list.first.monitors.first.frequency, 120);

    await store.deleteTemplate('t1');
    expect(store.listTemplates(), isEmpty);
  });

  test('손상된 템플릿은 무시하고 .bak으로 백업 (리스크 R9)', () {
    final store = TemplateStore(tmp.path);
    File('${tmp.path}\\templates\\broken.json')
        .writeAsStringSync('{ not json');
    final list = store.listTemplates();
    expect(list, isEmpty);
    expect(File('${tmp.path}\\templates\\broken.json.bak').existsSync(), isTrue);
  });

  test('다른 스키마 버전은 건너뛴다', () {
    final store = TemplateStore(tmp.path);
    File('${tmp.path}\\templates\\future.json')
        .writeAsStringSync('{"schemaVersion": 99}');
    expect(store.listTemplates(), isEmpty);
  });
}
