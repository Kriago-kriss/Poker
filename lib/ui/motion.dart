import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';


// Плавность: появление элементов, анимированные числа, переходы между экранами.

// Элемент плавно появляется: выезжает, увеличивается и проявляется.
class Appear extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final int durationMs;
  final Offset from; // откуда выезжает (в пикселях)
  final double fromScale;

  const Appear({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.durationMs = 380,
    this.from = const Offset(0, 14),
    this.fromScale = 0.92,
  });

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.durationMs),
  );

  @override
  void initState() {
    super.initState();
    if (widget.delayMs <= 0) {
      controller.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) {
          controller.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        double t = Curves.easeOutCubic.transform(controller.value);
        return Opacity(
          opacity: Curves.easeOut.transform(controller.value),
          child: Transform.translate(
            offset: Offset.lerp(widget.from, Offset.zero, t)!,
            child: Transform.scale(scale: widget.fromScale + (1 - widget.fromScale) * t, child: child),
          ),
        );
      },
    );
  }
}

// Число, которое плавно «докручивается» до нового значения.
class CountUp extends StatefulWidget {
  final int value;
  final TextStyle style;
  final String Function(int value) format;
  final int durationMs;

  const CountUp({
    super.key,
    required this.value,
    required this.style,
    required this.format,
    this.durationMs = 500,
  });

  @override
  State<CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<CountUp> {
  late int from = widget.value;

  @override
  void didUpdateWidget(covariant CountUp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      from = oldWidget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(widget.value),
      tween: Tween<double>(begin: from.toDouble(), end: widget.value.toDouble()),
      duration: Duration(milliseconds: widget.durationMs),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) {
        return Text(widget.format(v.round()), style: widget.style, maxLines: 1);
      },
    );
  }
}

// Мягкий переход между экранами: новый экран проявляется и немного поднимается.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    Animation<double> curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    Animation<double> behind = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: Listenable.merge([curved, behind]),
      child: child,
      builder: (context, child) {
        double t = curved.value;
        double b = behind.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0) * (1 - b * 0.35),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 36),
            child: Transform.scale(scale: (0.97 + 0.03 * t) * (1 - b * 0.03), child: child),
          ),
        );
      },
    );
  }
}

// Пульсирующее свечение (например, вокруг игрока, чей ход).
class Pulse extends StatefulWidget {
  final Widget Function(BuildContext context, double t) builder;
  final int periodMs;

  const Pulse({super.key, required this.builder, this.periodMs = 1200});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> {
  // Пульсация вместе с общим пульсом (20 раз в секунду), а не на каждом кадре: каждый кадр
  // на вебе перерисовывает весь экран, а медленному мягкому свечению этого хватает.
  @override
  void initState() {
    super.initState();
    Heartbeat.add(tick);
  }

  void tick() {
    if (mounted && TickerMode.of(context)) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    Heartbeat.remove(tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    double phase = (Heartbeat.clock.elapsedMilliseconds % widget.periodMs) / widget.periodMs;
    return RepaintBoundary(child: widget.builder(context, (sin(phase * 2 * pi) + 1) / 2));
  }
}

// Общий «пульс» для всего, что тикает (свечение, отсчёты, снег): один таймер на приложение,
// 20 раз в секунду. Все тикающие виджеты обновляются в одном кадре. 20 вместо 30 - на четверть
// меньше работы за столом, а полоска хода сдвигается за шаг меньше чем на 2 точки (см. PERF.md).
class Heartbeat {
  static final Set<VoidCallback> _listeners = {};
  static Timer? _timer;
  static final Stopwatch clock = Stopwatch()..start();

  static void add(VoidCallback listener) {
    _listeners.add(listener);
    _timer ??= Timer.periodic(const Duration(milliseconds: 50), (t) {
      for (VoidCallback l in List<VoidCallback>.of(_listeners)) {
        l();
      }
    });
  }

  static void remove(VoidCallback listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }
}

// Плавное «тиканье» каждый кадр (для таймера хода).
class EveryFrame extends StatefulWidget {
  final Widget Function(BuildContext context) builder;

  const EveryFrame({super.key, required this.builder});

  @override
  State<EveryFrame> createState() => _EveryFrameState();
}

class _EveryFrameState extends State<EveryFrame> {
  // Отсчёты (ход, вскрытие, докупка) обновляются вместе с общим пульсом - полоска движется плавно,
  // а стол не перерисовывается на каждом кадре.
  @override
  void initState() {
    super.initState();
    Heartbeat.add(tick);
  }

  void tick() {
    if (mounted && TickerMode.of(context)) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    Heartbeat.remove(tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(child: widget.builder(context));
  }
}
