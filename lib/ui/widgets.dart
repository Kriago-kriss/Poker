import 'dart:math';

import 'package:flutter/material.dart';

import 'perf_flags.dart';
import 'design.dart';
import 'festive.dart';

// Общие элементы интерфейса, которые выглядят по-разному в каждом дизайне.

// Фон экрана. В «Классике» поверх рисуется тонкая золотая рамка.
class ScreenBackground extends StatelessWidget {
  final Widget child;

  const ScreenBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    if (d.festive) {
      // «Новый год»: тёмно-зелёный бархат, ёлочные ветки с шарами по углам (под содержимым),
      // редкий снег и золотая рамка.
      return Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.35),
            radius: 1.25,
            colors: [const Color(0xFF0B3826), d.background],
          ),
        ),
        child: Stack(
          children: [
            const Positioned(top: 4, left: 4, child: FestiveImage('corner_tl', width: 150)),
            const Positioned(top: 4, right: 4, child: FestiveImage('corner_tr', width: 134)),
            const Positioned(bottom: 4, left: 4, child: FestiveImage('bottom_l', width: 150)),
            const Positioned(bottom: 4, right: 4, child: FestiveImage('bottom_r', width: 148)),
            Positioned.fill(child: child),
            const Positioned.fill(child: Snowfall(count: 18)),
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xCCD4AF6A), width: 1.4),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (d.fullFelt) {
      // «Релиз»: сукно с лёгкой фактурой на весь экран.
      return Container(
        color: d.background,
        child: Stack(
          children: [
            // Фактура - готовая плитка-картинка: один рисунок вместо тысяч точек на каждом кадре.
            if (perfFlag('felt', 'tile') == 'tile')
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      image: AssetImage('assets/ui/felt_noise.png'),
                      repeat: ImageRepeat.repeat,
                      scale: 2,
                      filterQuality: FilterQuality.low,
                    ),
                    gradient: RadialGradient(radius: 1.0, colors: [Color(0x00000000), Color(0x26000000)]),
                  ),
                ),
              ),
            ),
            if (perfFlag('felt', 'tile') == 'noise')
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      image: AssetImage('assets/ui/felt_noise.png'),
                      repeat: ImageRepeat.repeat,
                      scale: 2,
                      filterQuality: FilterQuality.low,
                    ),
                  ),
                ),
              ),
            ),
            if (perfFlag('felt', 'tile') == 'grad')
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(radius: 1.0, colors: [Color(0x00000000), Color(0x26000000)]),
                  ),
                ),
              ),
            ),
            Positioned.fill(child: child),
          ],
        ),
      );
    }
    if (!d.goldFrame) {
      return Container(color: d.background, child: child);
    }
    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.4),
          radius: 1.2,
          colors: [const Color(0xFF16402A), d.background],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: child),
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0x88C9A15A), width: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Заголовок вкладки (Комнаты, Магазин, Банк, Колоды). В «Новом годе» - по центру,
// под ёлочными ветками, с золотым разделителем.
class TabTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const TabTitle({super.key, required this.title, required this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    if (!d.festive) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: TextStyle(color: d.text, fontSize: 30, fontWeight: FontWeight.w900))),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: d.textMuted, fontSize: 14)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 60),
        Text(title, textAlign: TextAlign.center, style: TextStyle(color: d.text, fontSize: 32, fontWeight: FontWeight.w600, shadows: festiveShadows)),
        const SizedBox(height: 6),
        const SpadeDivider(width: 200),
        const SizedBox(height: 8),
        Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 14)),
        if (trailing != null) ...[const SizedBox(height: 10), trailing!],
      ],
    );
  }
}

// Кнопка с любыми цветами. Остальные кнопки построены на ней.
// При нажатии кнопка чуть «утапливается».
class PokerButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final Gradient? gradient;
  final Color? borderColor;
  final IconData? icon;
  final double height;
  final double fontSize;

  const PokerButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.background,
    required this.foreground,
    this.gradient,
    this.borderColor,
    this.icon,
    this.height = 58,
    this.fontSize = 20,
  });

  @override
  State<PokerButton> createState() => _PokerButtonState();
}

