import 'dart:ui';

import 'package:display_alignment/core/snap.dart';
import 'package:flutter_test/flutter_test.dart';

Rect r(double x, double y, double w, double h) => Rect.fromLTWH(x, y, w, h);

void main() {
  final primary = r(0, 0, 2560, 1600);

  test('임계값 밖이면 스냅 없음', () {
    final res = computeSnap(
      moving: r(2800, 300, 960, 640),
      x: 3000,
      y: 300,
      others: [primary],
    );
    expect(res.offsetX, 3000);
    expect(res.offsetY, 300);
    expect(res.guide, isNull);
  });

  test('상단 가장자리 흡착', () {
    final res = computeSnap(
      moving: r(2800, 0, 960, 640),
      x: 2800,
      y: 20, // primary.top(0)과 20px 차이
      others: [primary],
      threshold: 24,
    );
    expect(res.offsetY, 0);
    expect(res.guide?.horizontal, 0);
  });

  test('우측 가장자리에 딱 붙게 흡착', () {
    final res = computeSnap(
      moving: r(2600, 300, 960, 640), // primary.right(2560)과 40px 차이
      x: 2600,
      y: 300,
      others: [primary],
      threshold: 48,
    );
    expect(res.offsetX, 2560);
    expect(res.guide?.vertical, 2560);
  });

  test('중앙선 흡착', () {
    final res = computeSnap(
      moving: r(815, 1700, 960, 640), // centerX=1295, primary centerX=1280 → 15px
      x: 815,
      y: 1700,
      others: [primary],
      threshold: 24,
    );
    expect(res.offsetX, 800); // centerX가 1280이 되려면 x=800
    expect(res.guide?.vertical, 1280);
  });

  test('스냅으로 겹침이 유발되면 밀어내기', () {
    // x를 2540으로 스냅하면 primary(0..2560)와 겹침 → 비겹침 위치로 밀려난다.
    final res = computeSnap(
      moving: r(2800, 10, 960, 640),
      x: 2540,
      y: 10,
      others: [primary],
      threshold: 24,
    );
    final rect = r(res.offsetX.toDouble(), res.offsetY.toDouble(), 960, 640);
    expect(rect.intersect(primary).isEmpty, isTrue);
  });
}
