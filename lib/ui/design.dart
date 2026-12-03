import 'package:flutter/material.dart';

import 'motion.dart';

// Оформление приложения. Дизайны: «Неон», «Классика», «Релиз» и секретный «Новый год»
// (его видно в настройках только тем, кому его выдали промокодом).
// Все цвета и шрифты берутся отсюда, поэтому дизайн меняется сразу во всём приложении.
class PokerDesign extends ThemeExtension<PokerDesign> {
  final String id;
  final String title;

  final Color background;
  final Color surface; // панели, плашки
  final Color surfaceBorder;
  final Color accent; // главные кнопки
  final Color accentLight; // для градиента кнопок (в «Классике»)
  final Color onAccent;
  final Color accent2; // значки, подчёркивания
  final Color text;
  final Color textMuted;
  final Color ready; // точка «Готов»

  final Color felt; // сукно стола
  final Color feltLine; // тонкая линия на сукне
  final Color rimOuter; // бортик стола
  final Color rimInner;

  final Color cardFace;
  final Color cardRed; // червы
  final Color cardBlack; // пики
  final Color cardBlue; // бубны (колода в 4 цвета)
  final Color cardGreen; // трефы
  final Color cardBack;
  final Color cardBackLine;

  final Color foldButton;
  final Color onFoldButton;
  final Color callButton;
  final Color onCallButton;

  final List<Color> chipColors; // цвета фишек
  final List<Color> avatarColors; // фон кружков с буквой игрока
  final Color avatarText;
  final Color avatarRing;

  final String fontFamily;
  final List<String> fontFallback;
  final bool goldFrame; // тонкая золотая рамка вокруг экрана
  final bool serifTitles;
  // «Релиз»: сукно на весь экран, белая панель ходов внизу, крупные индексы карт.
  final bool fullFelt;
  final bool lightActionBar;
  final bool bigIndexCards;
  final Color? comboHighlight; // обводка карт комбинации
  // «Новый год»: ёлочные ветки с шарами, гирлянда вокруг стола, рубашки с лисами.
  final bool festive;
  final bool secret; // открывается промокодом

  const PokerDesign({
    required this.id,
    required this.title,
    required this.background,
    required this.surface,
    required this.surfaceBorder,
    required this.accent,
    required this.accentLight,
    required this.onAccent,
    required this.accent2,
    required this.text,
    required this.textMuted,
    required this.ready,
    required this.felt,
    required this.feltLine,
    required this.rimOuter,
    required this.rimInner,
    required this.cardFace,
    required this.cardRed,
    required this.cardBlack,
    required this.cardBlue,
    required this.cardGreen,
    required this.cardBack,
    required this.cardBackLine,
    required this.foldButton,
    required this.onFoldButton,
    required this.callButton,
    required this.onCallButton,
    required this.chipColors,
    required this.avatarColors,
    required this.avatarText,
    required this.avatarRing,
    required this.fontFamily,
    required this.fontFallback,
    required this.goldFrame,
    required this.serifTitles,
    this.fullFelt = false,
    this.lightActionBar = false,
    this.bigIndexCards = false,
    this.comboHighlight,
    this.festive = false,
    this.secret = false,
  });

  @override
  PokerDesign copyWith() {
    return this;
  }

  @override
  PokerDesign lerp(covariant ThemeExtension<PokerDesign>? other, double t) {
    // Плавно цвета не смешиваем - просто переключаемся на середине анимации.
    if (other is PokerDesign && t >= 0.5) {
      return other;
    }
    return this;
  }
}

// Дизайн 1: тёмный, салатовые кнопки, фиолетовые рубашки карт.
const PokerDesign neonDesign = PokerDesign(
  id: 'neon',
  title: 'Неон',
  background: Color(0xFF17171A),
  surface: Color(0xFF232327),
  surfaceBorder: Color(0xFF34343A),
  accent: Color(0xFFD4F75A),
  accentLight: Color(0xFFE2FB86),
  onAccent: Color(0xFF111111),
  accent2: Color(0xFFA78BFA),
  text: Color(0xFFFFFFFF),
  textMuted: Color(0xFFA1A1A8),
  ready: Color(0xFFD4F75A),
  felt: Color(0xFF0D5B4B),
  feltLine: Color(0x00000000),
  rimOuter: Color(0xFF2B2B30),
  rimInner: Color(0xFF1C1C20),
  cardFace: Color(0xFFF7F7F9),
  cardRed: Color(0xFFE53935),
  cardBlack: Color(0xFF141414),
  cardBlue: Color(0xFF1E6FE0),
  cardGreen: Color(0xFF14914A),
  cardBack: Color(0xFF9F8BF2),
  cardBackLine: Color(0xFFCFC3FF),
  foldButton: Color(0xFF2A2A2F),
  onFoldButton: Color(0xFFFFFFFF),
  callButton: Color(0xFF2A2A2F),
  onCallButton: Color(0xFFFFFFFF),
  chipColors: [Color(0xFFD4F75A), Color(0xFF1C1C20)],
  avatarColors: [
    Color(0xFFC4B5FD),
    Color(0xFFFBCFE8),
    Color(0xFFBAE6FD),
    Color(0xFFD9F99D),
    Color(0xFFFDE68A),
    Color(0xFFA7F3D0),
    Color(0xFFFECACA),
    Color(0xFFDDD6FE),
  ],
  avatarText: Color(0xFF1A1A1A),
  avatarRing: Color(0xFFD4F75A),
  fontFamily: 'Roboto',
  fontFallback: ['PokerSymbols'],
  goldFrame: false,
  serifTitles: false,
);