class _PokerButtonState extends State<PokerButton> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    String label = widget.label;
    VoidCallback? onPressed = widget.onPressed;
    Color background = widget.background;
    Color foreground = widget.foreground;
    Gradient? gradient = widget.gradient;
    Color? borderColor = widget.borderColor;
    IconData? icon = widget.icon;
    double height = widget.height;
    double fontSize = widget.fontSize;
    BorderRadius radius = BorderRadius.circular(16);
    List<Widget> row = [];
    if (icon != null) {
      row.add(Icon(icon, color: foreground, size: fontSize + 4));
      if (label.isNotEmpty) {
        row.add(const SizedBox(width: 10));
      }
    }
    // Длинная надпись уменьшается, чтобы влезть в кнопку целиком.
    if (label.isNotEmpty) row.add(Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: foreground,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ));
    Border? border;
    if (borderColor != null) {
      border = Border.all(color: borderColor, width: 1.5);
    }
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: onPressed == null ? 0.45 : 1.0,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        scale: pressed ? 0.95 : 1.0,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            height: height,
            decoration: BoxDecoration(
              color: gradient == null ? background : null,
              gradient: gradient,
              borderRadius: radius,
              border: border,
            ),
            child: InkWell(
              borderRadius: radius,
              onTap: onPressed,
              onHighlightChanged: (bool value) {
                setState(() {
                  pressed = value;
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: Tween<double>(begin: 0.9, end: 1).animate(animation), child: child),
                  ),
                  child: Row(
                    key: ValueKey<String>(label),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: row,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Главная кнопка: салатовая в «Неоне», золотая в «Классике».
class AccentButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final double fontSize;

  const AccentButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 58,
    this.fontSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Gradient? gradient;
    if (d.goldFrame) {
      gradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [d.accentLight, d.accent],
      );
    }
    return PokerButton(
      label: label,
      onPressed: onPressed,
      background: d.accent,
      foreground: d.onAccent,
      gradient: gradient,
      icon: icon,
      height: height,
      fontSize: fontSize,
    );
  }
}

// Второстепенная кнопка: тёмная в «Неоне», с золотой рамкой в «Классике».
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final double fontSize;

  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 58,
    this.fontSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return PokerButton(
      label: label,
      onPressed: onPressed,
      background: d.goldFrame ? const Color(0x22000000) : d.surface,
      foreground: d.text,
      borderColor: d.goldFrame ? d.accent2 : d.surfaceBorder,
      icon: icon,
      height: height,
      fontSize: fontSize,
    );
  }
}

// Панель со скруглёнными углами.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    BoxDecoration decoration = BoxDecoration(
      // «Новый год»: плотный бархат, чтобы ветки за плашкой не просвечивали.
      color: d.festive ? d.surface.withAlpha(240) : (d.goldFrame ? const Color(0x55000000) : d.surface),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: d.surfaceBorder, width: 1),
    );
    return Container(padding: padding, decoration: decoration, child: child);
  }
}

// Линия с пикой посередине.
class SpadeDivider extends StatelessWidget {
  final double width;

  const SpadeDivider({super.key, this.width = double.infinity});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color color = d.goldFrame ? d.accent2 : d.accent2;
    String symbol = d.goldFrame ? '◆' : '♠';
    return SizedBox(
      width: width,
      child: Row(
        children: [
          Expanded(child: Container(height: 1.5, color: color)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(symbol, style: TextStyle(color: color, fontSize: 14)),
          ),
          Expanded(child: Container(height: 1.5, color: color)),
        ],
      ),
    );
  }
}

// Кружок с первой буквой имени игрока.
class PlayerAvatar extends StatelessWidget {
  final String name;
  final int colorIndex;
  final double size;
  final bool highlighted;
  final String imageUrl; // фото из Telegram (через наш сервер) или пусто

