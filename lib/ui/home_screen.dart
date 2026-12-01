import 'package:flutter/material.dart';

import '../platform/bridge.dart';
import '../storage.dart';
import 'card_widget.dart';
import 'create_table_screen.dart';
import 'design.dart';
import 'join_screen.dart';
import 'settings_screen.dart';
import 'table_screen.dart';
import 'widgets.dart';

// Код стола из ссылки-приглашения уже использован (чтобы не входить повторно).
bool startCodeUsed = false;

// Первый экран «Свой стол»: имя игрока и две кнопки.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late SavedSettings settings;
  late TelegramInfo telegram;
  final TextEditingController nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    settings = SavedSettings.load();
    telegram = readTelegram();
    nameController.text = settings.name;
    // Открыли по ссылке-приглашению - сразу садимся за стол.
    WidgetsBinding.instance.addPostFrameCallback((Duration time) {
      openInvite();
    });
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  void openInvite() {
    if (startCodeUsed) {
      return;
    }
    startCodeUsed = true;
    String code = telegram.startParam;
    if (code.isEmpty) {
      code = Uri.base.queryParameters['room'] ?? '';
    }
    code = code.trim().toUpperCase();
    if (code.length != 4 || !checkName()) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => TableScreen(enter: {'type': 'join', 'code': code}),
    ));
  }

  // В Telegram имя берётся оттуда, а гость вводит его сам.
  bool checkName() {
    if (telegram.inTelegram) {
      return true;
    }
    String name = nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала введите своё имя')),
      );
      return false;
    }
    settings.name = name;
    settings.save();
    return true;
  }

  void openCreate() {
    if (!checkName()) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => const CreateTableScreen(),
    ));
  }

  void openJoin() {
    if (!checkName()) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => const JoinScreen(),
    ));
  }

  void openSettings() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => const SettingsScreen(),
    ));
  }

  Widget buildWhoAmI(PokerDesign d) {
    if (telegram.inTelegram) {
      String name = telegram.userName.isEmpty ? 'игрок' : telegram.userName;
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PlayerAvatar(name: name, colorIndex: 0, size: 40),
          const SizedBox(width: 12),
          Text(
            'Привет, $name!',
            style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ],
      );
    }
    return TextField(
      controller: nameController,
      maxLength: 16,
      textCapitalization: TextCapitalization.words,
      style: TextStyle(color: d.text, fontSize: 17),
      decoration: InputDecoration(
        hintText: 'Ваше имя',
        counterText: '',
        prefixIcon: Icon(Icons.person_outline, color: d.accent2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);

    Widget underline;
    if (d.goldFrame) {
      underline = const SpadeDivider(width: 220);
    } else {
      underline = Container(
        width: 110,
        height: 6,
        decoration: BoxDecoration(
          color: d.accent2,
          borderRadius: BorderRadius.circular(3),
        ),
      );
    }

    return Scaffold(
      body: ScreenBackground(
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '♠',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 54, color: d.goldFrame ? d.accent2 : d.accent, height: 1.0),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Свой стол',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 48,
                          fontWeight: d.goldFrame ? FontWeight.w600 : FontWeight.w900,
                          color: d.text,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(child: underline),
                      const SizedBox(height: 18),
                      const HeroCards(),
                      const SizedBox(height: 22),
                      buildWhoAmI(d),
                      const SizedBox(height: 14),
                      AccentButton(label: 'Создать стол', onPressed: openCreate),
                      const SizedBox(height: 12),
                      SecondaryButton(label: 'Войти по коду', onPressed: openJoin),
                      const SizedBox(height: 18),
                      Text(
                        'Создайте стол и отправьте друзьям приглашение в Telegram. '
                        'Игра на фишки, без денег.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: d.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: IconButton(
                  onPressed: openSettings,
                  icon: Icon(Icons.settings_outlined, color: d.text, size: 28),
                  tooltip: 'Настройки',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Заставка: туз и король с фишками.
class HeroCards extends StatelessWidget {
  const HeroCards({super.key});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    // В «Неоне» пика на тузе фиолетовая, король - трефовый; в «Классике» - король червей.
    Color? aceSuit = d.goldFrame ? null : d.accent2;
    String kingCode = d.goldFrame ? 'Kh' : 'Kc';
    return SizedBox(
      height: 250,
      child: Center(
        child: SizedBox(
          width: 300,
          height: 250,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 30,
                top: 10,
                child: Transform.rotate(
                  angle: -0.16,
                  child: CardFace(code: 'As', width: 128, suitColor: aceSuit),
                ),
              ),
              Positioned(
                left: 142,
                top: 34,
                child: Transform.rotate(
                  angle: 0.14,
                  child: CardFace(code: kingCode, width: 128),
                ),
              ),
              const Positioned(
                left: 42,
                top: 168,
                child: ChipStack(width: 104, count: 2, spade: true),
              ),
              const Positioned(
                left: 132,
                top: 184,
                child: ChipStack(width: 104, count: 2, spade: true, colorShift: 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
