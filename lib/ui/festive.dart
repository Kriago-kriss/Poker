import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';

import 'motion.dart' show Heartbeat;

// Новогоднее оформление: падающий снег, гирлянда и снежинки.

// Снег поверх экрана. Снежинки не мешают нажатиям и рисуются одним слоем.
class Snowfall extends StatefulWidget {
  final int count;

  const Snowfall({super.key, this.count = 46});

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall> {
  // Полный цикл 60 секунд: снежинки падают с разной скоростью и не выглядят повторяющимися.
  // Снег медленный: двигается вместе с общим пульсом (20 раз в секунду), а не на каждом кадре.
  final ValueNotifier<double> controller = ValueNotifier<double>(0);
  late final List<_Flake> flakes = _makeFlakes(widget.count);

  @override
  void initState() {
    super.initState();
    Heartbeat.add(tick);
  }

  void tick() {
    // Скрытая вкладка или закрытый экран снег не двигают.
    if (!mounted || !TickerMode.of(context)) {
      return;
    }
    controller.value = (Heartbeat.clock.elapsedMilliseconds % 60000) / 60000.0;
  }

  @override
  void dispose() {
    Heartbeat.remove(tick);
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
  final ValueListenable<double> time;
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

// Тёплая гирлянда по бортику стола: тонкий провод и золотистые огоньки со свечением.
void paintGarland(Canvas canvas, Rect oval, {int bulbs = 40, double size = 3}) {
  Paint wire = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = const Color(0x99201008);
  canvas.drawOval(oval, wire);
  Offset c = oval.center;
  double rx = oval.width / 2;
  double ry = oval.height / 2;
  // Свечение - мягкий градиент, а не размытие: так гирлянда почти ничего не стоит при перерисовке.
  for (int i = 0; i < bulbs; i++) {
    double a = 2 * pi * i / bulbs - pi / 2;
    Offset p = c + Offset(cos(a) * rx, sin(a) * ry);
    Paint glow = Paint()
      ..shader = RadialGradient(colors: const [Color(0x77FFC861), Color(0x00FFC861)])
          .createShader(Rect.fromCircle(center: p, radius: size * 3.6));
    canvas.drawCircle(p, size * 3.6, glow);
    canvas.drawCircle(p, size, Paint()..color = i.isEven ? const Color(0xFFFFE6A8) : const Color(0xFFFFCF6E));
    canvas.drawCircle(p, size * 0.45, Paint()..color = const Color(0xFFFFFBEF));
  }
}

// Картинка-украшение «Нового года» (ветки, шары, праздничная заставка).
class FestiveImage extends StatelessWidget {
  final String name;
  final double width;

  const FestiveImage(this.name, {super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Image.asset(
        'assets/festive/$name.webp',
        width: width,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => SizedBox(width: width),
      ),
    );
  }
}

// Новогодний год для надписи «С Новым годом!»: с июля - наступающий.
String festiveYears(DateTime now) {
  int year = now.month >= 7 ? now.year + 1 : now.year;
  return '${year - 1}–$year';
}
