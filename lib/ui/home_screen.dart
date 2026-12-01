import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import '../storage.dart';
import 'card_widget.dart';
import 'create_table_screen.dart';
import 'design.dart';
import 'join_screen.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'profile_screen.dart';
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
    currentAccount.addListener(onAccount);
    loadAccount();
    // Открыли по ссылке-приглашению - сразу садимся за стол.
    WidgetsBinding.instance.addPostFrameCallback((Duration time) {
      openInvite();
    });
  }

  @override
  void dispose() {
    currentAccount.removeListener(onAccount);
    nameController.dispose();
    super.dispose();
  }

  void onAccount() {
    if (mounted) {
      setState(() {});
    }
  }

  // Аккаунт: фишки, звание. Гостю - только когда он ввёл имя.
  Future<void> loadAccount() async {
    if (!telegram.inTelegram && settings.name.trim().isEmpty) {
      return;
    }
    await accountRequest('get');
    checkLevelUp();
  }

  // Новое звание - поздравляем.
  void checkLevelUp() {
    AccountInfo? a = currentAccount.value;
    if (a == null || !mounted) {
      return;
    }
    int seen = int.tryParse(storageGet('poker_seen_level')) ?? 0;
    storageSet('poker_seen_level', '${a.level}');
    if (seen > 0 && a.level > seen) {
      showLevelUp(a);
    }
  }

  void showLevelUp(AccountInfo a) {
    telegramHaptic('heavy');
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        PokerDesign d = designOf(dialogContext);
        return AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Appear(
                fromScale: 0.3,
                durationMs: 700,
                from: const Offset(0, 30),
                child: RankBadge(level: a.level, size: 84),
              ),
              const SizedBox(height: 14),
              Text('Новое звание!', style: TextStyle(color: d.textMuted, fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                rankTitle(a.level),
                textAlign: TextAlign.center,
                style: TextStyle(color: d.text, fontSize: 26, fontWeight: FontWeight.w900),
              ),
              Text(
                '${rankStyles[a.rank].name} ранг · уровень ${a.level}',
                style: TextStyle(color: d.textMuted, fontSize: 14),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Ура!'),
            ),
          ],
        );
      },
    );
  }

  Future<void> openPage(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (context) => page));
    loadAccount();
    // Фишки со стола возвращаются на счёт за секунду-другую - обновим ещё раз.
    Future<void>.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) {
        loadAccount();
      }
    });
  }

  void openProfile() {
    openPage(const ProfileScreen());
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
    openPage(TableScreen(enter: {'type': 'join', 'code': code}));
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
    bool changed = settings.name != name;
    settings.name = name;
    settings.save();
    if (changed || currentAccount.value == null) {
      loadAccount();
    }
    return true;
  }

  void openCreate() {
    if (!checkName()) {
      return;
    }
    openPage(const CreateTableScreen());
  }

  void openJoin() {
    if (!checkName()) {
      return;
    }
    openPage(const JoinScreen());
  }

  void openSettings() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => const SettingsScreen(),
    ));
  }

  // Карточка игрока: аватарка, имя, звание. Нажатие - профиль.
  Widget buildAccountCard(PokerDesign d, AccountInfo a) {
    return Appear(
      child: GestureDetector(
        onTap: openProfile,
        child: Panel(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            children: [
              Hero(
                tag: 'my-avatar',
                child: AvatarView(spec: a.avatar, name: a.name, size: 60, frame: a.frame),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            a.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: d.text, fontSize: 19, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (a.pid > 0) ...[
                          const SizedBox(width: 8),
                          Text('ID ${a.pid}', style: TextStyle(color: d.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ],
                    ),
                    if (a.titleText.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      TitleChip(text: a.titleText, fontSize: 11, special: isSpecialTitleText(a.titleText)),
                    ],
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        RankBadge(level: a.level, size: 16),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${rankTitle(a.level)} · ур. ${a.level}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: d.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LevelProgress(account: a),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: d.textMuted, size: 28),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildWhoAmI(PokerDesign d) {
    if (telegram.inTelegram) {
      return const SizedBox.shrink();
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
                  padding: const EdgeInsets.fromLTRB(24, 54, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (currentAccount.value != null) ...[
                        buildAccountCard(d, currentAccount.value!),
                        const SizedBox(height: 10),
                        Appear(delayMs: 80, child: BonusCard(account: currentAccount.value!, compact: true, autoClaim: true)),
                        const SizedBox(height: 18),
                      ],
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
                      SizedBox(height: telegram.inTelegram ? 0 : 14),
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
