/// 창 크기 프리셋 오버레이(안 A) 및 실시간 자석 창 스냅(S2) 모델과 순수 수학 함수.
library;

import 'dart:ui' show Rect;

class WindowSizePreset {
  const WindowSizePreset({
    required this.id,
    required this.label,
    required this.width,
    required this.height,
  });

  final String id;
  final String label;
  final int width;
  final int height;

  String get aspectLabel {
    if (width <= 0 || height <= 0) return '-';
    final g = _gcd(width, height);
    final rw = width ~/ g;
    final rh = height ~/ g;
    if (rw <= 32 && rh <= 32) return '$rw:$rh';
    final ratio = width / height;
    const common = <(String, double)>[
      ('21:9', 21 / 9),
      ('16:9', 16 / 9),
      ('16:10', 16 / 10),
      ('3:2', 3 / 2),
      ('4:3', 4 / 3),
      ('1:1', 1.0),
      ('4:5', 4 / 5),
      ('9:16', 9 / 16),
    ];
    for (final (name, r) in common) {
      if ((ratio - r).abs() < 0.04) return name;
    }
    return ratio >= 1 ? '${ratio.toStringAsFixed(1)}:1' : '1:${(1 / ratio).toStringAsFixed(1)}';
  }

  static int _gcd(int a, int b) {
    var x = a.abs();
    var y = b.abs();
    while (y != 0) {
      final t = y;
      y = x % y;
      x = t;
    }
    return x == 0 ? 1 : x;
  }

  WindowSizePreset copyWith({
    String? id,
    String? label,
    int? width,
    int? height,
  }) =>
      WindowSizePreset(
        id: id ?? this.id,
        label: label ?? this.label,
        width: width ?? this.width,
        height: height ?? this.height,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'width': width,
        'height': height,
      };

  factory WindowSizePreset.fromJson(Map<String, dynamic> j) => WindowSizePreset(
        id: (j['id'] as String?) ?? 'p_${j['width']}x${j['height']}',
        label: (j['label'] as String?) ?? '',
        width: (j['width'] as num?)?.round().clamp(200, 16384) ?? 1280,
        height: (j['height'] as num?)?.round().clamp(200, 16384) ?? 720,
      );
}

const List<WindowSizePreset> kDefaultWindowPresets = [
  WindowSizePreset(id: 'hd', label: 'HD', width: 1280, height: 720),
  WindowSizePreset(id: 'hd_plus', label: 'HD+', width: 1600, height: 900),
  WindowSizePreset(id: 'fhd', label: 'FHD', width: 1920, height: 1080),
  WindowSizePreset(id: 'qhd', label: 'QHD', width: 2560, height: 1440),
  WindowSizePreset(id: 'vertical', label: 'Vertical', width: 1080, height: 1350),
];

enum PresetSortMode {
  custom,
  sizeAsc,
  sizeDesc,
  widthAsc,
  widthDesc,
  nameAsc;

  static PresetSortMode fromWire(String? raw) {
    for (final mode in PresetSortMode.values) {
      if (mode.name == raw) return mode;
    }
    return PresetSortMode.custom;
  }
}

class AspectRatioOption {
  const AspectRatioOption({
    required this.id,
    required this.i18nKey,
    this.ratioW,
    this.ratioH,
  });

  final String id;
  final String i18nKey;
  final double? ratioW;
  final double? ratioH;
}

const List<AspectRatioOption> kPresetAspectRatioOptions = [
  AspectRatioOption(id: 'none', i18nKey: 'wt.ratio.none'),
  AspectRatioOption(
      id: '16:9', i18nKey: 'wt.ratio.16_9', ratioW: 16, ratioH: 9),
  AspectRatioOption(
      id: '16:10', i18nKey: 'wt.ratio.16_10', ratioW: 16, ratioH: 10),
  AspectRatioOption(
      id: '21:9', i18nKey: 'wt.ratio.21_9', ratioW: 21, ratioH: 9),
  AspectRatioOption(
      id: '32:9', i18nKey: 'wt.ratio.32_9', ratioW: 32, ratioH: 9),
  AspectRatioOption(id: '4:3', i18nKey: 'wt.ratio.4_3', ratioW: 4, ratioH: 3),
  AspectRatioOption(id: '3:2', i18nKey: 'wt.ratio.3_2', ratioW: 3, ratioH: 2),
  AspectRatioOption(id: '1:1', i18nKey: 'wt.ratio.1_1', ratioW: 1, ratioH: 1),
  AspectRatioOption(id: '4:5', i18nKey: 'wt.ratio.4_5', ratioW: 4, ratioH: 5),
  AspectRatioOption(
      id: '9:16', i18nKey: 'wt.ratio.9_16', ratioW: 9, ratioH: 16),
  AspectRatioOption(id: 'custom', i18nKey: 'wt.ratio.custom'),
];

