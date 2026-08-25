/// EDID 1.x 기본 블록 파서 (순수 함수 — 단위테스트 대상).
///
/// 신원 키 재료만 추출한다: 제조사 PNP ID, 제품 코드, 시리얼(숫자/문자열), 모델명.
/// 참조: docs/01-research.md 3.3절.
library;

class EdidInfo {
  const EdidInfo({
    required this.manufacturer,
    required this.productCode,
    required this.serialNumber,
    required this.serialString,
    required this.modelName,
  });

  final String manufacturer; // 3글자 PNP ID (예: "RTK")
  final int productCode; // uint16
  final int serialNumber; // uint32, 없으면 0
  final String serialString; // 0xFF descriptor 문자열
  final String modelName; // 0xFC descriptor 문자열

  /// 시리얼 확보 여부 — 신원 신뢰도 판정에 사용.
  bool get hasSerial => serialNumber != 0 || serialString.isNotEmpty;

  String get identityKey {
    final serial =
        serialString.isNotEmpty ? serialString : serialNumber.toString();
    return 'edid:$manufacturer-${productCode.toRadixString(16).padLeft(4, '0')}-$serial';
  }
}

/// [edid]가 유효한 EDID로 보이면 파싱, 아니면 null.
EdidInfo? parseEdid(List<int> edid) {
  if (edid.length < 128) return null;
  // 헤더 00 FF FF FF FF FF FF 00
  if (edid[0] != 0x00 || edid[7] != 0x00) return null;
  for (var i = 1; i <= 6; i++) {
    if (edid[i] != 0xFF) return null;
  }

  String manufacturerOf(int hi, int lo) => String.fromCharCodes([
        0x40 + ((hi >> 2) & 0x1F),
        0x40 + (((hi & 0x03) << 3) | (lo >> 5)),
        0x40 + (lo & 0x1F),
      ]);

  final manufacturer = manufacturerOf(edid[8], edid[9]);
  final productCode = edid[10] | (edid[11] << 8);
  final serialNumber =
      edid[12] | (edid[13] << 8) | (edid[14] << 16) | (edid[15] << 24);

  var serialString = '';
  var modelName = '';
  for (var d = 54; d + 18 <= 128; d += 18) {
    if (edid[d] == 0x00 && edid[d + 1] == 0x00 && edid[d + 2] == 0x00) {
      final type = edid[d + 3];
      if (type != 0xFF && type != 0xFC) continue;
      final s = String.fromCharCodes(edid.sublist(d + 5, d + 18))
          .replaceAll(RegExp(r'[\x00-\x1f]'), '')
          .trim();
      if (type == 0xFF && s.isNotEmpty) serialString = s;
      if (type == 0xFC && s.isNotEmpty) modelName = s;
    }
  }

  return EdidInfo(
    manufacturer: manufacturer,
    productCode: productCode,
    serialNumber: serialNumber,
    serialString: serialString,
    modelName: modelName,
  );
}
