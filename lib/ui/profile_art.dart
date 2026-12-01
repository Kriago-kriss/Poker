import 'dart:math';

import 'package:flutter/material.dart';

import 'design.dart';

// Всё, что рисует профиль игрока: звания, аватарки, рамки и смайлики.
// Картинок нет - всё нарисовано кодом, поэтому ничего не грузится из интернета.

// ------------------------------------------------------------ звания

// 20 армейских званий в каждом ранге.
const List<String> rankTitles = [
  'Рядовой',
  'Ефрейтор',
  'Младший сержант',
  'Сержант',
  'Старший сержант',
  'Старшина',
  'Прапорщик',
  'Старший прапорщик',
  'Младший лейтенант',
  'Лейтенант',
  'Старший лейтенант',
  'Капитан',
  'Майор',
  'Подполковник',
  'Полковник',
  'Генерал-майор',
  'Генерал-лейтенант',
  'Генерал-полковник',
  'Генерал армии',
  'Маршал',
];

class RankStyle {
  final String name; // «Серебряный»
  final Color light;
  final Color dark;
  final Color detail; // звёзды и полоски на погоне

  const RankStyle(this.name, this.light, this.dark, this.detail);
}

// 10 рангов: от серебряного до чёрного.
const List<RankStyle> rankStyles = [
  RankStyle('Серебряный', Color(0xFFE6EBF2), Color(0xFF8C97A8), Color(0xFF26303D)),
  RankStyle('Золотой', Color(0xFFFFE49A), Color(0xFFC08A26), Color(0xFF4A2F05)),
  RankStyle('Изумрудный', Color(0xFF7DF0B4), Color(0xFF14804C), Color(0xFFFFFFFF)),
  RankStyle('Сапфировый', Color(0xFF8DBBFF), Color(0xFF2149B0), Color(0xFFFFFFFF)),
  RankStyle('Рубиновый', Color(0xFFFF8A96), Color(0xFF9E1428), Color(0xFFFFFFFF)),
  RankStyle('Аметистовый', Color(0xFFD7B8FF), Color(0xFF6630BF), Color(0xFFFFFFFF)),
  RankStyle('Бирюзовый', Color(0xFF8FF3EC), Color(0xFF138A86), Color(0xFFFFFFFF)),
  RankStyle('Огненный', Color(0xFFFFC46B), Color(0xFFD9380F), Color(0xFFFFFFFF)),
  RankStyle('Алмазный', Color(0xFFE3FBFF), Color(0xFF52B4D6), Color(0xFF123447)),
  RankStyle('Чёрный', Color(0xFF55555F), Color(0xFF0A0A0E), Color(0xFFF2C45A)),
];

const int levelsPerRank = 20;
const int maxLevel = 200;
const int maxLevelChips = 10000000;

int rankOfLevel(int level) {
  return ((level - 1) ~/ levelsPerRank).clamp(0, rankStyles.length - 1);
}

int stepOfLevel(int level) {
  return ((level - 1) % levelsPerRank).clamp(0, levelsPerRank - 1);
}

String rankTitle(int level) {
  return rankTitles[stepOfLevel(level)];
}

String rankFullTitle(int level) {
  return '${rankTitles[stepOfLevel(level)]} · ${rankStyles[rankOfLevel(level)].name} ранг';
}

int _roundNice(double value) {
  if (value < 1000) {
    return (value / 10).round() * 10;
  }
  if (value < 100000) {
    return (value / 100).round() * 100;
  }
  return (value / 1000).round() * 1000;
}

// Сколько чистого выигрыша нужно для уровня (как на сервере, backend/accounts.js).
int levelThreshold(int level) {
  if (level <= 1) {
    return 0;
  }
  if (level >= maxLevel) {
    return maxLevelChips;
  }
  double t = (level - 1) / (maxLevel - 1);
  return _roundNice(maxLevelChips * t * t);
}

// ------------------------------------------------------------ погон со званием

class RankBadge extends StatelessWidget {
  final int level;
  final double size; // ширина; высота в 1,25 раза больше

  const RankBadge({super.key, required this.level, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 1.25,
      child: CustomPaint(
        painter: _RankBadgePainter(rankOfLevel(level), stepOfLevel(level)),
      ),
    );
  }
}

