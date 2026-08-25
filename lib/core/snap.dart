/// 자석 스냅 엔진 (순수 함수 — 단위테스트 대상).
///
/// 이동 중인 사각형을 나머지 사각형의 가장자리/중앙선에 흡착시키고,
/// 겹침을 최소 이동으로 밀어낸다. docs/04-architecture §7.
library;

import 'dart:ui' show Offset, Rect;

class SnapGuide {
  const SnapGuide({
    required this.vertical,
    required this.horizontal,
    required this.range,
  });

  /// 흡착된 수직/수평선의 데스크톱 좌표. null이면 해당 축 미흡착.
  final double? vertical;
  final double? horizontal;

  /// 가이드 라인 렌더 범위(모든 관련 사각형을 덮는 영역).
  final Rect range;
}

class SnapResult {
  const SnapResult(this.offsetX, this.offsetY, this.guide);
  final int offsetX;
  final int offsetY;
  final SnapGuide? guide;
}

const int defaultSnapThreshold = 24;

/// [moving]을 [x],[y]로 옮기려 할 때 스냅을 적용한 최종 위치.
SnapResult computeSnap({
  required Rect moving,
  required int x,
  required int y,
  required List<Rect> others,
  int threshold = defaultSnapThreshold,
}) {
  final probe = Rect.fromLTWH(x.toDouble(), y.toDouble(), moving.width,
      moving.height);

  var bestDX = 0;
  var bestDXDist = (threshold + 1).toDouble();
  double? snapV;
  var bestDY = 0;
  var bestDYDist = (threshold + 1).toDouble();
  double? snapH;

  Iterable<double> xsOf(Rect r) => [r.left, r.center.dx, r.right];
  Iterable<double> ysOf(Rect r) => [r.top, r.center.dy, r.bottom];

  final candidates = <Rect>[...others, Rect.fromLTWH(0, 0, 0, 0)];
  for (final o in candidates) {
    for (final mv in xsOf(probe)) {
      for (final c in xsOf(o)) {
        final d = (mv - c).abs();
        if (d <= threshold && d < bestDXDist) {
          bestDXDist = d;
          bestDX = (c - mv).round();
          snapV = c;
        }
      }
    }
    for (final mv in ysOf(probe)) {
      for (final c in ysOf(o)) {
        final d = (mv - c).abs();
        if (d <= threshold && d < bestDYDist) {
          bestDYDist = d;
          bestDY = (c - mv).round();
          snapH = c;
        }
      }
    }
  }

  var nx = x + bestDX;
  var ny = y + bestDY;

  // 겹침 밀어내기 — 스냅이 겹침을 유발하면 침투량이 작은 축으로 배제.
  final snapped = Rect.fromLTWH(
      nx.toDouble(), ny.toDouble(), moving.width, moving.height);
  final pushed = _pushOut(snapped, others);
  nx = pushed.left.round();
  ny = pushed.top.round();

  SnapGuide? guide;
  if (snapV != null || snapH != null) {
    var range = moving;
    for (final o in others) {
      range = range.expandToInclude(o);
    }
    guide = SnapGuide(vertical: snapV, horizontal: snapH, range: range);
  }
  return SnapResult(nx, ny, guide);
}

/// [r]이(가) [others]와 겹치면 침투량이 가장 작은 방향으로 밀어낸다.
Rect _pushOut(Rect r, List<Rect> others) {
  var out = r;
  for (final o in others) {
    final inter = out.intersect(o);
    if (inter.isEmpty || inter.width <= 0 || inter.height <= 0) continue;
    final dx = inter.width;
    final dy = inter.height;
    if (dx <= dy) {
      final dir = out.center.dx < o.center.dx ? -1 : 1;
      out = out.shift(Offset(dir * dx, 0));
    } else {
      final dir = out.center.dy < o.center.dy ? -1 : 1;
      out = out.shift(Offset(0, dir * dy));
    }
  }
  return out;
}
