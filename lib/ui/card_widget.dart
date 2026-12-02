import 'dart:math';

import 'package:flutter/material.dart';

import 'package:poker_engine/cards.dart';
import 'design.dart';
import 'festive.dart';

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

// Какой колодой играют: «Классика», «Лисья луна», «Неоновая ночь», «Имперское золото».
// Задаётся для куска экрана (стол, меню колод), карты внутри рисуются этой колодой.
class DeckSkin extends InheritedWidget {
  final String skin;

  const DeckSkin({super.key, required this.skin, required super.child});

  static String of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DeckSkin>()?.skin ?? 'classic';
  }

  @override
  bool updateShouldNotify(DeckSkin oldWidget) => oldWidget.skin != skin;
}

const Map<String, String> deckNames = {
  'classic': 'Классика',
  'foxmoon': 'Лисья луна',
  'neon': 'Неоновая ночь',
  'imperial': 'Имперское золото',
};

// Неоновые масти: пики фиолетовые, червы розовые, бубны голубые, трефы салатовые.
const List<Color> neonSuitColors = [Color(0xFFB388FF), Color(0xFFFF4DA6), Color(0xFF4DE8FF), Color(0xFFB6FF4D)];

class CardFace extends StatelessWidget {
  final String code; // например "Ah"
  final double width;
  final bool dimmed;
  final Color? suitColor; // особый цвет масти (для заставки)
  final Color? highlight; // обводка карты, входящей в комбинацию
  final String? skin; // колода; null - как задано вокруг (DeckSkin)

  const CardFace({
    super.key,
    required this.code,
    required this.width,
    this.dimmed = false,
    this.suitColor,
    this.highlight,
    this.skin,
  });

  @override
  Widget build(BuildContext context) {
    String deck = skin ?? DeckSkin.of(context);
    if (deck == 'foxmoon') {
      return _framed(context, Image.asset(
        'assets/decks/foxmoon/$code.webp',
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => const ColoredBox(color: Color(0xFF0F3B2A)),
      ), const Color(0xFFD8B25A));
    }
    if (deck == 'neon' || deck == 'imperial') {
      return _framed(context, _StyledFace(code: code, width: width, neon: deck == 'neon'),
          deck == 'neon' ? const Color(0xFF7C4DFF) : const Color(0xFFE8C36A));
    }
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
              style: TextStyle(
                color: color,
                fontSize: width * (d.bigIndexCards ? 0.5 : 0.36),
                fontWeight: d.bigIndexCards ? FontWeight.w500 : FontWeight.w800,
                height: 1.15,
              ),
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

  // Рамка карты из колоды-картинки или стилизованной колоды.
  Widget _framed(BuildContext context, Widget inner, Color edge) {
    Color? glow = highlight;
    double radius = width * 0.1;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 300),
      opacity: dimmed ? 0.45 : 1.0,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: glow ?? edge.withAlpha(200), width: glow == null ? max(0.8, width * 0.015) : max(2.0, width * 0.07)),
          boxShadow: [
            const BoxShadow(color: Color(0x77000000), blurRadius: 4, offset: Offset(1, 3)),
            if (glow != null) BoxShadow(color: glow.withAlpha(170), blurRadius: width * 0.3, spreadRadius: width * 0.03),
          ],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: inner),
      ),
    );
  }
}

// Лицо карты «Неоновой ночи» и «Имперского золота».
class _StyledFace extends StatelessWidget {
  final String code;
  final double width;
  final bool neon;

  const _StyledFace({required this.code, required this.width, required this.neon});

