import 'package:flutter/material.dart';

import '../game/cards.dart';

// Открытая карта, нарисованная без картинок: ранг и масть.
class CardFace extends StatelessWidget {
  final String code; // например "Ah"
  final double width;
  final bool dimmed;

  const CardFace({super.key, required this.code, required this.width, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    PlayingCard card = PlayingCard.fromCode(code);
    bool red = card.suit == 1 || card.suit == 2;
    Color color = red ? const Color(0xFFD32F2F) : const Color(0xFF111111);
    double height = width * 1.4;
    return Opacity(
      opacity: dimmed ? 0.45 : 1.0,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(width * 0.12),
          border: Border.all(color: const Color(0xFFBDBDBD), width: 0.8),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2)),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              rankLabels[card.rank],
              style: TextStyle(
                color: color,
                fontSize: width * 0.46,
                fontWeight: FontWeight.bold,
                height: 1.0,
              ),
            ),
            Text(
              suitSymbols[card.suit],
              style: TextStyle(color: color, fontSize: width * 0.46, height: 1.05),
            ),
          ],
        ),
      ),
    );
  }
}

// Рубашка карты.
class CardBack extends StatelessWidget {
  final double width;

  const CardBack({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: width * 1.4,
      decoration: BoxDecoration(
        color: const Color(0xFF1E3A8A),
        borderRadius: BorderRadius.circular(width * 0.12),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2)),
        ],
      ),
      child: Center(
        child: Text(
          '♠',
          style: TextStyle(color: const Color(0x66FFFFFF), fontSize: width * 0.5),
        ),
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