int? computeHeightFromAspectRatio({
  required int width,
  required double ratioW,
  required double ratioH,
}) {
  if (width <= 0 ||
      ratioW <= 0 ||
      ratioH <= 0 ||
      !ratioW.isFinite ||
      !ratioH.isFinite) {
    return null;
  }
  return (width * ratioH / ratioW).round();
}

int? computeWidthFromAspectRatio({
  required int height,
  required double ratioW,
  required double ratioH,
}) {
  if (height <= 0 ||
      ratioW <= 0 ||
      ratioH <= 0 ||
      !ratioW.isFinite ||
      !ratioH.isFinite) {
    return null;
  }
  return (height * ratioW / ratioH).round();
}

List<WindowSizePreset> sortWindowPresets(
  List<WindowSizePreset> presets,
  PresetSortMode mode,
) {
  if (mode == PresetSortMode.custom) return [...presets];
  final indexed = <(int, WindowSizePreset)>[
    for (var i = 0; i < presets.length; i++) (i, presets[i]),
  ];
  int areaOf(WindowSizePreset p) => p.width * p.height;
  String nameKey(WindowSizePreset p) =>
      (p.label.trim().isEmpty ? '${p.width}x${p.height}' : p.label.trim())
          .toLowerCase();

  indexed.sort((a, b) {
    final pa = a.$2;
    final pb = b.$2;
    final cmp = switch (mode) {
      PresetSortMode.custom => 0,
      PresetSortMode.sizeAsc => areaOf(pa) != areaOf(pb)
          ? areaOf(pa).compareTo(areaOf(pb))
          : (pa.width != pb.width
              ? pa.width.compareTo(pb.width)
              : pa.height.compareTo(pb.height)),
      PresetSortMode.sizeDesc => areaOf(pb) != areaOf(pa)
          ? areaOf(pb).compareTo(areaOf(pa))
          : (pb.width != pa.width
              ? pb.width.compareTo(pa.width)
              : pb.height.compareTo(pa.height)),
      PresetSortMode.widthAsc => pa.width != pb.width
          ? pa.width.compareTo(pb.width)
          : pa.height.compareTo(pb.height),
      PresetSortMode.widthDesc => pb.width != pa.width
          ? pb.width.compareTo(pa.width)
          : pb.height.compareTo(pa.height),
      PresetSortMode.nameAsc => nameKey(pa) != nameKey(pb)
          ? nameKey(pa).compareTo(nameKey(pb))
          : areaOf(pa).compareTo(areaOf(pb)),
    };
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

List<WindowSizePreset> moveWindowPreset(
  List<WindowSizePreset> presets,
  int fromIndex,
  int toIndex,
) {
  if (fromIndex < 0 ||
      fromIndex >= presets.length ||
      toIndex < 0 ||
      toIndex >= presets.length ||
      fromIndex == toIndex) {
    return [...presets];
  }
  final next = [...presets];
  final item = next.removeAt(fromIndex);
  next.insert(toIndex, item);
  return next;
}

class WindowToolsSettings {
  const WindowToolsSettings({
    this.sizeOverlayEnabled = true,
    this.magneticSnapEnabled = true,
    this.snapToWindows = true,
    this.snapToMonitors = true,
    this.snapThresholdPx = 16,
    this.windowGapPx = 0,
    this.altBypass = true,
    this.presetSortMode = PresetSortMode.custom,
    this.presets = kDefaultWindowPresets,
    this.excludedExecutables = const [],
  });

  final bool sizeOverlayEnabled;
  final bool magneticSnapEnabled;
  final bool snapToWindows;
  final bool snapToMonitors;
  final int snapThresholdPx;
  final int windowGapPx;
  final bool altBypass;
  final PresetSortMode presetSortMode;
  final List<WindowSizePreset> presets;
  final List<String> excludedExecutables;

  List<WindowSizePreset> get effectivePresets =>
      sortWindowPresets(presets, presetSortMode);

  WindowToolsSettings copyWith({
    bool? sizeOverlayEnabled,
    bool? magneticSnapEnabled,
    bool? snapToWindows,
    bool? snapToMonitors,
    int? snapThresholdPx,
    int? windowGapPx,
    bool? altBypass,
    PresetSortMode? presetSortMode,
    List<WindowSizePreset>? presets,
    List<String>? excludedExecutables,
  }) =>
      WindowToolsSettings(
        sizeOverlayEnabled: sizeOverlayEnabled ?? this.sizeOverlayEnabled,
        magneticSnapEnabled: magneticSnapEnabled ?? this.magneticSnapEnabled,
        snapToWindows: snapToWindows ?? this.snapToWindows,
        snapToMonitors: snapToMonitors ?? this.snapToMonitors,
        snapThresholdPx:
            (snapThresholdPx ?? this.snapThresholdPx).clamp(6, 40),
        windowGapPx: (windowGapPx ?? this.windowGapPx).clamp(0, 24),
        altBypass: altBypass ?? this.altBypass,
        presetSortMode: presetSortMode ?? this.presetSortMode,
        presets: presets ?? this.presets,
        excludedExecutables: excludedExecutables ?? this.excludedExecutables,
      );

  Map<String, dynamic> toJson() => {
        'sizeOverlayEnabled': sizeOverlayEnabled,
        'magneticSnapEnabled': magneticSnapEnabled,
        'snapToWindows': snapToWindows,
        'snapToMonitors': snapToMonitors,
        'snapThresholdPx': snapThresholdPx,
        'windowGapPx': windowGapPx,
        'altBypass': altBypass,
        'presetSortMode': presetSortMode.name,
        'presets': presets.map((p) => p.toJson()).toList(),
        'excludedExecutables': excludedExecutables,
      };

  factory WindowToolsSettings.fromJson(Map<String, dynamic> j) {
    final rawPresets = j['presets'];
    final seenIds = <String>{};
    final parsedPresets = <WindowSizePreset>[];
    if (rawPresets is List) {
      for (final item in rawPresets) {
        if (item is Map<String, dynamic>) {
          final p = WindowSizePreset.fromJson(item);
          var uniqueId = p.id;
          var suffix = 2;
          while (!seenIds.add(uniqueId)) {
            uniqueId = '${p.id}_$suffix';
            suffix++;
          }
          parsedPresets.add(uniqueId == p.id ? p : p.copyWith(id: uniqueId));
        }
      }
    }

    final rawExcl = j['excludedExecutables'];
    final parsedExcl = rawExcl is List
        ? [
            for (final item in rawExcl)
              if (item is String && item.trim().isNotEmpty) item.trim(),
          ]
        : const <String>[];

    return WindowToolsSettings(
      sizeOverlayEnabled: j['sizeOverlayEnabled'] as bool? ?? true,
      magneticSnapEnabled: j['magneticSnapEnabled'] as bool? ?? true,
      snapToWindows: j['snapToWindows'] as bool? ?? true,
      snapToMonitors: j['snapToMonitors'] as bool? ?? true,
      snapThresholdPx: ((j['snapThresholdPx'] as num?)?.round() ?? 16).clamp(6, 40),
      windowGapPx: ((j['windowGapPx'] as num?)?.round() ?? 0).clamp(0, 24),
      altBypass: j['altBypass'] as bool? ?? true,
      presetSortMode: PresetSortMode.fromWire(j['presetSortMode'] as String?),
      presets: parsedPresets.isEmpty ? kDefaultWindowPresets : parsedPresets,
      excludedExecutables: parsedExcl,
    );
  }
}

/// 현재 보이는 창 좌상단을 최대한 유지하되, 모니터 작업 영역(rcWork)을
/// 벗어나지 않도록 크기·위치를 클램핑한 결과(보이는 외곽선 기준).
Rect computeClampedVisibleBounds({
  required Rect currentVisible,
  required int targetWidth,
  required int targetHeight,
  required Rect monitorWorkArea,
}) {
  final workL = monitorWorkArea.left.round();
  final workT = monitorWorkArea.top.round();
  final workR = monitorWorkArea.right.round();
  final workB = monitorWorkArea.bottom.round();
  final workW = (workR - workL).clamp(1, 32768);
  final workH = (workB - workT).clamp(1, 32768);

  final minW = workW < 100 ? workW : 100;
  final minH = workH < 100 ? workH : 100;
  final w = targetWidth.clamp(minW, workW);
  final h = targetHeight.clamp(minH, workH);

  var x = currentVisible.left.round();
  var y = currentVisible.top.round();
  final maxX = workR - w;
  final maxY = workB - h;
  if (x > maxX) x = maxX;
  if (y > maxY) y = maxY;
  if (x < workL) x = workL;
  if (y < workT) y = workT;

  return Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble());
}

/// DWM 투명 리사이즈 그림자 테두리(~7px)를 역산해 SetWindowPos에 넘길
/// 외곽 사각형(GetWindowRect 좌표계)을 계산한다.
Rect compensateDwmOuterRect({
  required Rect desiredVisible,
  required Rect sampleOuterRect,
  required Rect sampleVisibleRect,
}) {
  final leftPad = sampleVisibleRect.left - sampleOuterRect.left;
  final topPad = sampleVisibleRect.top - sampleOuterRect.top;
  final rightPad = sampleOuterRect.right - sampleVisibleRect.right;
  final bottomPad = sampleOuterRect.bottom - sampleVisibleRect.bottom;
  return Rect.fromLTRB(
    desiredVisible.left - leftPad,
    desiredVisible.top - topPad,
    desiredVisible.right + rightPad,
    desiredVisible.bottom + bottomPad,
  );
}

class WindowSnapCalcResult {
  const WindowSnapCalcResult({
    required this.left,
    required this.top,
    required this.snappedX,
    required this.snappedY,
    this.guideX,
    this.guideY,
  });

  final int left;
  final int top;
  final bool snappedX;
  final bool snappedY;
  final int? guideX;
  final int? guideY;
}

/// 주변 보이는 창 외곽선 및 모니터 작업 영역(rcWork) 기준 자석 스냅 계산.
/// C++ 네이티브 S2 엔진의 수식과 1:1로 대응한다.
WindowSnapCalcResult computeWindowMagneticSnap({
  required Rect rawVisible,
  required List<Rect> neighborVisibles,
  required List<Rect> monitorWorkAreas,
  int threshold = 16,
  int gap = 0,
  bool snapToWindows = true,
  bool snapToMonitors = true,
}) {
  final rawL = rawVisible.left.round();
  final rawT = rawVisible.top.round();
  final w = rawVisible.width.round();
  final h = rawVisible.height.round();
  final rawR = rawL + w;
  final rawB = rawT + h;

  var bestXDist = threshold + 1;
  var bestLeft = rawL;
  int? guideX;
  var snappedX = false;

  var bestYDist = threshold + 1;
  var bestTop = rawT;
  int? guideY;
  var snappedY = false;

  void tryX(int candidateLeft, int lineX) {
    final d = (rawL - candidateLeft).abs();
    if (d <= threshold && d < bestXDist) {
      bestXDist = d;
      bestLeft = candidateLeft;
      guideX = lineX;
      snappedX = true;
    }
  }

  void tryY(int candidateTop, int lineY) {
    final d = (rawT - candidateTop).abs();
    if (d <= threshold && d < bestYDist) {
      bestYDist = d;
      bestTop = candidateTop;
      guideY = lineY;
      snappedY = true;
    }
  }

  if (snapToMonitors) {
    for (final m in monitorWorkAreas) {
      final ml = m.left.round();
      final mt = m.top.round();
      final mr = m.right.round();
      final mb = m.bottom.round();
      if (rawR <= ml - threshold ||
          rawL >= mr + threshold ||
          rawB <= mt - threshold ||
          rawT >= mb + threshold) {
        continue;
      }
      tryX(ml, ml);
      tryX(mr - w, mr);
      tryY(mt, mt);
      tryY(mb - h, mb);
    }
  }

  if (snapToWindows) {
    const orthoMargin = 240;
    for (final nb in neighborVisibles) {
      final nl = nb.left.round();
      final nt = nb.top.round();
      final nr = nb.right.round();
      final nbBot = nb.bottom.round();

      final overlapY = rawB >= nt - orthoMargin && rawT <= nbBot + orthoMargin;
      final overlapX = rawR >= nl - orthoMargin && rawL <= nr + orthoMargin;

      if (overlapY) {
        tryX(nr + gap, nr);
        tryX(nl - gap - w, nl);
        tryX(nl, nl);
        tryX(nr - w, nr);
      }
      if (overlapX) {
        tryY(nbBot + gap, nbBot);
        tryY(nt - gap - h, nt);
        tryY(nt, nt);
        tryY(nbBot - h, nbBot);
      }
    }
  }

  return WindowSnapCalcResult(
    left: bestLeft,
    top: bestTop,
    snappedX: snappedX,
    snappedY: snappedY,
    guideX: guideX,
    guideY: guideY,
  );
}
