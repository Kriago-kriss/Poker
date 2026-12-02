import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import '../storage.dart';
import 'admin_screen.dart';
import 'design.dart';
import 'widgets.dart';

// Настройки: выбор дизайна (меняется сразу, даже во время игры) и промокоды.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController promoController = TextEditingController();
  bool redeeming = false;

  @override
  void initState() {
    super.initState();
    currentAccount.addListener(onAccount);
  }

  @override
  void dispose() {
    currentAccount.removeListener(onAccount);
    promoController.dispose();
    super.dispose();
  }

  void onAccount() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> redeem() async {
    String code = promoController.text.trim();
    if (code.isEmpty || redeeming) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      redeeming = true;
    });
    AccountResult result = await accountRequest('promo', {'code': code});
    if (!mounted) {
      return;
    }
    setState(() {
      redeeming = false;
    });
    if (result.ok) {
      promoController.clear();
      telegramHaptic('heavy');
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Промокод принят!'),
          content: Text(result.message.isEmpty ? 'Готово' : result.message, style: const TextStyle(fontSize: 17)),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Отлично')),
          ],
        ),
      );
    } else {
      telegramHaptic('rigid');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error)));
    }
  }

  void openAdmin() {
    Navigator.of(context).push(MaterialPageRoute(builder: (context) => const AdminScreen()));
  }

  void chooseDesign(PokerDesign design) {
    currentDesign.value = design;
    SavedSettings settings = SavedSettings.load();
    settings.design = design.id;
    settings.save();
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> tiles = [];
    for (PokerDesign design in allDesigns) {
      if (tiles.isNotEmpty) {
        tiles.add(const SizedBox(width: 8));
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
              const SizedBox(height: 28),
              Text(
                'Промокод',
                style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: promoController,
                      // Без автозаглавных: код администратора различает регистр.
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: TextStyle(color: d.text, fontSize: 17, letterSpacing: 1),
                      onSubmitted: (String value) => redeem(),
                      decoration: InputDecoration(
                        hintText: 'Промокод',
                        prefixIcon: Icon(Icons.redeem_rounded, color: d.accent2),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: AccentButton(
                      label: redeeming ? '…' : 'Ввести',
                      height: 54,
                      fontSize: 17,
                      onPressed: redeeming ? null : redeem,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Промокоды дают фишки, особые рамки и приписки.',
                style: TextStyle(color: d.textMuted, fontSize: 14),
              ),
              if (currentAccount.value?.isAdmin == true) ...[
                const SizedBox(height: 28),
                SecondaryButton(
                  label: 'Админ-панель',
                  icon: Icons.admin_panel_settings_outlined,
                  height: 56,
                  fontSize: 18,
                  onPressed: openAdmin,
                ),
              ],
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
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: design.background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: design.goldFrame ? const Color(0x88C9A15A) : design.surfaceBorder),
          ),
          child: Column(
            children: [
              Text('♠', style: TextStyle(color: design.goldFrame ? design.accent2 : design.accent, fontSize: 22)),
              FittedBox(fit: BoxFit.scaleDown, child: Text(design.title, style: titleStyle, maxLines: 1, softWrap: false)),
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
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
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