class _RankBadgePainter extends CustomPainter {
  final int rank;
  final int step;

  _RankBadgePainter(this.rank, this.step);

  Path _star(Offset c, double r) {
    Path path = Path();
    for (int i = 0; i < 10; i++) {
      double radius = i.isEven ? r : r * 0.42;
      double angle = -pi / 2 + i * pi / 5;
      Offset p = c + Offset(cos(angle) * radius, sin(angle) * radius);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    RankStyle style = rankStyles[rank];
    double w = size.width;
    double h = size.height;
    // Форма погона: прямые бока, скруглённый верх, острый низ.
    Path shape = Path()
      ..moveTo(w * 0.12, h * 0.16)
      ..quadraticBezierTo(w * 0.12, h * 0.02, w * 0.5, h * 0.02)
      ..quadraticBezierTo(w * 0.88, h * 0.02, w * 0.88, h * 0.16)
      ..lineTo(w * 0.88, h * 0.74)
      ..lineTo(w * 0.5, h * 0.98)
      ..lineTo(w * 0.12, h * 0.74)
      ..close();
    Paint fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [style.light, style.dark],
      ).createShader(Offset.zero & size);
    canvas.drawShadow(shape, const Color(0xFF000000), 1.5, false);
    canvas.drawPath(shape, fill);
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.8, w * 0.045)
        ..color = Color.lerp(style.dark, const Color(0xFF000000), 0.35)!,
    );

    Paint detail = Paint()..color = style.detail;
    Paint line = Paint()
      ..color = style.detail
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, w * 0.075)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    double cx = w * 0.5;

    void chevrons(int count, double top) {
      for (int i = 0; i < count; i++) {
        double y = top + i * h * 0.13;
        Path p = Path()
          ..moveTo(w * 0.28, y + h * 0.08)
          ..lineTo(cx, y)
          ..lineTo(w * 0.72, y + h * 0.08);
        canvas.drawPath(p, line);
      }
    }

    void stripes(int count) {
      Paint bar = Paint()..color = style.detail.withAlpha(150);
      if (count == 1) {
        canvas.drawRect(Rect.fromLTWH(cx - w * 0.04, h * 0.08, w * 0.08, h * 0.7), bar);
      } else {
        canvas.drawRect(Rect.fromLTWH(w * 0.3, h * 0.08, w * 0.07, h * 0.66), bar);
        canvas.drawRect(Rect.fromLTWH(w * 0.63, h * 0.08, w * 0.07, h * 0.66), bar);
      }
    }

    void stars(List<Offset> centers, double r) {
      for (Offset c in centers) {
        canvas.drawPath(_star(Offset(c.dx * w, c.dy * h), r * w), detail);
      }
    }

    switch (step) {
      case 0: // Рядовой
        canvas.drawCircle(Offset(cx, h * 0.42), w * 0.07, detail);
      case 1:
        chevrons(1, h * 0.3);
      case 2:
        chevrons(2, h * 0.24);
      case 3:
        chevrons(3, h * 0.18);
      case 4:
        chevrons(3, h * 0.14);
        canvas.drawLine(Offset(w * 0.28, h * 0.66), Offset(w * 0.72, h * 0.66), line);
      case 5: // Старшина - широкая полоса
        canvas.drawRect(Rect.fromLTWH(cx - w * 0.11, h * 0.1, w * 0.22, h * 0.62), detail);
      case 6:
        stars([const Offset(0.5, 0.34), const Offset(0.5, 0.56)], 0.11);
      case 7:
        stars([const Offset(0.5, 0.26), const Offset(0.5, 0.45), const Offset(0.5, 0.64)], 0.1);
      case 8:
        stripes(1);
        stars([const Offset(0.5, 0.5)], 0.12);
      case 9:
        stripes(1);
        stars([const Offset(0.3, 0.52), const Offset(0.7, 0.52)], 0.11);
      case 10:
        stripes(1);
        stars([const Offset(0.3, 0.56), const Offset(0.7, 0.56), const Offset(0.5, 0.33)], 0.11);
      case 11:
        stripes(1);
        stars([const Offset(0.3, 0.6), const Offset(0.7, 0.6), const Offset(0.5, 0.42), const Offset(0.5, 0.22)], 0.1);
      case 12:
        stripes(2);
        stars([const Offset(0.5, 0.42)], 0.2);
      case 13:
        stripes(2);
        stars([const Offset(0.5, 0.28), const Offset(0.5, 0.58)], 0.16);
      case 14:
        stripes(2);
        stars([const Offset(0.5, 0.2), const Offset(0.5, 0.42), const Offset(0.5, 0.64)], 0.14);
      case 15: // генералы: зигзаг и большие звёзды
      case 16:
      case 17:
      case 18:
        Paint zig = Paint()
          ..color = style.detail.withAlpha(90)
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.8, w * 0.03);
        Path z = Path()..moveTo(w * 0.2, h * 0.12);
        for (int i = 1; i <= 8; i++) {
          z.lineTo(i.isOdd ? w * 0.8 : w * 0.2, h * 0.12 + i * h * 0.075);
        }
        canvas.drawPath(z, zig);
        int count = step - 14;
        List<List<Offset>> layouts = [
          [const Offset(0.5, 0.42)],
          [const Offset(0.5, 0.28), const Offset(0.5, 0.58)],
          [const Offset(0.5, 0.2), const Offset(0.5, 0.42), const Offset(0.5, 0.64)],
          [const Offset(0.5, 0.18), const Offset(0.5, 0.36), const Offset(0.5, 0.54), const Offset(0.5, 0.72)],
        ];
        stars(layouts[count - 1], count >= 3 ? 0.14 : 0.18);
      default: // Маршал: большая звезда в венке
        stars([const Offset(0.5, 0.4)], 0.27);
        Paint wreath = Paint()
          ..color = style.detail
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.0, w * 0.05);
        Rect arc = Rect.fromCircle(center: Offset(cx, h * 0.42), radius: w * 0.33);
        canvas.drawArc(arc, pi * 0.55, pi * 0.8, false, wreath);
        canvas.drawArc(arc, pi * 0.45, -pi * 0.8, false, wreath);
    }
  }

  @override
  bool shouldRepaint(covariant _RankBadgePainter oldDelegate) {
    return oldDelegate.rank != rank || oldDelegate.step != step;
  }
}

