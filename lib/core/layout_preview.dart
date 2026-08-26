/// 복원 알림(토스트)용 레이아웃 미리보기 렌더링 — 배치를 PNG로 그린다.
///
/// 캔버스 페인터와 같은 구도(라운드 사각형 + 번호 라벨)를 컨텍스트 없이
/// 그려 임시 파일로 저장한다. 실패 시 null (알림은 텍스트만으로 계속).
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';

const _bg = Color(0xFFF7FAFD);
const _fill = Color(0xFFD8E7F7);
const _fillPrimary = Color(0xFFB7D3F0);
const _stroke = Color(0xFF0061A4);
const _label = Color(0xFF10314F);

/// [monitors] 배치를 480x240 PNG로 렌더링해 파일 경로를 돌려준다.
/// [outputDir] 미지정 시 임시 디렉터리(테스트에서는 주입해 사용).
Future<String?> renderLayoutPreviewPng(List<MonitorInfo> monitors,
    {Directory? outputDir}) async {
  if (monitors.isEmpty) return null;
  try {
    const size = Size(480, 240);
    const margin = 16.0;

    var bounds = Rect.fromLTWH(
      monitors.first.x.toDouble(),
      monitors.first.y.toDouble(),
      monitors.first.width.toDouble(),
      monitors.first.height.toDouble(),
    );
    for (final m in monitors) {
      bounds = bounds.expandToInclude(Rect.fromLTWH(
        m.x.toDouble(),
        m.y.toDouble(),
        m.width.toDouble(),
        m.height.toDouble(),
      ));
    }
    final scale = math.min(
      (size.width - margin * 2) / bounds.width,
      (size.height - margin * 2) / bounds.height,
    );

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = _bg);

    for (var i = 0; i < monitors.length; i++) {
      final m = monitors[i];
      final rect = Rect.fromLTWH(
        margin + (m.x - bounds.left) * scale,
        margin + (m.y - bounds.top) * scale,
        m.width * scale,
        m.height * scale,
      );
      final rrect =
          RRect.fromRectAndRadius(rect, const Radius.circular(6));
      canvas.drawRRect(
        rrect,
        Paint()..color = m.isPrimary ? _fillPrimary : _fill,
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = m.isPrimary ? 3 : 1.8
          ..color = _stroke,
      );

      final span = TextPainter(
        text: TextSpan(
          text: m.isPrimary ? '#${i + 1} ·' : '#${i + 1}',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: _label,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      span.paint(
          canvas, rect.center - Offset(span.width / 2, span.height / 2));
    }

    final image = await recorder.endRecording().toImage(
        size.width.toInt(), size.height.toInt());
    final data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    final dir = outputDir ?? await getTemporaryDirectory();
    final file =
        File('${dir.path}\\display_align_toast_preview.png');
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file.path;
  } catch (_) {
    return null; // 미리보기 실패가 알림 자체를 막지 않게.
  }
}