// Дизайн 2: классическое казино - зелёное сукно, золото, дерево, шрифт с засечками.
const PokerDesign classicDesign = PokerDesign(
  id: 'classic',
  title: 'Классика',
  background: Color(0xFF0E271B),
  surface: Color(0xFF123222),
  surfaceBorder: Color(0x99C9A15A),
  accent: Color(0xFFE2A94F),
  accentLight: Color(0xFFF6CD82),
  onAccent: Color(0xFF2B1A07),
  accent2: Color(0xFFD4AF6A),
  text: Color(0xFFF3E6C8),
  textMuted: Color(0xFFBFAF8A),
  ready: Color(0xFFD4AF6A),
  felt: Color(0xFF1C5A33),
  feltLine: Color(0xFF3F8456),
  rimOuter: Color(0xFF4E2812),
  rimInner: Color(0xFF8B5A2B),
  cardFace: Color(0xFFF6EEDC),
  cardRed: Color(0xFFA3262A),
  cardBlack: Color(0xFF1B1B1B),
  cardBlue: Color(0xFF1D4C99),
  cardGreen: Color(0xFF1E6E37),
  cardBack: Color(0xFF8E2B2B),
  cardBackLine: Color(0xFFE0C3A8),
  foldButton: Color(0xFF7A2323),
  onFoldButton: Color(0xFFF3E6C8),
  callButton: Color(0xFF2F6B3B),
  onCallButton: Color(0xFFF3E6C8),
  chipColors: [Color(0xFFB3262C), Color(0xFF1F6B3A), Color(0xFFE9DFC6)],
  avatarColors: [Color(0xFF3B2A1A)],
  avatarText: Color(0xFFE8C987),
  avatarRing: Color(0xFFD4AF6A),
  fontFamily: 'PokerSerif',
  fontFallback: ['PokerSymbols', 'Roboto'],
  goldFrame: true,
  serifTitles: true,
);

// Дизайн 3 «Релиз» (в честь версии 1.0): синее сукно на весь экран, белые карты
// с крупными индексами, белая панель «Пас / Колл / Рейз» внизу, жёлтая обводка комбинаций.
const PokerDesign releaseDesign = PokerDesign(
  id: 'release',
  title: 'Релиз',
  background: Color(0xFF4A6B91),
  surface: Color(0xFF3D5A7D),
  surfaceBorder: Color(0x55FFFFFF),
  accent: Color(0xFFFFFFFF),
  accentLight: Color(0xFFFFFFFF),
  onAccent: Color(0xFFD9443A),
  accent2: Color(0xFFFFD54A),
  text: Color(0xFFFFFFFF),
  textMuted: Color(0xFFC9D6E6),
  ready: Color(0xFF7CE38B),
  felt: Color(0xFF52739A),
  feltLine: Color(0x00000000),
  rimOuter: Color(0xFF52739A),
  rimInner: Color(0xFF52739A),
  cardFace: Color(0xFFFFFFFF),
  cardRed: Color(0xFFE0322F),
  cardBlack: Color(0xFF1C1C1C),
  cardBlue: Color(0xFF2867D8),
  cardGreen: Color(0xFF2E9E44),
  cardBack: Color(0xFFE0322F),
  cardBackLine: Color(0xFFFFFFFF),
  foldButton: Color(0xFFFFFFFF),
  onFoldButton: Color(0xFFD9443A),
  callButton: Color(0xFFFFFFFF),
  onCallButton: Color(0xFFD9443A),
  chipColors: [Color(0xFF45B4F0), Color(0xFFFFFFFF)],
  avatarColors: [Color(0xFF2B4466), Color(0xFF6C8DB5), Color(0xFF8FB3DB)],
  avatarText: Color(0xFFFFFFFF),
  avatarRing: Color(0xFFFFFFFF),
  fontFamily: 'Roboto',
  fontFallback: ['PokerSymbols'],
  goldFrame: false,
  serifTitles: false,
  fullFelt: true,
  lightActionBar: true,
  bigIndexCards: true,
  comboHighlight: Color(0xFFF5C518),
);