// ------------------------------------------------------------ аватарки

// Встроенные аватарки: значок на цветном фоне.
const List<IconData> avatarIcons = [
  Icons.face,
  Icons.pets,
  Icons.rocket_launch,
  Icons.sports_esports,
  Icons.local_fire_department,
  Icons.bolt,
  Icons.star,
  Icons.diamond,
  Icons.casino,
  Icons.emoji_events,
  Icons.psychology,
  Icons.anchor,
  Icons.music_note,
  Icons.sports_soccer,
  Icons.spa,
  Icons.ac_unit,
  Icons.wb_sunny,
  Icons.nightlight_round,
  Icons.park,
  Icons.cruelty_free,
  Icons.directions_car,
  Icons.sailing,
  Icons.headphones,
  Icons.coffee,
];

const List<List<Color>> avatarGradients = [
  [Color(0xFFB7A6FF), Color(0xFF6D4CE0)],
  [Color(0xFFFFC7A1), Color(0xFFE5733B)],
  [Color(0xFF9FD8FF), Color(0xFF2E7BE0)],
  [Color(0xFFD9F99D), Color(0xFF5FA82A)],
  [Color(0xFFFFB3A1), Color(0xFFE0402B)],
  [Color(0xFFFFE680), Color(0xFFE0A21B)],
  [Color(0xFFFFF0A0), Color(0xFFD9A400)],
  [Color(0xFFA6F4FF), Color(0xFF1B9EC2)],
  [Color(0xFFFF9EC1), Color(0xFFC22B68)],
  [Color(0xFFFFD98A), Color(0xFFBD7A10)],
  [Color(0xFFE2B6FF), Color(0xFF8E3FD1)],
  [Color(0xFF9EC6FF), Color(0xFF274F9E)],
  [Color(0xFFFFB0E1), Color(0xFFB4318A)],
  [Color(0xFFB8F5C8), Color(0xFF2A9A55)],
  [Color(0xFFC8F7D9), Color(0xFF3FAF7A)],
  [Color(0xFFD6F1FF), Color(0xFF5AA6D6)],
  [Color(0xFFFFE3A0), Color(0xFFF08A1C)],
  [Color(0xFFB9B4FF), Color(0xFF3A2F96)],
  [Color(0xFFBDF0A8), Color(0xFF3B8A2E)],
  [Color(0xFFFFD1E0), Color(0xFFD46A8C)],
  [Color(0xFFFFB8A8), Color(0xFFB8322A)],
  [Color(0xFFA8E6FF), Color(0xFF16739C)],
  [Color(0xFFD1C4FF), Color(0xFF4B3AA8)],
  [Color(0xFFE6C9A8), Color(0xFF8A5A2E)],
];

