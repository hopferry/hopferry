import 'dart:math';

import 'package:material_ui/material_ui.dart';

class Harbour extends StatefulWidget {
  const Harbour({super.key});
  @override
  State<Harbour> createState() => _HarbourState();
}

class _HarbourState extends State<Harbour> with SingleTickerProviderStateMixin {
  late final tide = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();
  @override
  void dispose() {
    tide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: AspectRatio(
          aspectRatio: 1.88,
          child: CustomPaint(
            painter: _Scene(
              MediaQuery.disableAnimationsOf(context)
                  ? const AlwaysStoppedAnimation(0.0)
                  : tide,
            ),
          ),
        ),
      );
}

class _Scene extends CustomPainter {
  final Animation<double> clock;
  _Scene(this.clock) : super(repaint: clock);
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 376, size.height / 200);
    final t = clock.value * pi * 2;
    const white = Color(0xfffffcf0),
        ink = Color(0xff122958),
        orange = Color(0xffff704b);
    final brush = Paint()..isAntiAlias = true;
    void dot(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, brush..color = color);
    void box(
      double x,
      double y,
      double w,
      double h,
      double radius,
      Color color,
    ) =>
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(radius),
          ),
          brush..color = color,
        );
    void line(double x, double y, double a, double b, double w, Color color) =>
        c.drawLine(
          Offset(x, y),
          Offset(a, b),
          brush
            ..color = color
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round,
        );
    const sky = Rect.fromLTWH(0, 0, 376, 200);
    c.drawRect(
      sky,
      brush
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff3441c2), Color(0xff8676ef), Color(0xffffb69b)],
        ).createShader(sky),
    );
    brush.shader = null;
    dot(282, 83, 62, Colors.white12);
    dot(282, 83, 51, Colors.white12);
    dot(282, 83, 40, const Color(0xffffdf88));
    for (final p in [
      const Offset(43, 46),
      const Offset(226, 33),
      const Offset(120, 29),
      const Offset(343, 55),
    ]) {
      line(p.dx - 3, p.dy, p.dx + 3, p.dy, 1.6, white);
      line(p.dx, p.dy - 4, p.dx, p.dy + 4, 1.6, white);
    }
    for (var i = 0; i < 24; i++) {
      dot((i * 87) % 376.0, 12 + (i * 43) % 87.0, .9, Colors.white54);
    }
    for (var i = 0; i < 17; i++) {
      dot(
        18 + i * 7,
        91 - 29 * sin(i / 17 * pi) - i * 1.2,
        1.6,
        Colors.white70,
      );
    }
    for (var i = 0; i < 2; i++) {
      final x = 298 + i * 16.0, y = 48 + i * 7.0;
      line(x, y, x + 5, y + 3, 1.8, ink);
      line(x + 5, y + 3, x + 10, y - 1, 1.8, ink);
    }
    dot(4, 169, 67, const Color(0xff5855bd));
    dot(55, 165, 48, const Color(0xff6260ca));
    dot(378, 164, 66, const Color(0xff454bb0));
    dot(330, 170, 51, const Color(0xff5152b0));
    box(0, 131, 376, 80, 0, const Color(0xff508aff));
    for (var i = 0; i < 6; i++) {
      box(
        251 + sin(i + t) * 12,
        134 + i * 5,
        43 - i * 4,
        2,
        2,
        const Color(0xffffcf9f),
      );
    }
    void wave(double y, Color color, double phase) {
      final path = Path()..moveTo(0, 201);
      for (var x = 0.0; x <= 380; x += 2) {
        path.lineTo(x, y + sin(x / 24 + phase) * 4);
      }
      c.drawPath(
        path
          ..lineTo(380, 201)
          ..close(),
        brush..color = color,
      );
    }

    wave(151, const Color(0xff28d4cf), t);
    c.save();
    c.translate(178, 149 + sin(t) * 3);
    c.rotate(.026 * sin(t));
    for (var i = 0; i < 3; i++) {
      dot(
        -41 - sin(t + i) * 6 - i * 11,
        -74 - i * 7,
        5 - i * 1.2,
        Colors.white54,
      );
    }
    box(-39, -68, 18, 32, 3, ink);
    box(-40, -69, 20, 7, 2, orange);
    line(3, -52, 3, -92, 3, ink);
    c.drawPath(
      Path()
        ..moveTo(4, -92)
        ..lineTo(28, -85)
        ..lineTo(4, -77)
        ..close(),
      brush..color = orange,
    );
    box(-17, -56, 51, 29, 6, white);
    box(-21, -59, 58, 6, 3, ink);
    for (var i = 0; i < 3; i++) {
      box(-11 + i * 14, -50, 11, 11, 2, ink);
    }
    box(-56, -35, 114, 27, 6, white);
    for (var i = 0; i < 7; i++) {
      box(-48 + i * 14, -29, 10, 11, 3, ink);
    }
    c.drawPath(
      Path()
        ..moveTo(-72, -14)
        ..lineTo(76, -14)
        ..lineTo(52, 12)
        ..lineTo(-54, 12)
        ..close(),
      brush..color = ink,
    );
    line(-70, -14, 74, -14, 5, orange);
    for (final x in [-41.0, 39.0]) {
      dot(x, -11, 10, white);
      dot(x, -11, 7, orange);
      dot(x, -11, 4, ink);
    }
    c.restore();
    wave(157, const Color(0xff1769ed), -t);
    wave(174, const Color(0xff2445be), t);
    for (var i = 0; i < 14; i++) {
      box(
        (i * 97) % 370.0 + cos(t + i) * 5,
        163 + (i * 19) % 32.0,
        8 + (i % 3) * 6,
        2,
        1,
        Colors.white54,
      );
    }
  }

  @override
  bool shouldRepaint(_Scene old) => clock != old.clock;
}
