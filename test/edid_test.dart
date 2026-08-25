import 'package:display_alignment/core/edid.dart';
import 'package:flutter_test/flutter_test.dart';

/// 테스트용 최소 EDID(128B) 생성.
List<int> makeEdid({
  String mfr = 'RTK',
  int product = 0x1600,
  int serial = 12345,
  String? serialStr,
  String? model,
}) {
  final e = List<int>.filled(128, 0);
  e[0] = 0x00;
  for (var i = 1; i <= 6; i++) {
    e[i] = 0xFF;
  }
  e[7] = 0x00;
  final enc = (mfr[0].codeUnitAt(0) - 0x40) << 10 |
      (mfr[1].codeUnitAt(0) - 0x40) << 5 |
      (mfr[2].codeUnitAt(0) - 0x40);
  e[8] = (enc >> 8) & 0xFF;
  e[9] = enc & 0xFF;
  e[10] = product & 0xFF;
  e[11] = (product >> 8) & 0xFF;
  e[12] = serial & 0xFF;
  e[13] = (serial >> 8) & 0xFF;
  e[14] = (serial >> 16) & 0xFF;
  e[15] = (serial >> 24) & 0xFF;

  var d = 54;
  void descriptor(int type, String s) {
    e[d] = 0;
    e[d + 1] = 0;
    e[d + 2] = 0;
    e[d + 3] = type;
    e[d + 4] = 0;
    final bytes = s.codeUnits.take(13).toList();
    for (var i = 0; i < bytes.length; i++) {
      e[d + 5 + i] = bytes[i];
    }
    d += 18;
  }

  if (serialStr != null) descriptor(0xFF, serialStr);
  if (model != null) descriptor(0xFC, model);
  return e;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('헤더가 유효하지 않으면 null', () {
    expect(parseEdid(List.filled(128, 0)), isNull);
    expect(parseEdid([1, 2, 3]), isNull);
  });

  test('제조사/제품/시리얼 파싱', () {
    final edid = parseEdid(makeEdid(serial: 0x11223344))!;
    expect(edid.manufacturer, 'RTK');
    expect(edid.productCode, 0x1600);
    expect(edid.serialNumber, 0x11223344);
    expect(edid.hasSerial, isTrue);
  });

  test('descriptor 문자열 파싱 — 시리얼 문자열이 숫자 시리얼보다 우선', () {
    final edid =
        parseEdid(makeEdid(serial: 0, serialStr: 'L56051794302', model: 'ZEUSLAP TYPEC'))!;
    expect(edid.serialNumber, 0);
    expect(edid.serialString, 'L56051794302');
    expect(edid.modelName, 'ZEUSLAP TYPEC');
    expect(edid.hasSerial, isTrue);
    expect(edid.identityKey, 'edid:RTK-1600-L56051794302');
  });

  test('시리얼 없음 — 신뢰도 낮음', () {
    final edid = parseEdid(makeEdid(serial: 0))!;
    expect(edid.hasSerial, isFalse);
    expect(edid.identityKey, 'edid:RTK-1600-0');
  });

  test('실측 EDID(개발 머신 RTK) 형식과 동일하게 복원', () {
    final edid = parseEdid(makeEdid(
      mfr: 'RTK',
      product: 0x1600,
      serial: 1666187265,
      serialStr: 'L56051794302',
      model: 'ZEUSLAP TYPEC',
    ))!;
    expect(edid.identityKey, 'edid:RTK-1600-L56051794302');
  });
}