// Аватарка с рамкой. spec: ссылка на фото, 'icon:N' или '' (тогда первая буква имени).
class AvatarView extends StatelessWidget {
  final String spec;
  final String name;
  final double size;
  final String frame;
  final bool dimmed;

  const AvatarView({
    super.key,
    required this.spec,
    required this.name,
    required this.size,
    this.frame = 'none',
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    double ring = frame == 'none' ? size * 0.05 : size * 0.09;
    double inner = size - ring * 2;
    Widget face;
    if (spec.startsWith('icon:')) {
      int index = (int.tryParse(spec.substring(5)) ?? 0) % avatarIcons.length;
      List<Color> g = avatarGradients[index];
      face = Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g),
        ),
        child: Icon(avatarIcons[index], size: inner * 0.56, color: const Color(0xF2FFFFFF)),
      );
    } else {
      String letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
      Color bg = d.avatarColors[name.hashCode.abs() % d.avatarColors.length];
      Widget initial = Container(
        color: bg,
        alignment: Alignment.center,
        child: Text(
          letter,
          style: TextStyle(color: d.avatarText, fontSize: inner * 0.42, fontWeight: FontWeight.w800),
        ),
      );
      face = ClipOval(
        child: spec.isEmpty
            ? initial
            : Image.network(
                spec.startsWith('http') ? spec : Uri.base.resolve(spec).toString(),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => initial,
              ),
      );
    }
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Positioned(left: ring, top: ring, width: inner, height: inner, child: face),
            Positioned.fill(child: CustomPaint(painter: FramePainter(frame, ring, d.avatarRing))),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ рамки

class FrameInfo {
  final String id;
  final String title;
  final int minLevel;

  const FrameInfo(this.id, this.title, this.minLevel);
}

final List<FrameInfo> allFrames = [
  const FrameInfo('none', 'Без рамки', 1),
  const FrameInfo('gold', 'Золото', 1),
  const FrameInfo('silver', 'Серебро', 1),
  const FrameInfo('neon', 'Неон', 1),
  const FrameInfo('ocean', 'Океан', 1),
  const FrameInfo('rose', 'Роза', 1),
  for (int r = 0; r < rankStyles.length; r++) FrameInfo('rank$r', '${rankStyles[r].name} ранг', r * levelsPerRank + 1),
];

class FramePainter extends CustomPainter {
  final String frame;
  final double width;
  final Color plain; // цвет тонкого кольца без рамки

  FramePainter(this.frame, this.width, this.plain);

