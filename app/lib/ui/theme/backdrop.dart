import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'backdrop_frame.dart';
import 'surfaces.dart';

/// Clean full-screen page background: vertical gradient + two subtle accent glows.
/// Video wallpaper & animated frame-loop machinery removed in DSH Orb slimming.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child, this.glow = true});

  final Widget child;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final s = DshSurfaces.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BackdropPainter(
                  top: s.backdropTop,
                  bottom: s.backdropBottom,
                  glowPrimary: glow ? s.glowPrimary : null,
                  glowSecondary: glow ? s.glowSecondary : null,
                ),
              ),
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ],
    );
  }
}

/// Feathered band of the page's backdrop behind floating bars / headers.
class BackdropVeil extends StatelessWidget {
  const BackdropVeil({super.key, required this.solidHeight, this.feather = 14, this.glow = true}) : fromTop = false;

  BackdropVeil.top({super.key, required double height, this.feather = 14, this.glow = true})
    : solidHeight = _FixedHeight(height),
      fromTop = true;

  final ValueListenable<double> solidHeight;
  final double feather;
  final bool glow;
  final bool fromTop;

  @override
  Widget build(BuildContext context) {
    final s = DshSurfaces.of(context);
    final frame = BackdropFrame.maybeOf(context);
    final area = frame?.area ?? MediaQuery.sizeOf(context);
    final origin = frame?.origin ?? Offset.zero;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _VeilPainter(
            solidHeight: solidHeight,
            feather: feather,
            fromTop: fromTop,
            backdrop: _BackdropPainter(
              top: s.backdropTop,
              bottom: s.backdropBottom,
              glowPrimary: glow ? s.glowPrimary : null,
              glowSecondary: glow ? s.glowSecondary : null,
              area: area,
              origin: origin,
            ),
          ),
        ),
      ),
    );
  }
}

class _FixedHeight implements ValueListenable<double> {
  const _FixedHeight(this.value);
  @override
  final double value;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

class _VeilPainter extends CustomPainter {
  _VeilPainter({required this.solidHeight, required this.feather, required this.fromTop, required this.backdrop})
    : super(repaint: solidHeight);

  final ValueListenable<double> solidHeight;
  final double feather;
  final bool fromTop;
  final _BackdropPainter backdrop;

  @override
  void paint(Canvas canvas, Size size) {
    final h = solidHeight.value.clamp(0.0, size.height);
    if (h <= 0 && feather <= 0) return;
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    backdrop.paint(canvas, size);
    final total = (h + feather).clamp(1.0, size.height);
    final solidFrac = (h / total).clamp(0.0, 1.0);
    final mask = fromTop
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            stops: [0, solidFrac, 1],
          ).createShader(Rect.fromLTWH(0, 0, size.width, total))
        : LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            stops: [0, solidFrac, 1],
          ).createShader(Rect.fromLTWH(0, size.height - total, size.width, total));
    canvas.drawRect(rect, Paint()..blendMode = BlendMode.dstIn..shader = mask);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VeilPainter old) =>
      old.feather != feather || old.fromTop != fromTop || old.backdrop.shouldRepaint(backdrop);
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({
    required this.top,
    required this.bottom,
    this.glowPrimary,
    this.glowSecondary,
    this.area,
    this.origin = Offset.zero,
  });

  final Color top;
  final Color bottom;
  final Color? glowPrimary;
  final Color? glowSecondary;
  final Size? area;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final full = area ?? size;
    final fullRect = Rect.fromLTWH(-origin.dx, -origin.dy, full.width, full.height);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(fullRect),
    );
    if (glowPrimary case final p?) {
      final r = math.max(full.width, full.height) * 0.72;
      final c = Offset(fullRect.right - full.width * 0.12, fullRect.top + full.height * 0.08);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(colors: [p, p.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    if (glowSecondary case final s?) {
      final r = math.max(full.width, full.height) * 0.68;
      final c = Offset(fullRect.left + full.width * 0.1, fullRect.bottom - full.height * 0.12);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(colors: [s, s.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.top != top ||
      old.bottom != bottom ||
      old.glowPrimary != glowPrimary ||
      old.glowSecondary != glowSecondary ||
      old.area != area ||
      old.origin != origin;
}
