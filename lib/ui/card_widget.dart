import 'dart:math';

import 'package:flutter/material.dart';

import 'package:poker_engine/cards.dart';
import 'design.dart';

// Открытая карта, нарисованная без картинок: ранг и масть.
// Цвета и шрифт берутся из выбранного дизайна.
// Колода в 4 цвета: пики чёрные, червы красные, бубны синие, трефы зелёные.
Color suitColorOf(PokerDesign d, int suit) {
  switch (suit) {
    case 1:
      return d.cardRed;
    case 2:
      return d.cardBlue;
    case 3:
      return d.cardGreen;
    default:
      return d.cardBlack;
  }
}

class CardFace extends StatelessWidget {
  final String code; // например "Ah"
  final double width;
  final bool dimmed;
  final Color? suitColor; // особый цвет масти (для заставки)
  final Color? highlight; // обводка карты, входящей в комбинацию

  const CardFace({
    super.key,
    required this.code,
    required this.width,
    this.dimmed = false,
    this.suitColor,
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    PlayingCard card = PlayingCard.fromCode(code);
    Color color = suitColorOf(d, card.suit);
    Color suit = suitColor ?? color;
    double height = width * 1.4;

    Widget content;
    if (width < 34) {
      // Маленькая карта: ранг и масть по центру.
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            rankLabels[card.rank],
            style: TextStyle(color: color, fontSize: width * 0.46, fontWeight: FontWeight.w800, height: 1.0),
          ),
          Text(
            suitSymbols[card.suit],
            style: TextStyle(color: suit, fontSize: width * 0.46, height: 1.05),
          ),
        ],
      );
    } else {
      // Большая карта: ранг в углу, крупная масть внизу.
      content = Stack(
        children: [
          Positioned(
            left: width * 0.1,
            top: width * 0.04,
            child: Text(
              rankLabels[card.rank],
              style: TextStyle(color: color, fontSize: width * 0.36, fontWeight: FontWeight.w800, height: 1.15),
            ),
          ),
          Align(
            alignment: const Alignment(0.2, 0.55),
            child: Text(
              suitSymbols[card.suit],
              style: TextStyle(color: suit, fontSize: width * 0.56, height: 1.0),
            ),
          ),
        ],
      );
    }

    Color? glow = highlight;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 300),
      opacity: dimmed ? 0.45 : 1.0,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: d.cardFace,
          borderRadius: BorderRadius.circular(width * 0.12),
          border: Border.all(
            color: glow ?? const Color(0x33000000),
            width: glow == null ? 0.8 : max(2.0, width * 0.07),
          ),
          boxShadow: [
            const BoxShadow(color: Color(0x77000000), blurRadius: 4, offset: Offset(1, 3)),
            if (glow != null) BoxShadow(color: glow.withAlpha(170), blurRadius: width * 0.3, spreadRadius: width * 0.03),
          ],
        ),
        child: content,
      ),
    );
  }
}

// Карта, которая переворачивается: code == null - рубашка, иначе - лицом вверх.
// Когда карта открывается (или появляется сразу открытой с flipIn), она красиво переворачивается.
class FlipCard extends StatefulWidget {
  final String? code;
  final double width;
  final bool dimmed;
  final Color? highlight;
  final bool flipIn; // появиться рубашкой и перевернуться
  final int delayMs;

  const FlipCard({
    super.key,
    required this.code,
    required this.width,
    this.dimmed = false,
    this.highlight,
    this.flipIn = false,
    this.delayMs = 0,
  });

  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  String? shown; // какая карта нарисована на лицевой стороне

  @override
  void initState() {
    super.initState();
    shown = widget.code;
    if (widget.code != null && widget.flipIn) {
      flipUp();
    } else {
      controller.value = widget.code == null ? 0 : 1;
    }
  }

  void flipUp() {
    controller.value = 0;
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
  void didUpdateWidget(covariant FlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.code != null && oldWidget.code == null) {
      shown = widget.code;
      flipUp();
    } else if (widget.code == null && oldWidget.code != null) {
      controller.value = 0;
    } else if (widget.code != oldWidget.code) {
      shown = widget.code;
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
      builder: (context, child) {
        double t = Curves.easeInOutCubic.transform(controller.value);
        bool face = t >= 0.5 && shown != null;
        double angle = face ? (t - 1) * pi : t * pi;
        Widget side = face
            ? CardFace(code: shown!, width: widget.width, dimmed: widget.dimmed, highlight: widget.highlight)
            : CardBack(width: widget.width);
        // Во время переворота карта чуть приподнимается.
        double lift = 1 + 0.08 * sin(t * pi);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0016)
            ..rotateY(angle)
            ..scaleByDouble(lift, lift, 1, 1),
          child: side,
        );
      },
    );
  }
}

class _BackPatternPainter extends CustomPainter {
  final Color line;
  final bool lattice;

  _BackPatternPainter(this.line, this.lattice);

  @override
  void paint(Canvas canvas, Size size) {
    double inset = size.width * 0.12;
    RRect inner = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2),
      Radius.circular(size.width * 0.08),
    );
    Paint border = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.8, size.width * 0.035);
    canvas.drawRRect(inner, border);
    if (lattice) {
      // Сетка из диагоналей, как на классических рубашках.
      canvas.save();
      canvas.clipRRect(inner);
      Paint thin = Paint()
        ..color = line.withAlpha(110)
        ..strokeWidth = max(0.5, size.width * 0.02);
      double step = size.width / 5;
      for (double x = -size.height; x < size.width + size.height; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), thin);
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), thin);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BackPatternPainter oldDelegate) {
    return oldDelegate.line != line || oldDelegate.lattice != lattice;
  }
}

// Рубашка карты.
class CardBack extends StatelessWidget {
  final double width;

  const CardBack({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Container(
      width: width,
      height: width * 1.4,
      decoration: BoxDecoration(
        color: d.cardBack,
        borderRadius: BorderRadius.circular(width * 0.12),
        border: Border.all(color: d.goldFrame ? d.cardFace : d.cardBackLine, width: 1.2),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2)),
        ],
      ),
      child: CustomPaint(
        painter: _BackPatternPainter(d.cardBackLine, d.goldFrame),
      ),
    );
  }
}

// Пустое место под карту на столе.
class CardSlot extends StatelessWidget {
  final double width;

  const CardSlot({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: width * 1.4,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.12),
        border: Border.all(color: const Color(0x33FFFFFF), width: 1),
      ),
    );
  }
}