  @override
  void paint(Canvas canvas, Size size) {
    Offset c = size.center(Offset.zero);
    double r = size.width / 2 - width / 2;
    Rect box = Rect.fromCircle(center: c, radius: r);
    Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;

    List<Color> sweep(List<Color> colors) => [...colors, colors.first];

    switch (frame) {
      case 'none':
        p.color = plain.withAlpha(140);
        p.strokeWidth = width * 0.6;
        canvas.drawCircle(c, r, p);
        return;
      case 'gold':
        p.shader = SweepGradient(colors: sweep(const [Color(0xFFFFE9A6), Color(0xFFC9932E), Color(0xFFFFF4C9), Color(0xFFA8741C)])).createShader(box);
      case 'silver':
        p.shader = SweepGradient(colors: sweep(const [Color(0xFFFFFFFF), Color(0xFF9AA4B2), Color(0xFFE8EDF3), Color(0xFF6E7887)])).createShader(box);
      case 'neon':
        Paint glow = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 1.6
          ..color = const Color(0x66D4F75A)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.8);
        canvas.drawCircle(c, r, glow);
        p.shader = SweepGradient(colors: sweep(const [Color(0xFFD4F75A), Color(0xFFA78BFA), Color(0xFF5EE6FF)])).createShader(box);
      case 'ocean':
        p.shader = SweepGradient(colors: sweep(const [Color(0xFF7FF0FF), Color(0xFF1E63D6), Color(0xFF39C6D9), Color(0xFF173E9E)])).createShader(box);
      case 'rose':
        p.shader = SweepGradient(colors: sweep(const [Color(0xFFFFB8D2), Color(0xFFD62E6A), Color(0xFFFFD6E4), Color(0xFF9E1D4A)])).createShader(box);
      default:
        int rank = int.tryParse(frame.replaceFirst('rank', '')) ?? 0;
        RankStyle s = rankStyles[rank.clamp(0, rankStyles.length - 1)];
        p.shader = SweepGradient(colors: sweep([s.light, s.dark, s.light, s.dark])).createShader(box);
        canvas.drawCircle(c, r, p);
        // Четыре ромба по сторонам - знак ранга.
        Paint gem = Paint()..color = s.detail == const Color(0xFFFFFFFF) ? s.light : s.detail;
        for (int i = 0; i < 4; i++) {
          double a = -pi / 2 + i * pi / 2;
          Offset g = c + Offset(cos(a) * r, sin(a) * r);
          double k = width * 0.75;
          Path diamond = Path()
            ..moveTo(g.dx, g.dy - k)
            ..lineTo(g.dx + k * 0.7, g.dy)
            ..lineTo(g.dx, g.dy + k)
            ..lineTo(g.dx - k * 0.7, g.dy)
            ..close();
          canvas.drawPath(diamond, gem);
          canvas.drawPath(
            diamond,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = max(0.6, width * 0.15)
              ..color = s.dark,
          );
        }
        return;
    }
    canvas.drawCircle(c, r, p);
  }

  @override
  bool shouldRepaint(covariant FramePainter oldDelegate) {
    return oldDelegate.frame != frame || oldDelegate.width != width || oldDelegate.plain != plain;
  }
}

// ------------------------------------------------------------ смайлики

const int smileyCount = 8;

class Smiley extends StatelessWidget {
  final int index;
  final double size;

  const Smiley({super.key, required this.index, this.size = 36});

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _SmileyPainter(index)));
  }
}

class _SmileyPainter extends CustomPainter {
  final int index;

  _SmileyPainter(this.index);

