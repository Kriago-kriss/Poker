import 'dart:math';

import 'package:flutter/material.dart';

// Новогоднее оформление: падающий снег, гирлянда и снежинки.

// Снег поверх экрана. Снежинки не мешают нажатиям и рисуются одним слоем.
class Snowfall extends StatefulWidget {
  final int count;

  const Snowfall({super.key, this.count = 46});

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall> with SingleTickerProviderStateMixin {
  // Полный цикл 60 секунд: снежинки падают с разной скоростью и не выглядят повторяющимися.
  late final AnimationController controller = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();
  late final List<_Flake> flakes = _makeFlakes(widget.count);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(painter: _SnowPainter(controller, flakes), size: Size.infinite),
      ),
    );
  }
}

class _Flake {
  final double x; // 0..1 по ширине
  final double y; // 0..1 начальная высота
  final double speed; // экранов в секунду
  final double radius;
  final double sway; // насколько качается в стороны (пикселей)
  final double phase;
  final double alpha;

  _Flake(this.x, this.y, this.speed, this.radius, this.sway, this.phase, this.alpha);
}

List<_Flake> _makeFlakes(int count) {
  Random random = Random(2027);
  return [
    for (int i = 0; i < count; i++)
      _Flake(
        random.nextDouble(),
        random.nextDouble(),
        // Скорость подобрана так, чтобы за 60 секунд снежинка пролетала целое число экранов:
        // тогда на стыке цикла снег не «прыгает».
        (3 + random.nextInt(6)) / 60.0,
        0.9 + random.nextDouble() * 2.2,
        4 + random.nextDouble() * 14,
        random.nextDouble() * 2 * pi,
        0.35 + random.nextDouble() * 0.5,
      ),
  ];
}

class _SnowPainter extends CustomPainter {
  final Animation<double> time;
  final List<_Flake> flakes;

  _SnowPainter(this.time, this.flakes) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    double seconds = time.value * 60;
    Paint paint = Paint();
    for (_Flake f in flakes) {
      double y = (f.y + f.speed * seconds) % 1.0;
      // 9 качаний за цикл - на стыке цикла снежинка тоже не прыгает.
      double x = f.x * size.width + sin(seconds * 2 * pi * 9 / 60 + f.phase) * f.sway;
      paint.color = Colors.white.withValues(alpha: f.alpha);
      canvas.drawCircle(Offset(x, y * (size.height + 20) - 10), f.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => oldDelegate.flakes != flakes;
}

// Цвета лампочек гирлянды.
const List<Color> garlandColors = [Color(0xFFFF4D5A), Color(0xFFFFD45A), Color(0xFF5AE08B), Color(0xFF5AB4FF), Color(0xFFFF8BE0)];

// Гирлянда по бортику стола: провод и лампочки со свечением.
void paintGarland(Canvas canvas, Rect oval, {int bulbs = 22, double size = 4}) {
  Paint wire = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = const Color(0xCC1B3A22);
  canvas.drawOval(oval, wire);
  Offset c = oval.center;
  double rx = oval.width / 2;
  double ry = oval.height / 2;
  for (int i = 0; i < bulbs; i++) {
    double a = 2 * pi * i / bulbs - pi / 2;
    Offset p = c + Offset(cos(a) * rx, sin(a) * ry);
    Color color = garlandColors[i % garlandColors.length];
    canvas.drawCircle(p, size * 2.2, Paint()
      ..color = color.withValues(alpha: 0.35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 1.4));
    canvas.drawCircle(p, size, Paint()..color = color);
    canvas.drawCircle(p - Offset(size * 0.3, size * 0.3), size * 0.35, Paint()..color = Colors.white.withValues(alpha: 0.8));
  }
}

// Снежинка: шесть лучей с веточками.
void paintSnowflake(Canvas canvas, Offset center, double radius, Paint paint) {
  for (int i = 0; i < 6; i++) {
    double a = pi / 3 * i - pi / 2;
    Offset dir = Offset(cos(a), sin(a));
    Offset end = center + dir * radius;
    canvas.drawLine(center, end, paint);
    for (double t in [0.45, 0.72]) {
      Offset base = center + dir * radius * t;
      double len = radius * (t < 0.5 ? 0.32 : 0.22);
      for (double side in [-1, 1]) {
        double b = a + side * pi / 4;
        canvas.drawLine(base, base + Offset(cos(b), sin(b)) * len, paint);
      }
    }
  }
}

// Снежная шапка сверху на плашке или столе: белая волна с тенью.
class SnowCapPainter extends CustomPainter {
  const SnowCapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    Path path = Path()..moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height * 0.45);
    int bumps = max(3, (size.width / 26).round());
    double step = size.width / bumps;
    for (int i = bumps; i > 0; i--) {
      double x = step * i;
      double depth = size.height * (i.isEven ? 0.95 : 0.7);
      path.quadraticBezierTo(x - step / 2, depth, x - step, size.height * 0.45);
    }
    path.close();
    canvas.drawPath(path.shift(const Offset(0, 1.5)), Paint()..color = const Color(0x33000000));
    canvas.drawPath(path, Paint()..color = const Color(0xFFF4F8FF));
  }

  @override
  bool shouldRepaint(covariant SnowCapPainter oldDelegate) => false;
}
