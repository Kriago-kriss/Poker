import 'package:flutter/material.dart';

import '../storage.dart';
import 'design.dart';
import 'widgets.dart';

// Настройки: выбор дизайна. Дизайн меняется сразу, даже во время игры.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> chooseDesign(PokerDesign design) async {
    currentDesign.value = design;
    SavedSettings settings = await SavedSettings.load();
    settings.design = design.id;
    await settings.save();
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> tiles = [];
    for (PokerDesign design in allDesigns) {
      if (tiles.isNotEmpty) {
        tiles.add(const SizedBox(width: 14));
      }
      tiles.add(Expanded(
        child: DesignPreview(
          design: design,
          selected: design.id == d.id,
          onTap: () {
            chooseDesign(design);
          },
        ),
      ));
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Настройки')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Оформление',
                style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: tiles),
              const SizedBox(height: 18),
              Text(
                'Дизайн видите только вы — у каждого игрока свой.',
                style: TextStyle(color: d.textMuted, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Маленький макет экрана в цветах дизайна.
class DesignPreview extends StatelessWidget {
  final PokerDesign design;
  final bool selected;
  final VoidCallback onTap;

  const DesignPreview({
    super.key,
    required this.design,
    required this.selected,
    required this.onTap,
  });

  Widget miniCard(String rank, String suit, bool red) {
    return Container(
      width: 30,
      height: 42,
      decoration: BoxDecoration(
        color: design.cardFace,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2))],
      ),
      padding: const EdgeInsets.only(left: 3, top: 1),
      child: Text(
        '$rank\n$suit',
        style: TextStyle(
          color: red ? design.cardRed : design.cardBlack,
          fontSize: 12,
          height: 1.1,
          fontWeight: FontWeight.w800,
          fontFamily: design.fontFamily,
          fontFamilyFallback: design.fontFallback,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign current = designOf(context);
    TextStyle titleStyle = TextStyle(
      color: design.text,
      fontSize: 17,
      fontWeight: FontWeight.w800,
      fontFamily: design.fontFamily,
      fontFamilyFallback: design.fontFallback,
    );
    Gradient? buttonGradient;
    if (design.goldFrame) {
      buttonGradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [design.accentLight, design.accent],
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? current.accent : const Color(0x00000000),
            width: 3,
          ),
        ),
        child: Container(
          height: 250,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: design.background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: design.goldFrame ? const Color(0x88C9A15A) : design.surfaceBorder),
          ),
          child: Column(
            children: [
              Text('♠', style: TextStyle(color: design.goldFrame ? design.accent2 : design.accent, fontSize: 22)),
              Text(design.title, style: titleStyle),
              const SizedBox(height: 10),
              // Мини-стол.
              Container(
                height: 70,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: design.rimInner,
                  borderRadius: BorderRadius.circular(40),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: design.felt,
                    borderRadius: BorderRadius.circular(36),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      miniCard('A', '♥', true),
                      const SizedBox(width: 4),
                      miniCard('7', '♣', false),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Container(
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: buttonGradient == null ? design.accent : null,
                  gradient: buttonGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Создать стол',
                  style: TextStyle(
                    color: design.onAccent,
                    fontWeight: FontWeight.w800,
                    fontFamily: design.fontFamily,
                    fontFamilyFallback: design.fontFallback,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    size: 18,
                    color: selected ? current.accent : design.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    selected ? 'Выбран' : 'Выбрать',
                    style: TextStyle(color: design.text, fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
