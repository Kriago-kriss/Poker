import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import '../storage.dart';
import 'card_widget.dart';
import 'create_table_screen.dart';
import 'design.dart';
import 'festive.dart';
import 'join_screen.dart';
import 'motion.dart';
import 'news_screen.dart';
import 'profile_art.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'shell.dart';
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
  List<NewsItem> news = [];
  bool dailyShown = false;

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
    // Скрытая вкладка не перестраивается: обновится сама, когда её откроют.
    if (mounted && TickerMode.of(context)) {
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
    checkDaily();
    loadCatalog();
    if (news.isEmpty) {
      List<NewsItem> list = await fetchNews();
      if (mounted) {
        setState(() {
          news = list;
        });
      }
    }
  }

  // Награда за вход: забираем сразу и показываем серию из 7 дней.
  Future<void> checkDaily() async {
    AccountInfo? a = currentAccount.value;
    if (a == null || a.dailyClaimed || dailyShown || !mounted) {
      return;
    }
    dailyShown = true;
    Map<String, dynamic> r = await accountCall('daily');
    if (!mounted || r['ok'] != true || r['already'] == true) {
      return;
    }
    int day = (r['dailyDay'] ?? 0) as int;
    int amount = (r['claimed'] ?? 0) as int;
    telegramHaptic('heavy');
    showDialog<void>(
      context: context,
      builder: (dialogContext) => DailyRewardDialog(day: day, amount: amount, rewards: currentAccount.value?.dailyRewards ?? const []),
    );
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
                      TitleChip(text: a.titleText, fontSize: 11, special: isSpecialTitleText(a.titleText), color: a.titleColor),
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

  // Фишки и доллары; нажатие - банк.
  Widget buildMoneyStrip(PokerDesign d, AccountInfo a) {
    Widget item(IconData icon, Color color, String value, String label) {
      return Expanded(
        child: GestureDetector(
          onTap: () => shellTab.value = tabBank,
          child: Panel(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(value, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w900)),
                      ),
                      Text(label, style: TextStyle(color: d.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        item(Icons.toll_rounded, const Color(0xFFFFC45C), formatChips(a.balance), 'фишек'),
        const SizedBox(width: 10),
        item(Icons.attach_money_rounded, const Color(0xFF7CE38B), formatUsd(a.usd), 'долларов'),
      ],
    );
  }

  // Последняя новость; точка - если есть непрочитанные.
  Widget buildNewsCard(PokerDesign d, AccountInfo a) {
    NewsItem last = news.first;
    bool unread = news.any((x) => x.at > a.newsSeen);
    String preview = last.text.split('\n').firstWhere((x) => x.trim().isNotEmpty, orElse: () => '');
    return GestureDetector(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (context) => NewsScreen(initial: news)));
        accountRequest('get');
      },
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.campaign_rounded, color: d.accent2, size: 30),
                if (unread)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(width: 11, height: 11, decoration: const BoxDecoration(color: Color(0xFFFF4D4D), shape: BoxShape.circle)),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(last.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.textMuted, fontSize: 13)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: d.textMuted),
          ],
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

  // «Новый год»: пика в остролисте, золотые надписи и праздничная картинка с картами.
  List<Widget> buildFestiveHero(PokerDesign d) {
    Widget gold(String text, double size, {bool italic = false}) {
      return ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (Rect r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF2CC), Color(0xFFEAC67E), Color(0xFFB8893E)],
        ).createShader(r),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w600,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            height: 1.15,
            color: Colors.white,
          ),
        ),
      );
    }

    return [
      const Center(child: FestiveImage('spade_holly', width: 236)),
      const SizedBox(height: 2),
      gold('Свой стол', 50),
      const SizedBox(height: 10),
      const Center(child: SpadeDivider(width: 230)),
      const SizedBox(height: 10),
      gold('С Новым годом!', 30, italic: true),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const FestiveImage('laurel_l', width: 28),
          const SizedBox(width: 8),
          gold(festiveYears(DateTime.now()), 24),
          const SizedBox(width: 8),
          const FestiveImage('laurel_r', width: 28),
        ],
      ),
      // Картинка во всю ширину экрана: края сами растворяются в фоне.
      LayoutBuilder(builder: (context, constraints) {
        double w = constraints.maxWidth + 44;
        return SizedBox(
          height: w * 948 / 952,
          child: OverflowBox(minWidth: w, maxWidth: w, child: FestiveImage('scene', width: w)),
        );
      }),
    ];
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
                        Appear(delayMs: 40, child: buildMoneyStrip(d, currentAccount.value!)),
                        const SizedBox(height: 10),
                        if (news.isNotEmpty) ...[
                          Appear(delayMs: 60, child: buildNewsCard(d, currentAccount.value!)),
                          const SizedBox(height: 10),
                        ],
                        Appear(delayMs: 80, child: BonusCard(account: currentAccount.value!, compact: true, autoClaim: true)),
                        const SizedBox(height: 18),
                      ],
                      if (d.festive)
                        ...buildFestiveHero(d)
                      else ...[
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
                        DeckSkin(skin: currentAccount.value?.deck ?? 'classic', child: const HeroCards()),
                      ],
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
                  icon: Icon(Icons.settings_outlined, color: d.text, size: 28, shadows: d.festive ? festiveShadows : null),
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


// Награда за вход: 7 дней подряд, сегодняшний день выделен.
class DailyRewardDialog extends StatelessWidget {
  final int day;
  final int amount;
  final List<int> rewards;

  const DailyRewardDialog({super.key, required this.day, required this.amount, required this.rewards});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : (d.lightActionBar ? const Color(0xFFFFD54A) : d.accent);
    return AlertDialog(
      title: const Text('Награда за вход', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Appear(
            fromScale: 0.4,
            durationMs: 700,
            child: Text('+${formatChips(amount)}', style: TextStyle(color: accent, fontSize: 40, fontWeight: FontWeight.w900)),
          ),
          Text('фишек — день ${day + 1} из ${rewards.length}', style: TextStyle(color: d.textMuted, fontSize: 15)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (int i = 0; i < rewards.length; i++)
                Appear(
                  delayMs: 150 + i * 70,
                  child: Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: i == day ? accent.withAlpha(50) : (i < day ? const Color(0x22FFFFFF) : d.background.withAlpha(120)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: i == day ? accent : d.surfaceBorder, width: i == day ? 2 : 1),
                    ),
                    child: Column(
                      children: [
                        Text('День ${i + 1}', style: TextStyle(color: d.textMuted, fontSize: 11)),
                        const SizedBox(height: 2),
                        i < day
                            ? const Icon(Icons.check_circle_rounded, color: Color(0xFF7CE38B), size: 20)
                            : Icon(Icons.toll_rounded, color: i == rewards.length - 1 ? const Color(0xFFFFC45C) : d.text, size: 20),
                        Text(formatChips(rewards[i]), style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Заходите каждый день: пропуск — и серия начнётся заново.', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 13)),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Забрать'))],
    );
  }
}
