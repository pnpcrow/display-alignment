/// 바탕화면 미리보기 — cover-fit 잘림 사각형 수학 + 상태 통합.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:display_alignment/core/app_state.dart';
import 'package:display_alignment/core/display_backend.dart';
import 'package:display_alignment/core/models.dart' as m;
import 'package:display_alignment/ui/widgets/monitor_canvas.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('wallpaperCoverSrc', () {
    test('비율이 같으면 원본 전체', () {
      final r = wallpaperCoverSrc(1920, 1080, 960, 540);
      expect(r, const Rect.fromLTWH(0, 0, 1920, 1080));
    });

    test('dst가 더 정사각에 가까우면 좌우가 잘린다(세로 cover)', () {
      // 100x50 → 100x100: 세로가 맞춰지고(×2) 가로는 중앙 50px만.
      final r = wallpaperCoverSrc(100, 50, 100, 100);
      expect(r, const Rect.fromLTWH(25, 0, 50, 50));
    });

    test('dst가 더 넓으면 상하가 잘린다(가로 cover)', () {
      // 100x100 → 200x50: scale=2, 세로는 원본의 25px만 사용.
      final r = wallpaperCoverSrc(100, 100, 200, 50);
      expect(r, const Rect.fromLTWH(0, 37.5, 100, 25));
    });

    test('무효 입력 → zero', () {
      expect(wallpaperCoverSrc(0, 100, 10, 10), Rect.zero);
      expect(wallpaperCoverSrc(100, 100, 0, 10), Rect.zero);
    });
  });

  // fake-async(testWidgets) 안에서 실제 비동기 파일 I/O는 교착하므로
  // 준비는 동기 API로, 디코딩만 runAsync로 실행한다.
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('wallpaper_test');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // 디코더가 파일 핸들을 잠시 붙잡는 경우가 있다 — 휘발성 임시 디렉터리라 무시.
    }
  });

  testWidgets('백엔드가 경로를 주면 상태가 이미지를 디코딩한다', (tester) async {
    // 1x1 PNG — 파일 → 디코딩 경로만 검증하면 충분하다.
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ'
        'AAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
    final file = File('${tmp.path}\\wp.png');
    file.writeAsBytesSync(const Base64Decoder().convert(png));

    // 초기화 시점에는 바탕화면 없이 시작하고(가짜-async 존에서 실제 I/O 금지),
    // 경로를 준 뒤 runAsync 안에서 갱신한다.
    final backend = _WallpaperBackend([_mon('a')]);
    final state = await AppState.forTesting(backend, tmp.path);
    addTearDown(state.dispose);
    backend.wallpaper = file.path;

    await tester.runAsync(() => state.refresh(silent: true));
    expect(state.wallpaperPreview, isNotNull);
    // targetWidth: 1600 지정 디코딩이라 크기는 1600으로 정규화된다.
    expect(state.wallpaperPreview!.width, 1600);
    expect(state.wallpaperPreview!.height, 1600);

    // 같은 경로면 다시 디코딩하지 않는다.
    final before = state.wallpaperPreview;
    await tester.runAsync(() => state.refresh(silent: true));
    expect(identical(state.wallpaperPreview, before), isTrue);
  });
}

m.MonitorInfo _mon(String key, {int x = 0, int y = 0}) => m.MonitorInfo(
      identity: m.MonitorIdentity(
        identityKey: key,
        fallbackKey: 'fb:$key',
        reliable: true,
      ),
      deviceName: r'\\.\DISPLAY1',
      displayName: key,
      x: x,
      y: y,
      width: 1920,
      height: 1080,
      orientation: m.Orientation.landscape,
      frequency: 60,
      isPrimary: true,
    );

class _WallpaperBackend implements DisplayBackend {
  _WallpaperBackend(this._monitors);

  final List<m.MonitorInfo> _monitors;
  String? wallpaper;

  @override
  BackendCapabilities get capabilities => const BackendCapabilities(
        canChangePositions: true,
        canChangeOrientation: true,
        canChangeResolution: true,
        canSetPrimary: true,
        canWatchEvents: false,
        identityMethod: 'fake',
      );

  @override
  Future<List<m.MonitorInfo>> enumerate() async => _monitors;

  @override
  Future<m.ApplyResult> apply(List<m.MonitorTarget> targets) async =>
      m.ApplyResult(success: true, appliedLayout: _monitors);

  @override
  Stream<String> get displayEvents => const Stream.empty();

  @override
  Future<String?> wallpaperPath() async => wallpaper;

  @override
  void dispose() {}
}
