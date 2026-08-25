/// 정렬 캔버스 — 모니터 사각형 드래그, 자석 스냅 가이드, 키보드 미세 조정.
///
/// 입력 처리: 제스처 경합(InteractiveViewer의 pan 독점)을 피하기 위해
/// InteractiveViewer는 변환 렌더러로만 쓰고(pan/scale 비활성) 입력은
/// Listener가 원시 포인터 이벤트로 직접 판정한다.
///  - 프라이머리 버튼 + 모니터 히트 → 모니터 드래그(스냅 적용)
///  - 프라이머리 버튼 + 빈 공간 / 미들 버튼 → 캔버스 팬
///  - 휠 → 커서 중심 줌
///  - 클릭(이동 없는 press/release) → 선택 + 키보드 포커스
///  - 세컨더리 클릭 → 컨텍스트 메뉴
/// 좌표계: 데스크톱 물리 픽셀(월드) ↔ 스크린(로컬) 변환은 이 파일이 책임진다.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/snap.dart';
import '../i18n.dart';

/// 바탕화면을 [dst]에 cover-fit으로 그릴 때 사용할 원본 잘림 사각형.
/// (가로·세로 비율이 달라도 잘리는 영역이 중앙이 되도록 한다)
Rect wallpaperCoverSrc(int srcW, int srcH, double dstW, double dstH) {
  if (srcW <= 0 || srcH <= 0 || dstW <= 0 || dstH <= 0) return Rect.zero;
  final scale = math.max(dstW / srcW, dstH / srcH);
  return Rect.fromCenter(
    center: Offset(srcW / 2, srcH / 2),
    width: dstW / scale,
    height: dstH / scale,
  );
}

/// 캔버스가 그릴 모니터 표시 모델 (AppState 캔버스 타깃 + 메타).
class CanvasMonitor {
  const CanvasMonitor({
    required this.target,
    required this.number,
    required this.displayName,
    required this.identityReliable,
    this.fallbackKey,
  });

  final MonitorTarget target;
  final int number;
  final String displayName;
  final bool identityReliable;

  /// 포트 기반 식별 키("instance:...") — 식별 정보 다이얼로그 표시용.
  final String? fallbackKey;

  String get identityKey => target.identityKey;
}

class MonitorCanvas extends StatefulWidget {
  const MonitorCanvas({
    super.key,
    required this.monitors,
    required this.selectedKey,
    required this.onSelect,
    required this.onMove,
    required this.onRotate,
    required this.onSetPrimary,
    required this.onApply,
    this.wallpaper,
    this.lang = 'ko',
  });

  final List<CanvasMonitor> monitors;
  final String? selectedKey;
  final ValueChanged<String?> onSelect;
  final void Function(String key, int x, int y) onMove;
  final void Function(String key) onRotate;
  final void Function(String key) onSetPrimary;
  final VoidCallback onApply;

  /// 미리보기로 그릴 바탕화면 이미지(없으면 단색).
  final ui.Image? wallpaper;
  final String lang;

  @override
  State<MonitorCanvas> createState() => _MonitorCanvasState();
}

