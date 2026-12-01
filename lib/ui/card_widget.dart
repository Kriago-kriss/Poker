import 'dart:math';

import 'package:flutter/material.dart';

import 'package:poker_engine/cards.dart';
import 'design.dart';

// Открытая карта, нарисованная без картинок: ранг и масть.
// Цвета и шрифт берутся из выбранного дизайна.
class CardFace extends StatelessWidget {
  final String code; // например "Ah"
  final double width;
  final bool dimmed;
  final Color? suitColor; // особый цвет масти (для заставки)

  const CardFace({
    super.key,
    required this.code,
    required this.width,
    this.dimmed = false,
    this.suitColor,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    PlayingCard card = PlayingCard.fromCode(code);
    bool red = card.suit == 1 || card.suit == 2;
    Color color = red ? d.cardRed : d.cardBlack;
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

    return Opacity(
      opacity: dimmed ? 0.45 : 1.0,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: d.cardFace,
          borderRadius: BorderRadius.circular(width * 0.12),
          border: Border.all(color: const Color(0x33000000), width: 0.8),
          boxShadow: const [
            BoxShadow(color: Color(0x77000000), blurRadius: 4, offset: Offset(1, 3)),
          ],
        ),
        child: content,
      ),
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