// Секретный дизайн «Новый год»: тёмно-зелёный бархат с золотыми рамками, ёлочные ветки
// с шарами и огоньками, деревянный стол с гирляндой, рубашки с лисами и луной.
const PokerDesign newYearDesign = PokerDesign(
  id: 'newyear',
  title: 'Новый год',
  background: Color(0xFF031F15),
  surface: Color(0xFF0A2C1E),
  surfaceBorder: Color(0xAAD4AF6A),
  accent: Color(0xFFE0B05A),
  accentLight: Color(0xFFF8DE9C),
  onAccent: Color(0xFF2B1A07),
  accent2: Color(0xFFD9B46A),
  text: Color(0xFFF6E7C4),
  textMuted: Color(0xFFC4B48C),
  ready: Color(0xFF45B465),
  felt: Color(0xFF14502F),
  feltLine: Color(0xFFB89A5A),
  rimOuter: Color(0xFF3E200E),
  rimInner: Color(0xFF7A4A22),
  cardFace: Color(0xFFF7ECD6),
  cardRed: Color(0xFFB3202A),
  cardBlack: Color(0xFF161616),
  cardBlue: Color(0xFF1D4C99),
  cardGreen: Color(0xFF1E6E37),
  cardBack: Color(0xFF0F3B2A),
  cardBackLine: Color(0xFFD8B25A),
  foldButton: Color(0xFF7A1A1E),
  onFoldButton: Color(0xFFF6E7C4),
  callButton: Color(0xFF1E6036),
  onCallButton: Color(0xFFF6E7C4),
  chipColors: [Color(0xFFB3202A), Color(0xFF1F6B3A), Color(0xFFE6C98A)],
  avatarColors: [Color(0xFF3B2A1A)],
  avatarText: Color(0xFFE8C987),
  avatarRing: Color(0xFFD4AF6A),
  fontFamily: 'PokerSerif',
  fontFallback: ['PokerSymbols', 'Roboto'],
  goldFrame: true,
  serifTitles: true,
  comboHighlight: Color(0xFFF6D57A),
  festive: true,
  secret: true,
);

// Тёмный ореол для значков и надписей поверх новогодних веток.
const List<Shadow> festiveShadows = [
  Shadow(color: Color(0xFF000000), blurRadius: 2),
  Shadow(color: Color(0xF2000000), blurRadius: 6),
  Shadow(color: Color(0xCC000000), blurRadius: 14),
];

const List<PokerDesign> allDesigns = [neonDesign, classicDesign, releaseDesign, newYearDesign];

// Дизайны, которые игрок может выбрать: обычные и открытые ему секретные.
List<PokerDesign> designsFor(List<String> unlocked) {
  return [for (PokerDesign d in allDesigns) if (!d.secret || unlocked.contains(d.id)) d];
}

PokerDesign designById(String id) {
  for (PokerDesign d in allDesigns) {
    if (d.id == id) {
      return d;
    }
  }
  return neonDesign;
}

// Текущий дизайн. Когда он меняется, приложение перерисовывается.
final ValueNotifier<PokerDesign> currentDesign = ValueNotifier<PokerDesign>(neonDesign);

// Взять дизайн внутри любого виджета.
PokerDesign designOf(BuildContext context) {
  PokerDesign? design = Theme.of(context).extension<PokerDesign>();
  if (design == null) {
    return neonDesign;
  }
  return design;
}

ThemeData buildTheme(PokerDesign d) {
  ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: d.accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: d.accent,
    onPrimary: d.onAccent,
    secondary: d.accent2,
    surface: d.surface,
    onSurface: d.text,
  );
  OutlineInputBorder border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: d.surfaceBorder),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: d.background,
    fontFamily: d.fontFamily,
    fontFamilyFallback: d.fontFallback,
    extensions: [d],
    appBarTheme: AppBarTheme(
      backgroundColor: const Color(0x00000000),
      foregroundColor: d.text,
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      // «Новый год»: кнопки и заголовок лежат на ветках со снегом - даём им тёмный ореол.
      iconTheme: IconThemeData(color: d.text, shadows: d.festive ? festiveShadows : null),
      actionsIconTheme: IconThemeData(color: d.text, shadows: d.festive ? festiveShadows : null),
      titleTextStyle: TextStyle(
        color: d.text,
        fontSize: 21,
        fontWeight: FontWeight.w800,
        fontFamily: d.fontFamily,
        fontFamilyFallback: d.fontFallback,
        shadows: d.festive ? festiveShadows : null,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: d.surface,
      labelStyle: TextStyle(color: d.textMuted),
      hintStyle: TextStyle(color: d.textMuted),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: d.accent, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: d.surface,
      contentTextStyle: TextStyle(color: d.text, fontFamily: d.fontFamily),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: d.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: d.surfaceBorder),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: d.surface,
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (TargetPlatform platform in TargetPlatform.values) platform: const SmoothPageTransitionsBuilder(),
      },
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: d.accent,
      thumbColor: d.accent,
      inactiveTrackColor: d.surfaceBorder,
    ),
  );
}