  @override
  Widget build(BuildContext context) {
    PlayingCard card = PlayingCard.fromCode(code);
    bool red = card.suit == 1 || card.suit == 2;
    Color color = neon ? neonSuitColors[card.suit] : (red ? const Color(0xFFE0425A) : const Color(0xFFF2CF7A));
    List<Shadow> glow = neon
        ? [Shadow(color: color, blurRadius: width * 0.12), Shadow(color: color.withAlpha(160), blurRadius: width * 0.3)]
        : [const Shadow(color: Color(0xAA000000), blurRadius: 2, offset: Offset(0, 1))];
    bool face = card.rank >= 11 && card.rank <= 13; // J, Q, K
    bool small = width < 34;
    return Container(
      decoration: BoxDecoration(
        gradient: neon
            ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1A0F3A), Color(0xFF07041A)])
            : const RadialGradient(colors: [Color(0xFF2A2116), Color(0xFF0B0907)], radius: 0.9),
      ),
      child: CustomPaint(
        painter: _StyledFacePainter(neon: neon, color: color),
        child: small
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(rankLabels[card.rank], style: TextStyle(color: color, fontSize: width * 0.44, fontWeight: FontWeight.w800, height: 1, shadows: glow)),
                  Text(suitSymbols[card.suit], style: TextStyle(color: color, fontSize: width * 0.42, height: 1.05, shadows: glow)),
                ],
              )
            : Stack(
                children: [
                  Positioned(
                    left: width * 0.1,
                    top: width * 0.05,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          rankLabels[card.rank],
                          style: TextStyle(
                            color: color,
                            fontSize: width * 0.3,
                            fontWeight: neon ? FontWeight.w300 : FontWeight.w700,
                            fontFamily: neon ? null : 'PokerSerif',
                            height: 1.05,
                            shadows: glow,
                          ),
                        ),
                        Text(suitSymbols[card.suit], style: TextStyle(color: color, fontSize: width * 0.2, height: 1, shadows: glow)),
                      ],
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0.15, 0.35),
                    child: face
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                card.rank == 13 ? Icons.workspace_premium_rounded : (card.rank == 12 ? Icons.diamond_outlined : Icons.shield_outlined),
                                color: color,
                                size: width * 0.34,
                                shadows: glow,
                              ),
                              Text(suitSymbols[card.suit], style: TextStyle(color: color, fontSize: width * 0.34, height: 1, shadows: glow)),
                            ],
                          )
                        : Text(suitSymbols[card.suit], style: TextStyle(color: color, fontSize: width * 0.56, height: 1, shadows: glow)),
                  ),
                ],
              ),
      ),
    );
  }
}

class _StyledFacePainter extends CustomPainter {
  final bool neon;
  final Color color;

  _StyledFacePainter({required this.neon, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    double w = size.width;
    if (neon) {
      // Неоновая рамка внутри карты.
      RRect r = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.05, w * 0.05, w * 0.9, size.height - w * 0.1), Radius.circular(w * 0.07));
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.6, w * 0.02)
          ..color = color.withAlpha(150)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
      );
      // Сетка как на ретро-неоне внизу карты.
      Paint grid = Paint()
        ..color = color.withAlpha(40)
        ..strokeWidth = max(0.5, w * 0.008);
      for (int i = 1; i < 6; i++) {
        double y = size.height * (0.72 + i * 0.045);
        canvas.drawLine(Offset(w * 0.08, y), Offset(w * 0.92, y), grid);
      }
    } else {
      // Двойная золотая рамка с уголками.
      Paint gold = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.6, w * 0.018)
        ..color = const Color(0xFFE8C36A);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.05, w * 0.05, w * 0.9, size.height - w * 0.1), Radius.circular(w * 0.06)), gold);
      gold.strokeWidth = max(0.4, w * 0.008);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.09, w * 0.09, w * 0.82, size.height - w * 0.18), Radius.circular(w * 0.04)), gold);
      Paint dot = Paint()..color = const Color(0xFFE8C36A);
      for (Offset o in [Offset(w * 0.09, w * 0.09), Offset(w * 0.91, w * 0.09), Offset(w * 0.09, size.height - w * 0.09), Offset(w * 0.91, size.height - w * 0.09)]) {
        canvas.drawCircle(o, max(0.8, w * 0.025), dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StyledFacePainter oldDelegate) => oldDelegate.color != color || oldDelegate.neon != neon;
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
  final bool snowflake; // «Новый год»: снежинка посередине

  _BackPatternPainter(this.line, this.lattice, {this.snowflake = false});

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
    if (snowflake) {
      Paint flake = Paint()
        ..color = line
        ..strokeWidth = max(0.8, size.width * 0.04)
        ..strokeCap = StrokeCap.round;
      paintSnowflake(canvas, size.center(Offset.zero), size.width * 0.27, flake);
      // Маленькие снежинки по углам.
      Paint small = Paint()
        ..color = line.withAlpha(150)
        ..strokeWidth = max(0.5, size.width * 0.022)
        ..strokeCap = StrokeCap.round;
      double r = size.width * 0.07;
      for (Offset o in [Offset(inset * 2.1, inset * 2.1), Offset(size.width - inset * 2.1, size.height - inset * 2.1)]) {
        paintSnowflake(canvas, o, r, small);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BackPatternPainter oldDelegate) {
    return oldDelegate.line != line || oldDelegate.lattice != lattice || oldDelegate.snowflake != snowflake;
  }
}

// Рубашка карты.
class CardBack extends StatelessWidget {
  final double width;
  final String? skin;

  const CardBack({super.key, required this.width, this.skin});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    String deck = skin ?? DeckSkin.of(context);
    if (deck != 'classic' && deckNames.containsKey(deck)) {
      return Container(
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.1),
          border: Border.all(
            color: deck == 'neon' ? const Color(0xFFFF4DA6) : const Color(0xFFD8B25A),
            width: max(0.8, width * 0.02),
          ),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(width * 0.1),
          child: deck == 'foxmoon'
              ? Image.asset('assets/decks/foxmoon/back.webp', fit: BoxFit.cover, filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stack) => const ColoredBox(color: Color(0xFF0F3B2A)))
              : CustomPaint(painter: _SkinBackPainter(deck)),
        ),
      );
    }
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
        painter: _BackPatternPainter(d.cardBackLine, d.goldFrame, snowflake: d.festive),
      ),
    );
  }
}