class _MonitorCanvasState extends State<MonitorCanvas> {
  final TransformationController _controller = TransformationController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'monitor-canvas');
  SnapGuide? _activeGuide;
  bool _didFit = false;

  static const double _padding = 120;
  static const double _minScale = 0.05;
  static const double _maxScale = 4.0;

  // 진행 중 상호작용 (동시에 하나만)
  _MonitorDrag? _monitorDrag;
  Offset? _panStart; // 스크린 좌표
  Offset? _secondaryDownWorld;
  Offset? _pressScreen; // 클릭 판정용

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ---- 좌표 변환 ----

  Matrix4 get _matrix => _controller.value;
  double get _scale => _matrix.storage[0]; // 균일 스케일 가정

  /// 스크린 좌표 → 데스크톱 물리 픽셀(월드).
  /// 역행렬 결과는 캔버스 자식 좌표(0..worldSize)이므로 페인터가 평행이동한
  /// 만큼(원점−패딩) 되돌려야 히트 테스트 좌표계와 일치한다.
  Offset _screenToWorld(Offset screen) {
    final child = MatrixUtils.transformPoint(_matrix.clone()..invert(), screen);
    final b = _bounds();
    return child + Offset(b.left - _padding, b.top - _padding);
  }

  Rect _worldRect(CanvasMonitor m) => Rect.fromLTWH(
        m.target.x.toDouble(),
        m.target.y.toDouble(),
        m.target.width.toDouble(),
        m.target.height.toDouble(),
      );

  Rect _bounds() {
    if (widget.monitors.isEmpty) {
      return Rect.fromLTWH(0, 0, 1920, 1080);
    }
    var r = _worldRect(widget.monitors.first);
    for (final m in widget.monitors) {
      r = r.expandToInclude(_worldRect(m));
    }
    return r;
  }

  CanvasMonitor? _hitTest(Offset world) {
    for (final m in widget.monitors) {
      if (_worldRect(m).contains(world)) return m;
    }
    return null;
  }

  // ---- 원시 포인터 입력 ----

  void _onPointerDown(PointerDownEvent e) {
    _focusNode.requestFocus();
    _pressScreen = e.localPosition;

    if (e.kind == PointerDeviceKind.mouse &&
        e.buttons & kSecondaryButton != 0) {
      _secondaryDownWorld = _screenToWorld(e.localPosition);
      return;
    }
    if (e.buttons & kPrimaryButton != 0) {
      final world = _screenToWorld(e.localPosition);
      final hit = _hitTest(world);
      assert(() {
        debugPrint(
            '[canvas] down local=${e.localPosition} world=$world '
            'hit=${hit?.identityKey ?? "none"} scale=${_scale.toStringAsFixed(3)}');
        return true;
      }());
      if (hit != null) {
        widget.onSelect(hit.identityKey); // 프레스 즉시 선택(피드백)
        _monitorDrag = _MonitorDrag(
          key: hit.identityKey,
          startWorld: world,
          originX: hit.target.x,
          originY: hit.target.y,
        );
      } else {
        _panStart = e.localPosition;
      }
    } else if (e.buttons & kMiddleMouseButton != 0) {
      _panStart = e.localPosition;
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_monitorDrag != null) {
      final drag = _monitorDrag!;
      final moving =
          widget.monitors.firstWhere((m) => m.identityKey == drag.key);
      final others = [
        for (final m in widget.monitors)
          if (m.identityKey != drag.key) _worldRect(m),
      ];
      final world = _screenToWorld(e.localPosition);
      final rawX = (drag.originX + (world.dx - drag.startWorld.dx)).round();
      final rawY = (drag.originY + (world.dy - drag.startWorld.dy)).round();
      final snap = computeSnap(
        moving: _worldRect(moving),
        x: rawX,
        y: rawY,
        others: others,
      );
      setState(() => _activeGuide = snap.guide);
      widget.onMove(drag.key, snap.offsetX, snap.offsetY);
      return;
    }
    if (_panStart != null) {
      final delta = e.localPosition - _panStart!;
      final m = _matrix.clone()
        ..translateByDouble(delta.dx, delta.dy, 0, 1);
      _controller.value = m;
      _panStart = e.localPosition;
      _pressScreen = null; // 이동했으므로 클릭 아님
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    // 세컨더리 업 → 컨텍스트 메뉴.
    if (_secondaryDownWorld != null) {
      final hit = _hitTest(_secondaryDownWorld!);
      if (hit != null) {
        _showMenu(hit, e.position);
      }
      _secondaryDownWorld = null;
      return;
    }
    // 이동 없는 프라이머리 업 → 클릭 판정(빈 공간 클릭은 선택 해제).
    final wasClick = _pressScreen != null &&
        (e.localPosition - _pressScreen!).distance < 4;
    if (wasClick && _monitorDrag == null && _panStart == null) {
      final hit = _hitTest(_screenToWorld(e.localPosition));
      widget.onSelect(hit?.identityKey);
    }
    _monitorDrag = null;
    _panStart = null;
    _pressScreen = null;
    if (_activeGuide != null) setState(() => _activeGuide = null);
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _monitorDrag = null;
    _panStart = null;
    _pressScreen = null;
    _secondaryDownWorld = null;
    if (_activeGuide != null) setState(() => _activeGuide = null);
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    _zoomAt(e.localPosition, e.scrollDelta.dy);
  }

  /// [screen] 위치를 고정하고 배율 변경.
  void _zoomAt(Offset screen, double scrollDelta) {
    final oldScale = _scale;
    final newScale =
        (oldScale * math.pow(1.0015, -scrollDelta)).clamp(_minScale, _maxScale);
    final world = _screenToWorld(screen);
    // screen = world*scale + t  →  t' = screen - world*scale'
    final m = Matrix4.identity()
      ..translateByDouble(screen.dx - world.dx * newScale,
          screen.dy - world.dy * newScale, 0, 1)
      ..scaleByDouble(newScale, newScale, 1.0, 1.0);
    _controller.value = m;
  }

  // ---- 키보드 ----

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = widget.selectedKey;
    if (key == null) return KeyEventResult.ignored;
    final target =
        widget.monitors.firstWhere((m) => m.identityKey == key).target;
    var step = 1;
    var jump = false;
    final ctl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (ctl) {
      jump = true;
    } else if (shift) {
      step = 10;
    }
    var x = target.x;
    var y = target.y;
    if (e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      widget.onApply();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      widget.onSelect(null);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      x -= jump ? 100 : step;
    } else if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      y -= jump ? 100 : step;
    } else if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
      x += jump ? 100 : step;
    } else if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      y += jump ? 100 : step;
    } else {
      return KeyEventResult.ignored;
    }
    final moving = widget.monitors.firstWhere((m) => m.identityKey == key);
    final others = [
      for (final m in widget.monitors)
        if (m.identityKey != key) _worldRect(m),
    ];
    final snap = computeSnap(
      moving: _worldRect(moving),
      x: x,
      y: y,
      others: others,
      threshold: jump ? 120 : defaultSnapThreshold,
    );
    widget.onMove(key, snap.offsetX, snap.offsetY);
    return KeyEventResult.handled;
  }

  // ---- 빌드 ----

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bounds = _bounds();
    final worldSize = Size(
      bounds.width + _padding * 2,
      bounds.height + _padding * 2,
    );

    return LayoutBuilder(builder: (context, constraints) {
      if (!_didFit && constraints.biggest.isFinite) {
        _didFit = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final scale = math.min(
            constraints.biggest.width / worldSize.width,
            constraints.biggest.height / worldSize.height,
          );
          final s = scale.clamp(_minScale, _maxScale);
          _controller.value = Matrix4.identity()..scaleByDouble(s, s, 1.0, 1.0);
        });
      }
      return Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: _monitorDrag != null || _panStart != null
              ? SystemMouseCursors.grabbing
              : MouseCursor.defer,
          child: Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            onPointerSignal: _onPointerSignal,
            behavior: HitTestBehavior.opaque,
            child: InteractiveViewer(
              transformationController: _controller,
              panEnabled: false,
              scaleEnabled: false,
              maxScale: _maxScale,
              minScale: _minScale,
              boundaryMargin: const EdgeInsets.all(2000),
              constrained: false,
              child: CustomPaint(
                size: worldSize,
                painter: _LayoutPainter(
                  monitors: widget.monitors,
                  selectedKey: widget.selectedKey,
                  guide: _activeGuide,
                  scheme: scheme,
                  lang: widget.lang,
                  padding: _padding,
                  wallpaper: widget.wallpaper,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  void _showMenu(CanvasMonitor m, Offset globalPosition) {
    final menu = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'primary',
        enabled: !m.target.isPrimary,
        child: Text(tr('dash.setPrimary', widget.lang)),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: 'rotate',
        child: Text(tr('dash.rotate', widget.lang)),
      ),
      PopupMenuItem(
        value: 'info',
        child: Text(tr('dash.identityInfo', widget.lang)),
      ),
    ];
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        overlay.size.width - globalPosition.dx,
        overlay.size.height - globalPosition.dy,
      ),
      items: menu,
    ).then((value) {
      if (!mounted || value == null) return;
      switch (value) {
        case 'primary':
          widget.onSetPrimary(m.identityKey);
        case 'rotate':
          widget.onRotate(m.identityKey);
        case 'info':
          _showIdentityInfo(m);
      }
    });
  }

  void _showIdentityInfo(CanvasMonitor m) {
    // EDID 키 "edid:<제조사>-<제품16진>-<시리얼>"를 사람이 읽는 필드로 나눈다.
    final edidFields = <String>[];
    if (m.identityKey.startsWith('edid:')) {
      final parts = m.identityKey.substring(5).split('-');
      if (parts.length == 3) {
        edidFields
          ..add('제조사 코드: ${parts[0]}')
          ..add('제품 코드: 0x${parts[1]}')
          ..add('시리얼: ${parts[2]}');
      }
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('#${m.number} ${m.displayName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${m.target.width}×${m.target.height} @ '
                '${m.target.frequency}Hz  ·  (${m.target.x}, ${m.target.y})'),
            const SizedBox(height: 8),
            Text('장치: ${m.target.deviceName}'),
            const SizedBox(height: 4),
            for (final f in edidFields) ...[Text(f), const SizedBox(height: 4)],
            if (m.fallbackKey != null) ...[
              Text('인스턴스: ${m.fallbackKey!.replaceFirst('instance:', '')}'),
              const SizedBox(height: 4),
            ],
            Text(m.identityReliable
                ? 'EDID 시리얼 기반 식별'
                : '⚠ 포트 기반 식별 (EDID 시리얼 없음)'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class _MonitorDrag {
  _MonitorDrag({
    required this.key,
    required this.startWorld,
    required this.originX,
    required this.originY,
  });

  final String key;
  final Offset startWorld;
  final int originX;
  final int originY;
}

class _LayoutPainter extends CustomPainter {
  _LayoutPainter({
    required this.monitors,
    required this.selectedKey,
    required this.guide,
    required this.scheme,
    required this.lang,
    required this.padding,
    this.wallpaper,
  });

  final List<CanvasMonitor> monitors;
  final String? selectedKey;
  final SnapGuide? guide;
  final ColorScheme scheme;
  final String lang;
  final double padding;
  final ui.Image? wallpaper;

  @override
  void paint(Canvas canvas, Size size) {
    final b = _paintedBounds();
    canvas.translate(padding - b.left, padding - b.top);

    for (final m in monitors) {
      final rect = Rect.fromLTWH(
        m.target.x.toDouble(),
        m.target.y.toDouble(),
        m.target.width.toDouble(),
        m.target.height.toDouble(),
      );
      final selected = m.identityKey == selectedKey;
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(18));

      if (wallpaper != null) {
        // 바탕화면 cover-fit + 어두운 스트림 — 라벨 가독성 확보.
        final src = wallpaperCoverSrc(
            wallpaper!.width, wallpaper!.height, rect.width, rect.height);
        canvas.save();
        canvas.clipRRect(rrect);
        canvas.drawImageRect(
          wallpaper!,
          src,
          rect,
          Paint()..filterQuality = FilterQuality.medium,
        );
        canvas.drawRect(
          rect,
          Paint()..color = const Color(0xFF000000).withValues(alpha: 0.55),
        );
        canvas.restore();
      }

      final fill = Color.alphaBlend(
        scheme.primaryContainer.withValues(alpha: selected ? 0.55 : 0.32),
        scheme.surface,
      );
      final fillPaint = Paint()..color = fill;
      // 앱 크롬은 무테두리로 정리했지만 모니터 외곽선은 명확히 유지한다
      // (사용자 요구: 디스플레이의 외곽선은 표시되어야 함).
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 6 : 3
        ..color = selected ? scheme.primary : scheme.outline;

      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, borderPaint);

      _drawLabels(canvas, rect, m);
    }

    if (guide != null) {
      final gPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = scheme.tertiary;
      if (guide!.vertical != null) {
        canvas.drawLine(
          Offset(guide!.vertical!, guide!.range.top - 40),
          Offset(guide!.vertical!, guide!.range.bottom + 40),
          gPaint,
        );
      }
      if (guide!.horizontal != null) {
        canvas.drawLine(
          Offset(guide!.range.left - 40, guide!.horizontal!),
          Offset(guide!.range.right + 40, guide!.horizontal!),
          gPaint,
        );
      }
    }
  }

  void _drawLabels(Canvas canvas, Rect rect, CanvasMonitor m) {
    // 배율과 무관하게 일정 크기로 그리기 위해 스케일 보정은 하지 않는다 —
    // 캔버스 기본 스케일(피팅)에서 읽을 수 있는 크기 사용.
    // 바탕화면 위에서는 어두운 스트림 위이므로 밝은 글자를 쓴다.
    final numberColor =
        wallpaper != null ? const Color(0xFFFFFFFF) : scheme.onPrimaryContainer;
    final metaColor =
        wallpaper != null ? const Color(0xE6FFFFFF) : scheme.onSurfaceVariant;
    final numberSpan = TextPainter(
      text: TextSpan(
        text: '${m.number}',
        style: TextStyle(
          fontSize: math.max(48, rect.shortestSide * 0.28),
          fontWeight: FontWeight.w600,
          color: numberColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    numberSpan.paint(
        canvas,
        rect.center -
            Offset(numberSpan.width / 2, numberSpan.height + 12));

    final meta =
        '${m.displayName}  ${m.target.width}×${m.target.height} ${m.target.frequency}Hz'
        '${m.target.isPrimary ? '  ·  ${tr("dash.primary", lang)}' : ''}'
        '${m.identityReliable ? '' : '  ·  ⚠'}';
    final metaSpan = TextPainter(
      text: TextSpan(
        text: meta,
        style: TextStyle(
          fontSize: math.max(22, rect.shortestSide * 0.08),
          color: metaColor,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: rect.width - 16);
    metaSpan.paint(canvas,
        rect.bottomLeft + Offset(8, -metaSpan.height - 6));
  }

  Rect _paintedBounds() {
    var r = Rect.zero;
    for (final m in monitors) {
      r = r.expandToInclude(Rect.fromLTWH(
        m.target.x.toDouble(),
        m.target.y.toDouble(),
        m.target.width.toDouble(),
        m.target.height.toDouble(),
      ));
    }
    if (guide != null) r = r.expandToInclude(guide!.range);
    return r;
  }

  @override
  bool shouldRepaint(covariant _LayoutPainter old) =>
      old.monitors != monitors ||
      old.selectedKey != selectedKey ||
      old.guide != guide ||
      old.wallpaper != wallpaper;
}
