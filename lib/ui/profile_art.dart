import 'dart:math';

import 'package:flutter/material.dart';

import '../net/account.dart';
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
  final FrameItem? customFrame; // ещё не сохранённая рамка (предпросмотр в админке)

  const AvatarView({
    super.key,
    required this.spec,
    required this.name,
    required this.size,
    this.frame = 'none',
    this.dimmed = false,
    this.customFrame,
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
    FrameItem? custom = customFrame ?? (frame.startsWith('f_') ? currentCatalog.value.frame(frame) : null);
    bool imageFrame = custom != null && custom.image.isNotEmpty;
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(left: ring, top: ring, width: inner, height: inner, child: face),
            if (!imageFrame) Positioned.fill(child: CustomPaint(painter: FramePainter(customFrame != null ? 'f_preview' : frame, ring, d.avatarRing, custom: customFrame))),
            // Рамка-картинка администратора: чуть больше аватарки.
            if (imageFrame)
              Positioned(
                left: -size * 0.08,
                top: -size * 0.08,
                width: size * 1.16,
                height: size * 1.16,
                child: IgnorePointer(
                  child: Image.network(
                    Uri.base.resolve(custom.image).toString(),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => CustomPaint(painter: FramePainter('none', ring, d.avatarRing)),
                  ),
                ),
              ),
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
  final bool grant; // особая рамка: только по промокоду или от администратора

  const FrameInfo(this.id, this.title, this.minLevel, {this.grant = false});
}

// Особые рамки (их выдаёт администратор).
const List<FrameInfo> grantFrames = [
  FrameInfo('newyear', 'Новый год', 1, grant: true),
  FrameInfo('halloween', 'Хэллоуин', 1, grant: true),
  FrameInfo('valentine', 'Валентинка', 1, grant: true),
  FrameInfo('cosmos', 'Космос', 1, grant: true),
  FrameInfo('spring', 'Весна', 1, grant: true),
  FrameInfo('gold', 'Золото', 1, grant: true),
  FrameInfo('silver', 'Серебро', 1, grant: true),
  FrameInfo('neon', 'Неон', 1, grant: true),
  FrameInfo('ocean', 'Океан', 1, grant: true),
  FrameInfo('rose', 'Роза', 1, grant: true),
];

final List<FrameInfo> allFrames = [
  const FrameInfo('none', 'Без рамки', 1),
  for (int r = 0; r < rankStyles.length; r++) FrameInfo('rank$r', '${rankStyles[r].name} ранг', r * levelsPerRank + 1),
  ...grantFrames,
];

String frameTitle(String id) {
  for (FrameInfo f in allFrames) {
    if (f.id == id) {
      return f.title;
    }
  }
  FrameItem? custom = currentCatalog.value.frame(id);
  return custom != null ? custom.name : id;
}

// Особые приписки (только от администратора).
const Map<String, String> specialTitles = {
  'vash': 'Ващ-Ващ',
  'dron': 'Дрон',
  'vocal': 'Куратор Вокала',
  'stasyan': 'Это Стасян',
  'alko': 'Алкоголик',
  'random': 'Рандомный тип',
  'dem': 'Тот самый дем',
  'temtem': 'Тём-Тём',
  'normal': 'Нооормааальнооо',
  'buhnem': 'Чё бухнем',
};

// Приписка под именем: маленькая надпись в рамке.
// Цвета приписок (их выбирает администратор).
const Map<String, List<Color>> titleColors = {
  'gold': [Color(0xFFFFD86B), Color(0xFFFF8A3D)],
  'blue': [Color(0xFF9BE7FF), Color(0xFF7C8CFF)],
  'pink': [Color(0xFFFFB3D9), Color(0xFFFF4D8D)],
  'green': [Color(0xFFB8F28C), Color(0xFF2FBF71)],
  'purple': [Color(0xFFD7B8FF), Color(0xFF8C5BFF)],
  'red': [Color(0xFFFF9A8A), Color(0xFFE53935)],
  'silver': [Color(0xFFFFFFFF), Color(0xFF9AA4B2)],
  'fire': [Color(0xFFFFE066), Color(0xFFFF3D00)],
};

const Map<String, String> titleColorNames = {
  'gold': 'Золото', 'blue': 'Лёд', 'pink': 'Розовый', 'green': 'Изумруд',
  'purple': 'Аметист', 'red': 'Рубин', 'silver': 'Серебро', 'fire': 'Огонь',
};

Color titleTextColor(String color) => (titleColors[color] ?? titleColors['blue']!).first;

class TitleChip extends StatelessWidget {
  final String text;
  final double fontSize;
  final bool special;
  final String color; // gold, blue, pink... ('' - по special)

  const TitleChip({super.key, required this.text, this.fontSize = 12, this.special = false, this.color = ''});

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    List<Color> colors = titleColors[color] ?? (special ? titleColors['gold']! : titleColors['blue']!);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fontSize * 0.6, vertical: fontSize * 0.12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(fontSize),
        gradient: LinearGradient(colors: [colors[0].withAlpha(50), colors[1].withAlpha(50)]),
        border: Border.all(color: colors[0].withAlpha(170), width: 1),
      ),
      child: ShaderMask(
        shaderCallback: (Rect bounds) => LinearGradient(colors: colors).createShader(bounds),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.w800, height: 1.2),
        ),
      ),
    );
  }
}