  const PlayerAvatar({
    super.key,
    required this.name,
    required this.colorIndex,
    this.size = 44,
    this.highlighted = false,
    this.imageUrl = '',
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color background = d.avatarColors[colorIndex % d.avatarColors.length];
    String letter = '?';
    if (name.isNotEmpty) {
      letter = name.substring(0, 1).toUpperCase();
    }
    Color ring = highlighted ? d.accent : d.avatarRing;
    double ringWidth = 0;
    if (highlighted) {
      ringWidth = 3;
    } else if (d.goldFrame) {
      ringWidth = 2;
    }
    Widget letterWidget = Center(
      child: Text(
        letter,
        style: TextStyle(
          color: d.avatarText,
          fontSize: size * 0.45,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: d.goldFrame
            ? RadialGradient(colors: [const Color(0xFF5A4128), background])
            : null,
        color: d.goldFrame ? null : background,
        border: ringWidth > 0 ? Border.all(color: ring, width: ringWidth) : null,
        boxShadow: const [
          BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: imageUrl.isEmpty ? letterWidget : photo(letterWidget),
    );
  }

  // Фото игрока; если не загрузилось - буква.
  Widget photo(Widget fallback) {
    return ClipOval(
      child: Image.network(
        Uri.base.resolve(imageUrl).toString(),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
          return fallback;
        },
      ),
    );
  }
}

// Цвет потемнее (для боковой стороны фишки).
Color darker(Color color, double amount) {
  return Color.lerp(color, const Color(0xFF000000), amount)!;
}

// Рисует одну фишку, видимую сбоку-сверху: верхний овал и толщина.
void paintChip(Canvas canvas, Offset origin, double w, Color main, Color stripe, bool spade) {
  double faceH = w * 0.42;
  double thick = w * 0.12;
  Rect face = Rect.fromLTWH(origin.dx, origin.dy, w, faceH);
  Rect bottom = face.shift(Offset(0, thick));
  Paint side = Paint()..color = darker(main, 0.35);
  canvas.drawOval(bottom, side);
  canvas.drawRect(Rect.fromLTWH(origin.dx, origin.dy + faceH / 2, w, thick), side);

  // Полоски на боку фишки.
  Paint stripePaint = Paint()..color = darker(stripe, 0.15);
  List<double> positions = [0.12, 0.38, 0.62, 0.88];
  for (double fx in positions) {
    double x = origin.dx + w * fx;
    double u = (fx - 0.5) * 2;
    double curve = (faceH / 2) * sqrt(max(0.0, 1 - u * u));
    double top = origin.dy + faceH / 2 + curve;
    canvas.drawRect(Rect.fromLTWH(x - w * 0.04, top, w * 0.08, thick), stripePaint);
  }

  // Верх фишки.
  canvas.drawOval(face, Paint()..color = main);
  Rect ring = Rect.fromCenter(center: face.center, width: w * 0.84, height: faceH * 0.84);
  Paint ringPaint = Paint()
    ..color = stripe
    ..style = PaintingStyle.stroke
    ..strokeWidth = faceH * 0.13;
  for (int i = 0; i < 8; i++) {
    double angle = i * pi / 4;
    canvas.drawArc(ring, angle - 0.17, 0.34, false, ringPaint);
  }
  Rect inner = Rect.fromCenter(center: face.center, width: w * 0.56, height: faceH * 0.56);
  canvas.drawOval(inner, Paint()..color = main);
  canvas.drawOval(
    inner,
    Paint()
      ..color = stripe
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, faceH * 0.04),
  );
  if (spade) {
    TextPainter painter = TextPainter(
      text: TextSpan(text: '♠', style: TextStyle(color: stripe, fontSize: w * 0.3, fontFamily: 'PokerSymbols')),
      textDirection: TextDirection.ltr,
    );
    painter.layout();
    canvas.save();
    canvas.translate(face.center.dx, face.center.dy);
    canvas.scale(1, 0.5);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }
}

class _ChipStackPainter extends CustomPainter {
  final List<Color> mains;
  final List<Color> stripes;
  final bool spadeOnTop;

  _ChipStackPainter(this.mains, this.stripes, this.spadeOnTop);

  @override
  void paint(Canvas canvas, Size size) {
    double w = size.width;
    double faceH = w * 0.42;
    double thick = w * 0.12;
    int count = mains.length;
    for (int i = 0; i < count; i++) {
      // Снизу вверх.
      double y = size.height - faceH - thick - i * thick * 1.15;
      paintChip(canvas, Offset(0, y), w, mains[i], stripes[i], spadeOnTop && i == count - 1);
    }
  }

  @override
  bool shouldRepaint(covariant _ChipStackPainter oldDelegate) {
    return true;
  }
}

// Стопка фишек. Большая одиночная фишка - это стопка из одной.
class ChipStack extends StatelessWidget {
  final double width;
  final int count;
  final bool spade;
  final int colorShift;

  const ChipStack({
    super.key,
    required this.width,
    this.count = 3,
    this.spade = false,
    this.colorShift = 0,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Color> mains = [];
    List<Color> stripes = [];
    for (int i = 0; i < count; i++) {
      if (d.goldFrame) {
        Color main = d.chipColors[(i + colorShift) % d.chipColors.length];
        mains.add(main);
        stripes.add(main == d.chipColors[2] ? const Color(0xFF7A5A2A) : const Color(0xFFF1E6CC));
      } else {
        mains.add(d.chipColors[0]);
        stripes.add(d.chipColors[1]);
      }
    }
    double height = width * 0.42 + width * 0.12 + (count - 1) * width * 0.12 * 1.15;
    return CustomPaint(
      size: Size(width, height),
      painter: _ChipStackPainter(mains, stripes, spade),
    );
  }
}