  @override
  void paint(Canvas canvas, Size size) {
    double s = size.width;
    Offset c = size.center(Offset.zero);
    double r = s * 0.46;
    bool angry = index == 6;
    Paint face = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.4),
        colors: angry
            ? const [Color(0xFFFFB199), Color(0xFFE8452C)]
            : const [Color(0xFFFFF0A3), Color(0xFFF5B91E)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, face);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03
        ..color = angry ? const Color(0xFF9E2414) : const Color(0xFFB8820C),
    );
    Color ink = const Color(0xFF3B2405);
    Paint fillInk = Paint()..color = ink;
    Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.055
      ..strokeCap = StrokeCap.round
      ..color = ink;
    Offset le = c + Offset(-s * 0.15, -s * 0.08);
    Offset re = c + Offset(s * 0.15, -s * 0.08);

    void smile(double depth, {bool open = false}) {
      Path mouth = Path()
        ..moveTo(c.dx - s * 0.2, c.dy + s * 0.08)
        ..quadraticBezierTo(c.dx, c.dy + s * 0.08 + depth, c.dx + s * 0.2, c.dy + s * 0.08);
      if (open) {
        mouth.close();
        canvas.drawPath(mouth, Paint()..color = const Color(0xFF7A1F12));
      }
      canvas.drawPath(mouth, stroke);
    }

    void closedEye(Offset e) {
      Path p = Path()
        ..moveTo(e.dx - s * 0.07, e.dy + s * 0.02)
        ..quadraticBezierTo(e.dx, e.dy - s * 0.07, e.dx + s * 0.07, e.dy + s * 0.02);
      canvas.drawPath(p, stroke);
    }

    void heart(Offset e) {
      double k = s * 0.085;
      Path p = Path()
        ..moveTo(e.dx, e.dy + k)
        ..cubicTo(e.dx - k * 1.6, e.dy - k * 0.2, e.dx - k * 0.6, e.dy - k * 1.3, e.dx, e.dy - k * 0.4)
        ..cubicTo(e.dx + k * 0.6, e.dy - k * 1.3, e.dx + k * 1.6, e.dy - k * 0.2, e.dx, e.dy + k);
      canvas.drawPath(p, Paint()..color = const Color(0xFFE53950));
    }

    switch (index) {
      case 0: // улыбка
        canvas.drawCircle(le, s * 0.045, fillInk);
        canvas.drawCircle(re, s * 0.045, fillInk);
        smile(s * 0.16);
      case 1: // смех
        closedEye(le);
        closedEye(re);
        smile(s * 0.26, open: true);
      case 2: // подмигивание
        canvas.drawCircle(le, s * 0.045, fillInk);
        closedEye(re);
        smile(s * 0.16);
      case 3: // в очках
        Paint glass = Paint()..color = const Color(0xFF15151A);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: le, width: s * 0.24, height: s * 0.15), Radius.circular(s * 0.05)), glass);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: re, width: s * 0.24, height: s * 0.15), Radius.circular(s * 0.05)), glass);
        canvas.drawLine(le, re, stroke..strokeWidth = s * 0.035);
        stroke.strokeWidth = s * 0.055;
        smile(s * 0.12);
      case 4: // удивление
        canvas.drawCircle(le, s * 0.05, fillInk);
        canvas.drawCircle(re, s * 0.05, fillInk);
        canvas.drawOval(Rect.fromCenter(center: c + Offset(0, s * 0.17), width: s * 0.15, height: s * 0.2), Paint()..color = const Color(0xFF7A1F12));
      case 5: // грусть со слезой
        canvas.drawCircle(le, s * 0.045, fillInk);
        canvas.drawCircle(re, s * 0.045, fillInk);
        Path mouth = Path()
          ..moveTo(c.dx - s * 0.17, c.dy + s * 0.24)
          ..quadraticBezierTo(c.dx, c.dy + s * 0.08, c.dx + s * 0.17, c.dy + s * 0.24);
        canvas.drawPath(mouth, stroke);
        Path tear = Path()
          ..moveTo(re.dx + s * 0.02, re.dy + s * 0.05)
          ..quadraticBezierTo(re.dx + s * 0.09, re.dy + s * 0.17, re.dx + s * 0.02, re.dy + s * 0.19)
          ..quadraticBezierTo(re.dx - s * 0.05, re.dy + s * 0.17, re.dx + s * 0.02, re.dy + s * 0.05);
        canvas.drawPath(tear, Paint()..color = const Color(0xFF4FB3FF));
      case 6: // злость
        canvas.drawCircle(le + Offset(0, s * 0.03), s * 0.045, fillInk);
        canvas.drawCircle(re + Offset(0, s * 0.03), s * 0.045, fillInk);
        canvas.drawLine(le + Offset(-s * 0.08, -s * 0.08), le + Offset(s * 0.07, -s * 0.02), stroke);
        canvas.drawLine(re + Offset(s * 0.08, -s * 0.08), re + Offset(-s * 0.07, -s * 0.02), stroke);
        Path mouth = Path()
          ..moveTo(c.dx - s * 0.15, c.dy + s * 0.24)
          ..quadraticBezierTo(c.dx, c.dy + s * 0.12, c.dx + s * 0.15, c.dy + s * 0.24);
        canvas.drawPath(mouth, stroke);
      default: // влюблённость
        heart(le);
        heart(re);
        smile(s * 0.16);
    }
  }

  @override
  bool shouldRepaint(covariant _SmileyPainter oldDelegate) {
    return oldDelegate.index != index;
  }
}

// ------------------------------------------------------------ числа

// 12 500 -> «12 500», 1 250 000 -> «1,25 млн».
String formatChips(int value) {
  if (value.abs() >= 1000000) {
    double m = value / 1000000;
    String text = m.toStringAsFixed(m.abs() >= 100 ? 0 : (m.abs() >= 10 ? 1 : 2));
    if (text.contains('.')) {
      text = text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    text = text.replaceAll('.', ',');
    return '$text млн';
  }
  String digits = value.abs().toString();
  String result = '';
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      result += ' ';
    }
    result += digits[i];
  }
  return value < 0 ? '−$result' : result;
}
