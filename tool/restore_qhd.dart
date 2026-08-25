// QHD(960x640)를 템플릿 위치(3040,1599)로 원복하는 일회성 스크립트.
// dart run tool/restore_qhd.dart
// ignore_for_file: avoid_print

import 'probe_move_fhd.dart' as p;

void main() {
  final dev = p.findDevice(960, 640);
  if (dev == null) {
    print('QHD 없음');
    return;
  }
  p.dump('이동 전');
  p.tryMove(dev, 3040 - 3100, 0, 'QHD x→3040 원복');
  p.dump('이동 후');
}
