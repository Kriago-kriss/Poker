import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import '../storage.dart';
import 'admin_screen.dart';
import 'design.dart';
import 'festive.dart';
import 'shell.dart' show shellTab, tabDecks;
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
      // Промокод открыл секретное оформление - предлагаем сразу включить.
      PokerDesign? unlocked;
      for (String id in result.designs) {
        PokerDesign design = designById(id);
        if (design.id == id && design.secret) {
          unlocked = design;
        }
      }
      bool? enable = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(unlocked != null ? 'Секретное оформление!' : 'Промокод принят!'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(result.message.isEmpty ? 'Готово' : result.message, style: const TextStyle(fontSize: 17)),
              if (unlocked != null) ...[
                const SizedBox(height: 14),
                SizedBox(width: 150, child: DesignPreview(design: unlocked, selected: false, onTap: () => Navigator.of(dialogContext).pop(true))),
              ],
            ],
          ),
          actions: [
            if (unlocked != null) TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Позже')),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(unlocked != null),
              child: Text(unlocked != null ? 'Включить' : 'Отлично'),
            ),
          ],
        ),
      );
      if (enable == true && unlocked != null && mounted) {
        chooseDesign(unlocked);
      }
      if (result.decks.isNotEmpty && mounted) {
        // Колода пришла целиком: предлагаем сразу собрать её.
        bool? go = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Новая колода!'),
            content: Text(
              'Все 52 карты уже у вас. Откройте вкладку «Колоды», нажмите «Собрать», потом «Использовать».',
              style: const TextStyle(fontSize: 16),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Позже')),
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('К колодам')),
            ],
          ),
        );
        if (go == true && mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          shellTab.value = tabDecks;
        }
      }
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
    // Секретные дизайны видны, только если их открыли промокодом.
    List<PokerDesign> designs = designsFor(currentAccount.value?.designs ?? const []);
    if (d.secret && !designs.contains(d)) {
      designs.add(d);
    }
    // До трёх дизайнов - в один ряд, больше - по два в ряд.
    int perRow = designs.length <= 3 ? designs.length : 2;
    List<Widget> rows = [];
    for (int start = 0; start < designs.length; start += perRow) {
      List<Widget> tiles = [];
      for (PokerDesign design in designs.skip(start).take(perRow)) {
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
      while (tiles.length < perRow * 2 - 1) {
        tiles.add(const SizedBox(width: 8));
        tiles.add(const Expanded(child: SizedBox()));
      }
      if (rows.isNotEmpty) {
        rows.add(const SizedBox(height: 10));
      }
      rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: tiles));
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
              ...rows,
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
                'Промокоды дают фишки, доллары, особые рамки и приписки. А некоторые — кое-что секретное.',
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
              if (design.festive)
                const FestiveImage('spade_holly', width: 86)
              else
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