bool isSpecialTitleText(String text) => specialTitles.containsValue(text);

// Все особые рамки: встроенные и созданные администратором.
List<FrameInfo> allGrantFrames() {
  return [
    ...grantFrames,
    for (FrameItem f in currentCatalog.value.frames) FrameInfo(f.id, f.name, 1, grant: true),
  ];
}

class FramePainter extends CustomPainter {
  final String frame;
  final double width;
  final Color plain; // цвет тонкого кольца без рамки
  final FrameItem? custom;

  FramePainter(this.frame, this.width, this.plain, {this.custom});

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
      case 'newyear':
        _paintNewYear(canvas, c, r, box);
        return;
      case 'halloween':
        _paintHalloween(canvas, c, r, box);
        return;
      case 'valentine':
        _paintValentine(canvas, c, r, box);
        return;
      case 'cosmos':
        _paintCosmos(canvas, c, r, box);
        return;
      case 'spring':
        _paintSpring(canvas, c, r, box);
        return;
      default:
        if (frame.startsWith('f_')) {
          _paintCustom(canvas, c, r, box);
          return;
        }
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

  // Рамка, которую придумал администратор: цвета, свечение и значки по кругу.
  void _paintCustom(Canvas canvas, Offset c, double r, Rect box) {
    FrameItem? f = custom ?? currentCatalog.value.frame(frame);
    if (f == null) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 0.6
          ..color = plain.withAlpha(140),
      );
      return;
    }
    List<Color> colors = [for (String h in f.colors) parseHexColor(h)];
    if (colors.isEmpty) {
      colors = const [Color(0xFFFFD86B), Color(0xFFB8860B)];
    }
    if (colors.length == 1) {
      colors = [colors.first, Color.lerp(colors.first, const Color(0xFF000000), 0.35)!];
    }
    if (f.glow) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 1.6
          ..color = colors.first.withAlpha(110)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.8),
      );
    }
    canvas.drawCircle(c, r, _ring(box, colors, k: 1.05));
    if (f.emoji.isNotEmpty && f.count > 0) {
      for (int i = 0; i < f.count; i++) {
        double a = -pi / 2 + i * 2 * pi / f.count;
        Offset g = _at(c, r, a);
        TextPainter tp = TextPainter(
          text: TextSpan(text: f.emoji, style: TextStyle(fontSize: width * 1.25, height: 1)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, g - Offset(tp.width / 2, tp.height / 2));
      }
    }
  }

  Paint _ring(Rect box, List<Color> colors, {double k = 1}) {
    return Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * k
      ..shader = SweepGradient(colors: [...colors, colors.first]).createShader(box);
  }

  Offset _at(Offset c, double r, double angle) => c + Offset(cos(angle) * r, sin(angle) * r);

  // Новый год: ёлочное кольцо, снежинки и шарики.
  void _paintNewYear(Canvas canvas, Offset c, double r, Rect box) {
    canvas.drawCircle(c, r, _ring(box, const [Color(0xFF1F7A3A), Color(0xFF0F5A2A), Color(0xFF2E9B4F), Color(0xFF0F5A2A)], k: 1.15));
    // Гирлянда - тонкая золотая волна поверх.
    Path garland = Path();
    for (int i = 0; i <= 72; i++) {
      double a = i / 72 * 2 * pi;
      double rr = r + sin(a * 8) * width * 0.25;
      Offset pt = _at(c, rr, a);
      if (i == 0) {
        garland.moveTo(pt.dx, pt.dy);
      } else {
        garland.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      garland,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.8, width * 0.16)
        ..color = const Color(0xFFFFD86B),
    );
    const List<Color> balls = [Color(0xFFE53935), Color(0xFFFFD54F), Color(0xFF42A5F5), Color(0xFFE53935)];
    for (int i = 0; i < 8; i++) {
      double a = -pi / 2 + i * pi / 4;
      Offset g = _at(c, r, a);
      if (i.isEven) {
        // Снежинка.
        Paint snow = Paint()
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = max(0.7, width * 0.14)
          ..strokeCap = StrokeCap.round;
        double k = width * 0.62;
        for (int j = 0; j < 3; j++) {
          double b = j * pi / 3;
          canvas.drawLine(g + Offset(cos(b) * k, sin(b) * k), g - Offset(cos(b) * k, sin(b) * k), snow);
        }
      } else {
        Color col = balls[(i ~/ 2) % balls.length];
        canvas.drawCircle(
          g,
          width * 0.48,
          Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.4), colors: [Colors.white, col]).createShader(Rect.fromCircle(center: g, radius: width * 0.48)),
        );
      }
    }
  }

  // Хэллоуин: оранжево-фиолетовое кольцо и тыквы.
  void _paintHalloween(Canvas canvas, Offset c, double r, Rect box) {
    Paint glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 1.5
      ..color = const Color(0x55FF7A1A)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.7);
    canvas.drawCircle(c, r, glow);
    canvas.drawCircle(c, r, _ring(box, const [Color(0xFFFF8A1F), Color(0xFF3A1252), Color(0xFFFFB347), Color(0xFF1C0A2B)], k: 1.1));
    for (int i = 0; i < 3; i++) {
      double a = -pi / 2 + i * 2 * pi / 3 + pi / 3;
      Offset g = _at(c, r, a);
      double k = width * 0.62;
      Rect body = Rect.fromCenter(center: g, width: k * 2.2, height: k * 1.7);
      canvas.drawOval(body, Paint()..color = const Color(0xFFFF7A1A));
      Paint rib = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.5, width * 0.08)
        ..color = const Color(0xFFB34700);
      canvas.drawOval(Rect.fromCenter(center: g, width: k * 1.0, height: k * 1.7), rib);
      canvas.drawLine(g + Offset(0, -k * 0.85), g + Offset(k * 0.2, -k * 1.25), Paint()
        ..strokeWidth = max(0.8, width * 0.16)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF3E8E2F));
      // Глаза-треугольники.
      Paint eye = Paint()..color = const Color(0xFF2A0F00);
      for (int sgn in [-1, 1]) {
        Offset e = g + Offset(sgn * k * 0.42, -k * 0.12);
        canvas.drawPath(
          Path()
            ..moveTo(e.dx, e.dy - k * 0.22)
            ..lineTo(e.dx + k * 0.2, e.dy + k * 0.12)
            ..lineTo(e.dx - k * 0.2, e.dy + k * 0.12)
            ..close(),
          eye,
        );
      }
    }
    // Летучая мышь сверху.
    Offset bat = _at(c, r, -pi / 2);
    double b = width * 0.8;
    Path wings = Path()
      ..moveTo(bat.dx, bat.dy + b * 0.25)
      ..quadraticBezierTo(bat.dx - b * 0.5, bat.dy - b * 0.5, bat.dx - b * 1.4, bat.dy - b * 0.2)
      ..quadraticBezierTo(bat.dx - b * 1.0, bat.dy + b * 0.05, bat.dx - b * 0.9, bat.dy + b * 0.45)
      ..quadraticBezierTo(bat.dx - b * 0.5, bat.dy + b * 0.2, bat.dx, bat.dy + b * 0.6)
      ..quadraticBezierTo(bat.dx + b * 0.5, bat.dy + b * 0.2, bat.dx + b * 0.9, bat.dy + b * 0.45)
      ..quadraticBezierTo(bat.dx + b * 1.0, bat.dy + b * 0.05, bat.dx + b * 1.4, bat.dy - b * 0.2)
      ..quadraticBezierTo(bat.dx + b * 0.5, bat.dy - b * 0.5, bat.dx, bat.dy + b * 0.25)
      ..close();
    canvas.drawPath(wings, Paint()..color = const Color(0xFF12061C));
  }

  void _heart(Canvas canvas, Offset e, double k, Color color) {
    Path p = Path()
      ..moveTo(e.dx, e.dy + k)
      ..cubicTo(e.dx - k * 1.6, e.dy - k * 0.2, e.dx - k * 0.6, e.dy - k * 1.3, e.dx, e.dy - k * 0.4)
      ..cubicTo(e.dx + k * 0.6, e.dy - k * 1.3, e.dx + k * 1.6, e.dy - k * 0.2, e.dx, e.dy + k);
    canvas.drawPath(p, Paint()..color = color);
  }

  // Валентинка: розово-красное кольцо с сердечками.
  void _paintValentine(Canvas canvas, Offset c, double r, Rect box) {
    canvas.drawCircle(c, r, _ring(box, const [Color(0xFFFF4D7A), Color(0xFFFFB3C7), Color(0xFFD6004C), Color(0xFFFF8FB0)]));
    for (int i = 0; i < 6; i++) {
      double a = -pi / 2 + i * pi / 3;
      Offset g = _at(c, r, a);
      _heart(canvas, g, width * (i == 0 ? 0.85 : 0.6), i.isEven ? const Color(0xFFE8003D) : const Color(0xFFFFFFFF));
    }
  }

  // Космос: тёмно-синее сияющее кольцо, звёзды и планета.
  void _paintCosmos(Canvas canvas, Offset c, double r, Rect box) {
    Paint glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 1.7
      ..color = const Color(0x667C4DFF)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.9);
    canvas.drawCircle(c, r, glow);
    canvas.drawCircle(c, r, _ring(box, const [Color(0xFF1A1446), Color(0xFF5B2EFF), Color(0xFF0B0A24), Color(0xFF00B8D9)], k: 1.1));
    Paint star = Paint()..color = const Color(0xFFFFFFFF);
    for (int i = 0; i < 7; i++) {
      double a = i * 2 * pi / 7 + 0.3;
      Offset g = _at(c, r + (i.isEven ? width * 0.1 : -width * 0.15), a);
      double k = width * (i % 3 == 0 ? 0.45 : 0.28);
      canvas.drawPath(
        Path()
          ..moveTo(g.dx, g.dy - k)
          ..quadraticBezierTo(g.dx, g.dy, g.dx + k, g.dy)
          ..quadraticBezierTo(g.dx, g.dy, g.dx, g.dy + k)
          ..quadraticBezierTo(g.dx, g.dy, g.dx - k, g.dy)
          ..quadraticBezierTo(g.dx, g.dy, g.dx, g.dy - k)
          ..close(),
        star,
      );
    }
    // Планета с кольцом.
    Offset pl = _at(c, r, -pi / 4);
    double k = width * 0.75;
    canvas.drawCircle(pl, k, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.4), colors: [Color(0xFFFFD59E), Color(0xFFE0663A)]).createShader(Rect.fromCircle(center: pl, radius: k)));
    canvas.save();
    canvas.translate(pl.dx, pl.dy);
    canvas.rotate(-0.4);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: k * 3.2, height: k * 0.9),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.7, width * 0.14)
        ..color = const Color(0xFFFFE7B8),
    );
    canvas.restore();
  }

  // Весна: зелёная ветка с цветами.
  void _paintSpring(Canvas canvas, Offset c, double r, Rect box) {
    canvas.drawCircle(c, r, _ring(box, const [Color(0xFF7BD66A), Color(0xFF2F8F3A), Color(0xFFB8F28C), Color(0xFF3FA34D)], k: 0.9));
    // Листики.
    Paint leaf = Paint()..color = const Color(0xFF4CAF50);
    for (int i = 0; i < 10; i++) {
      double a = i * 2 * pi / 10 + pi / 10;
      Offset g = _at(c, r, a);
      canvas.save();
      canvas.translate(g.dx, g.dy);
      canvas.rotate(a + (i.isEven ? 0.6 : -0.6));
      canvas.drawOval(Rect.fromCenter(center: Offset(width * 0.35, 0), width: width * 0.9, height: width * 0.42), leaf);
      canvas.restore();
    }
    const List<Color> petals = [Color(0xFFFFC1DA), Color(0xFFFFFFFF), Color(0xFFFFE27A), Color(0xFFFFC1DA), Color(0xFFD7B8FF)];
    for (int i = 0; i < 5; i++) {
      double a = -pi / 2 + i * 2 * pi / 5;
      Offset g = _at(c, r, a);
      double k = width * 0.36;
      Paint petal = Paint()..color = petals[i];
      for (int j = 0; j < 5; j++) {
        double b = j * 2 * pi / 5 + a;
        canvas.drawCircle(g + Offset(cos(b) * k, sin(b) * k), k * 0.72, petal);
      }
      canvas.drawCircle(g, k * 0.55, Paint()..color = const Color(0xFFFFB300));
    }
  }

  @override
  bool shouldRepaint(covariant FramePainter oldDelegate) {
    return oldDelegate.frame != frame || oldDelegate.width != width || oldDelegate.plain != plain || custom != null || frame.startsWith('f_');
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


Color parseHexColor(String hex) {
  String h = hex.replaceFirst('#', '');
  int? v = int.tryParse(h, radix: 16);
  if (v == null || h.length != 6) {
    return const Color(0xFFFFD86B);
  }
  return Color(0xFF000000 | v);
}