class _SkinBackPainter extends CustomPainter {
  final String deck;

  _SkinBackPainter(this.deck);

  @override
  void paint(Canvas canvas, Size size) {
    double w = size.width;
    double h = size.height;
    Offset c = Offset(w / 2, h / 2);
    if (deck == 'neon') {
      canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1A0F3A), Color(0xFF07041A)]).createShader(Offset.zero & size));
      // Солнце ретро-неона и сетка.
      Paint sun = Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFD86B), Color(0xFFFF4DA6)])
            .createShader(Rect.fromCircle(center: c.translate(0, -h * 0.05), radius: w * 0.3));
      canvas.drawCircle(c.translate(0, -h * 0.05), w * 0.3, sun);
      Paint cut = Paint()..color = const Color(0xFF120A2A);
      for (int i = 0; i < 4; i++) {
        canvas.drawRect(Rect.fromLTWH(0, c.dy - h * 0.02 + i * w * 0.07, w, w * 0.025 + i * w * 0.008), cut);
      }
      Paint grid = Paint()
        ..color = const Color(0xAA4DE8FF)
        ..strokeWidth = max(0.5, w * 0.012);
      double horizon = h * 0.66;
      for (int i = 0; i < 6; i++) {
        double y = horizon + (h - horizon) * (i / 5) * (i / 5);
        canvas.drawLine(Offset(0, y), Offset(w, y), grid);
      }
      for (int i = -4; i <= 4; i++) {
        canvas.drawLine(Offset(w / 2 + i * w * 0.06, horizon), Offset(w / 2 + i * w * 0.3, h), grid);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, w * 0.06, w * 0.88, h - w * 0.12), Radius.circular(w * 0.06)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.6, w * 0.02)
          ..color = const Color(0xFFFF4DA6)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.015),
      );
    } else {
      // «Имперское золото»: бордовый бархат, золотая решётка и герб.
      canvas.drawRect(Offset.zero & size, Paint()..shader = const RadialGradient(colors: [Color(0xFF7A1428), Color(0xFF3A0711)]).createShader(Offset.zero & size));
      Paint lattice = Paint()
        ..color = const Color(0x55E8C36A)
        ..strokeWidth = max(0.5, w * 0.01);
      double step = w / 6;
      for (double x = -h; x < w + h; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x + h, h), lattice);
        canvas.drawLine(Offset(x, h), Offset(x + h, 0), lattice);
      }
      Paint gold = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.6, w * 0.02)
        ..color = const Color(0xFFE8C36A);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, w * 0.06, w * 0.88, h - w * 0.12), Radius.circular(w * 0.05)), gold);
      canvas.drawCircle(c, w * 0.24, Paint()..color = const Color(0xFF3A0711));
      canvas.drawCircle(c, w * 0.24, gold);
      // Корона.
      double k = w * 0.13;
      Path crown = Path()
        ..moveTo(c.dx - k, c.dy + k * 0.5)
        ..lineTo(c.dx - k, c.dy - k * 0.4)
        ..lineTo(c.dx - k * 0.5, c.dy)
        ..lineTo(c.dx, c.dy - k * 0.7)
        ..lineTo(c.dx + k * 0.5, c.dy)
        ..lineTo(c.dx + k, c.dy - k * 0.4)
        ..lineTo(c.dx + k, c.dy + k * 0.5)
        ..close();
      canvas.drawPath(crown, Paint()..color = const Color(0xFFE8C36A));
    }
  }

  @override
  bool shouldRepaint(covariant _SkinBackPainter oldDelegate) => oldDelegate.deck != deck;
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
