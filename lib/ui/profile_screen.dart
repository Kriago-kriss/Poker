import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import 'design.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'widgets.dart';

String _formatDuration(Duration d) {
  int h = d.inHours;
  int m = d.inMinutes % 60;
  int s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

// Фишки на счету и бонус раз в 4 часа. Время идёт по часам сервера и тогда,
// когда игра закрыта; с autoClaim бонус забирается сам, как только зашли в игру.
class BonusCard extends StatefulWidget {
  final AccountInfo account;
  final bool compact;
  final bool autoClaim;

  const BonusCard({super.key, required this.account, this.compact = false, this.autoClaim = false});

  @override
  State<BonusCard> createState() => _BonusCardState();
}

class _BonusCardState extends State<BonusCard> {
  Timer? ticker;
  bool busy = false;
  int burst = 0; // номер анимации «+10 000»

  bool autoTried = false;

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Экран не виден (другая вкладка или открыт стол) - не перерисовываем.
      if (!mounted || !TickerMode.of(context)) {
        return;
      }
      if (!widget.account.bonusAvailable()) {
        autoTried = false;
        setState(() {});
      } else {
        maybeAutoClaim();
      }
    });
    maybeAutoClaim();
  }

  @override
  void didUpdateWidget(covariant BonusCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.account.bonusAvailable()) {
      autoTried = false;
    }
    maybeAutoClaim();
  }

  void maybeAutoClaim() {
    if (!widget.autoClaim || autoTried || busy || !widget.account.bonusAvailable()) {
      return;
    }
    autoTried = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration time) {
      if (mounted) {
        claim(silent: true);
      }
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> claim({bool silent = false}) async {
    setState(() {
      busy = true;
    });
    AccountResult result = await accountRequest('bonus');
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
      if (result.ok) {
        burst++;
      }
    });
    if (result.ok) {
      telegramHaptic('heavy');
      if (silent) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Бонус +${formatChips(result.claimed)} фишек зачислен на счёт'),
        ));
      }
    } else if (!silent) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo a = widget.account;
    bool ready = a.bonusAvailable();
    Color accent = d.goldFrame ? d.accentLight : d.accent;

    Widget balance = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('На счету', style: TextStyle(color: d.textMuted, fontSize: 13)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ChipStack(width: 20, count: 2),
            const SizedBox(width: 6),
            CountUp(
              value: a.balance,
              format: formatChips,
              style: TextStyle(color: d.text, fontSize: widget.compact ? 22 : 26, fontWeight: FontWeight.w900),
            ),
          ],
        ),
        if (a.atTables > 0)
          Text('ещё ${formatChips(a.atTables)} за столами', style: TextStyle(color: d.textMuted, fontSize: 12)),
      ],
    );

    Widget button;
    if (ready) {
      button = Pulse(
        builder: (context, t) {
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: accent.withAlpha((60 + 80 * t).round()), blurRadius: 10 + 8 * t)],
            ),
            child: AccentButton(
              label: busy ? '…' : '+${formatChips(a.bonusAmount)}',
              icon: Icons.card_giftcard_rounded,
              height: 48,
              fontSize: 17,
              onPressed: busy ? null : claim,
            ),
          );
        },
      );
    } else {
      button = Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: d.surfaceBorder),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Бонус через', style: TextStyle(color: d.textMuted, fontSize: 11)),
            Text(
              _formatDuration(a.bonusLeft()),
              style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      );
    }

    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            children: [
              Expanded(child: balance),
              const SizedBox(width: 10),
              SizedBox(width: 136, child: button),
            ],
          ),
          if (burst > 0)
            Positioned(
              right: 20,
              top: -6,
              child: _FloatUp(
                key: ValueKey<int>(burst),
                child: Text(
                  '+${formatChips(a.bonusAmount)}',
                  style: TextStyle(color: accent, fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// Надпись всплывает вверх и тает.
class _FloatUp extends StatefulWidget {
  final Widget child;

  const _FloatUp({super.key, required this.child});

  @override
  State<_FloatUp> createState() => _FloatUpState();
}

class _FloatUpState extends State<_FloatUp> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        double t = controller.value;
        return IgnorePointer(
          child: Opacity(
            opacity: t < 0.7 ? 1 : (1 - (t - 0.7) / 0.3),
            child: Transform.translate(
              offset: Offset(0, -46 * Curves.easeOutCubic.transform(t)),
              child: Transform.scale(scale: 0.8 + 0.4 * Curves.elasticOut.transform(t.clamp(0, 1)), child: child),
            ),
          ),
        );
      },
    );
  }
}

// Шкала до следующего звания.
class LevelProgress extends StatelessWidget {
  final AccountInfo account;

  const LevelProgress({super.key, required this.account});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    RankStyle style = rankStyles[account.rank.clamp(0, rankStyles.length - 1)];
    String label;
    if (account.nextXp == null) {
      label = 'Высшее звание!';
    } else {
      label = 'до следующего звания: ${formatChips(account.nextXp! - account.xp)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: account.levelProgress()),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) {
            return Container(
              height: 10,
              decoration: BoxDecoration(
                color: const Color(0x33FFFFFF),
                borderRadius: BorderRadius.circular(5),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    gradient: LinearGradient(colors: [style.light, style.dark]),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: d.textMuted, fontSize: 12)),
      ],
    );
  }
}

// Профиль: звание, статистика, аватарка и рамка.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool saving = false;

  @override
  void initState() {
    super.initState();
    currentAccount.addListener(onAccount);
    currentCatalog.addListener(onAccount);
    accountRequest('get');
    loadCatalog();
  }

  @override
  void dispose() {
    currentAccount.removeListener(onAccount);
    currentCatalog.removeListener(onAccount);
    super.dispose();
  }

  void onAccount() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> save(Map<String, dynamic> change) async {
    setState(() {
      saving = true;
    });
    AccountResult result = await accountRequest('profile', change);
    if (!mounted) {
      return;
    }
    setState(() {
      saving = false;
    });
    if (result.ok) {
      telegramHaptic('light');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error)));
    }
  }

  Widget sectionTitle(PokerDesign d, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Text(text, style: TextStyle(color: d.text, fontSize: 19, fontWeight: FontWeight.w800)),
    );
  }

  Widget statTile(PokerDesign d, String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: d.goldFrame ? const Color(0x33000000) : d.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: d.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: d.textMuted, fontSize: 12)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(color: color ?? d.text, fontSize: 20, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? a = currentAccount.value;
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    Widget body;
    if (a == null) {
      body = Center(child: CircularProgressIndicator(color: d.accent));
    } else {
      int winRate = a.hands == 0 ? 0 : (a.wins * 100 / a.hands).round();
      List<Widget> items = [
        Appear(
          child: Panel(
            child: Column(
              children: [
                Hero(tag: 'my-avatar', child: AvatarView(spec: a.avatar, name: a.name, size: 110, frame: a.frame)),
                const SizedBox(height: 10),
                Text(a.name, style: TextStyle(color: d.text, fontSize: 24, fontWeight: FontWeight.w900)),
                if (a.titleText.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  TitleChip(text: a.titleText, fontSize: 13, special: isSpecialTitleText(a.titleText), color: a.titleColor),
                ],
                if (a.pid > 0)
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: '${a.pid}'));
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ID ${a.pid} скопирован')));
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('ID ${a.pid}', style: TextStyle(color: d.textMuted, fontSize: 14, fontWeight: FontWeight.w700)),
                          const SizedBox(width: 4),
                          Icon(Icons.copy_rounded, size: 14, color: d.textMuted),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RankBadge(level: a.level, size: 34),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(rankTitle(a.level), style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800)),
                          Text(
                            '${rankStyles[a.rank].name} ранг · уровень ${a.level} из $maxLevel',
                            style: TextStyle(color: d.textMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LevelProgress(account: a),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Appear(delayMs: 60, child: BonusCard(account: a)),
        sectionTitle(d, 'Статистика'),
        Appear(
          delayMs: 120,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.45,
            children: [
              statTile(d, 'Раздач', formatChips(a.hands)),
              statTile(d, 'Побед', '${formatChips(a.wins)} · $winRate%'),
              statTile(d, 'Итог', '${a.net > 0 ? '+' : ''}${formatChips(a.net)}',
                  color: a.net > 0 ? accent : (a.net < 0 ? const Color(0xFFFF6B6B) : null)),
              statTile(d, 'Выиграно', formatChips(a.won), color: accent),
              statTile(d, 'Проиграно', formatChips(a.lost), color: const Color(0xFFFF8A80)),
              statTile(d, 'Опыт звания', formatChips(a.xp)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Звание растёт от чистого выигрыша — выигранные фишки минус проигранные '
            '(считается лучший результат, проигрыш звание не отнимает). '
            'Игра с ботами идёт в раздачи и победы, но не в звание.',
            style: TextStyle(color: d.textMuted, fontSize: 12),
          ),
        ),
        const SizedBox(height: 10),
        SecondaryButton(
          label: 'Все звания',
          icon: Icons.military_tech_outlined,
          height: 50,
          fontSize: 17,
          onPressed: () {
            Navigator.of(context).push(MaterialPageRoute(builder: (context) => RanksScreen(level: a.level)));
          },
        ),
        sectionTitle(d, 'Аватарка'),
        buildAvatarPicker(d, a),
        sectionTitle(d, 'Рамка'),
        buildFramePicker(d, a),
        sectionTitle(d, 'Приписка'),
        buildTitlePicker(d, a),
        const SizedBox(height: 24),
      ];
      body = ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: items);
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Профиль'),
        actions: [
          if (saving)
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: d.accent)),
            ),
        ],
      ),
      body: ScreenBackground(child: SafeArea(child: body)),
    );
  }

  Widget pickTile(PokerDesign d, {required bool selected, required Widget child, required VoidCallback? onTap}) {
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? accent : Colors.transparent, width: 2.5),
          color: selected ? accent.withAlpha(30) : null,
        ),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 250),
          scale: selected ? 1.0 : 0.92,
          child: child,
        ),
      ),
    );
  }

  // Фото из галереи: телефон сам уменьшает его до 320×320.
  Future<void> pickPhoto() async {
    String? data = await pickImageDataUrl(320);
    if (data == null || !mounted) {
      return;
    }
    if (data == 'error') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не получилось открыть фото')));
      return;
    }
    setState(() {
      saving = true;
    });
    AccountResult result = await accountRequest('photo', {'photo': data});
    if (!mounted) {
      return;
    }
    setState(() {
      saving = false;
    });
    if (result.ok) {
      telegramHaptic('medium');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error)));
    }
  }

  Widget buildAvatarPicker(PokerDesign d, AccountInfo a) {
    List<Widget> tiles = [];
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    tiles.add(pickTile(
      d,
      selected: false,
      onTap: saving ? null : pickPhoto,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent, width: 2),
          color: accent.withAlpha(25),
        ),
        child: Icon(Icons.add_a_photo_outlined, color: accent, size: 24),
      ),
    ));
    if (a.customPhoto.isNotEmpty) {
      tiles.add(pickTile(
        d,
        selected: a.avatarChoice == 'photo',
        onTap: () => save({'avatar': 'photo'}),
        child: AvatarView(spec: a.customPhoto, name: a.name, size: 56),
      ));
    }
    if (a.hasPhoto) {
      bool selected = a.avatarChoice == 'tg' || a.avatarChoice.isEmpty;
      tiles.add(pickTile(
        d,
        selected: selected,
        onTap: () => save({'avatar': 'tg'}),
        child: AvatarView(spec: 'api/avatar?u=${a.id}', name: a.name, size: 56),
      ));
    }
    // Аватарки администратора: общие - у всех, особые - из кейсов и промокодов.
    for (AvatarItem item in currentCatalog.value.avatars) {
      bool owned = item.free || a.avatars.contains(item.id);
      String spec = 'av:${item.id}';
      tiles.add(pickTile(
        d,
        selected: a.avatarChoice == spec,
        onTap: owned
            ? () => save({'avatar': spec})
            : () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Аватарка «${item.name}» — из кейса или по промокоду'))),
        child: Stack(
          alignment: Alignment.center,
          children: [
            AvatarView(spec: item.url, name: item.name, size: 56, dimmed: !owned),
            if (!owned) Icon(Icons.lock_rounded, color: d.text, size: 20),
          ],
        ),
      ));
    }
    for (int i = 0; i < avatarIcons.length; i++) {
      String spec = 'icon:$i';
      tiles.add(pickTile(
        d,
        selected: a.avatarChoice == spec || (!a.hasPhoto && a.avatarChoice.isEmpty && a.avatar == spec),
        onTap: () => save({'avatar': spec}),
        child: AvatarView(spec: spec, name: a.name, size: 56),
      ));
    }
    return Wrap(spacing: 4, runSpacing: 4, children: tiles);
  }

  Widget buildFramePicker(PokerDesign d, AccountInfo a) {
    List<Widget> tiles = [];
    List<FrameInfo> frames = [...allFrames, for (FrameItem c in currentCatalog.value.frames) FrameInfo(c.id, c.name, 1, grant: true)];
    for (FrameInfo f in frames) {
      bool owned = !f.grant || a.frames.contains(f.id);
      // Особые рамки, которых нет, не показываем вперемешку - только замком в конце.
      bool locked = !owned || a.level < f.minLevel;
      Widget preview = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              AvatarView(spec: a.avatar, name: a.name, size: 60, frame: f.id, dimmed: locked),
              if (locked) Icon(Icons.lock_rounded, color: d.text, size: 22),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 70,
            child: Text(
              !owned ? '${f.title}\nкейс/промокод' : (locked ? 'с ${f.minLevel} ур.' : f.title),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(color: locked ? d.textMuted : d.text, fontSize: 11, height: 1.1),
            ),
          ),
        ],
      );
      tiles.add(pickTile(
        d,
        selected: a.frame == f.id,
        onTap: locked
            ? () {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(!owned
                      ? 'Рамку «${f.title}» можно получить только по промокоду'
                      : 'Рамка откроется на уровне ${f.minLevel}: ${rankFullTitle(f.minLevel)}'),
                ));
              }
            : () => save({'frame': f.id}),
        child: preview,
      ));
    }
    return Wrap(spacing: 4, runSpacing: 8, children: tiles);
  }

  // Приписки: особые (по промокоду) и достижения.
  Widget buildTitlePicker(PokerDesign d, AccountInfo a) {
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    Widget option(String id, Widget label, {bool locked = false, String hint = ''}) {
      bool selected = a.title == id;
      return GestureDetector(
        onTap: locked
            ? () {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hint)));
              }
            : () => save({'title': id}),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? accent : Colors.transparent, width: 2),
            color: selected ? accent.withAlpha(30) : null,
          ),
          child: Opacity(opacity: locked ? 0.45 : 1, child: label),
        ),
      );
    }

    List<Widget> special = [
      option('', Text('Без приписки', style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w700))),
      for (TitleItem t in currentCatalog.value.titles)
        if (a.titles.contains(t.id)) option(t.id, TitleChip(text: t.text, fontSize: 13, special: true, color: t.color)),
    ];
    List<Widget> achievements = [];
    for (AchievementInfo ach in a.achievements) {
      achievements.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: option(
          ach.id,
          Row(
            children: [
              Icon(
                ach.unlocked ? Icons.emoji_events_rounded : Icons.lock_outline_rounded,
                color: ach.unlocked ? const Color(0xFFFFC45C) : d.textMuted,
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TitleChip(text: ach.text, fontSize: 13),
                    const SizedBox(height: 3),
                    Text(ach.desc, style: TextStyle(color: d.textMuted, fontSize: 12)),
                    if (!ach.unlocked && ach.goal > 1) ...[
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: (ach.value / ach.goal).clamp(0.0, 1.0),
                          minHeight: 5,
                          color: accent,
                          backgroundColor: const Color(0x33FFFFFF),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!ach.unlocked && ach.goal > 1)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text('${formatChips(ach.value)}/${formatChips(ach.goal)}', style: TextStyle(color: d.textMuted, fontSize: 12)),
                ),
            ],
          ),
          locked: !ach.unlocked,
          hint: 'Достижение «${ach.text}»: ${ach.desc.toLowerCase()}',
        ),
      ));
    }
    int unlocked = a.achievements.where((x) => x.unlocked).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: special),
        if (a.titles.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
            child: Text('Особые приписки выдаются по промокоду.', style: TextStyle(color: d.textMuted, fontSize: 12)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(
            'Достижения · $unlocked из ${a.achievements.length}',
            style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        Panel(padding: const EdgeInsets.all(8), child: Column(children: achievements)),
      ],
    );
  }
}

// Все звания: 10 рангов по 20 званий и сколько фишек нужно.
class RanksScreen extends StatelessWidget {
  final int level;

  const RanksScreen({super.key, required this.level});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    int myRank = rankOfLevel(level);
    List<Widget> sections = [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Text(
          '10 рангов по 20 званий. Нужен чистый выигрыш: выигранные фишки минус проигранные. '
          'Высшее звание — 10 млн фишек, это 1000 бонусов, то есть не меньше 4000 часов.',
          style: TextStyle(color: d.textMuted, fontSize: 13),
        ),
      ),
    ];
    for (int r = 0; r < rankStyles.length; r++) {
      RankStyle style = rankStyles[r];
      int firstLevel = r * levelsPerRank + 1;
      List<Widget> rows = [];
      for (int s = 0; s < levelsPerRank; s++) {
        int lv = firstLevel + s;
        bool mine = lv == level;
        bool reached = lv <= level;
        rows.add(Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: mine ? accent.withAlpha(36) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              RankBadge(level: lv, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  rankTitles[s],
                  style: TextStyle(
                    color: reached ? d.text : d.textMuted,
                    fontSize: 15,
                    fontWeight: mine ? FontWeight.w900 : FontWeight.w600,
                  ),
                ),
              ),
              Text(
                formatChips(levelThreshold(lv)),
                style: TextStyle(color: reached ? d.text : d.textMuted, fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ));
      }
      sections.add(Appear(
        delayMs: 30 * r,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: d.goldFrame ? const Color(0x55000000) : d.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: r == myRank ? style.light : d.surfaceBorder, width: r == myRank ? 2 : 1),
          ),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: r == myRank,
              shape: const RoundedRectangleBorder(),
              leading: RankBadge(level: firstLevel + levelsPerRank - 1, size: 30),
              title: Text('${style.name} ранг', style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800)),
              subtitle: Text(
                'уровни $firstLevel–${firstLevel + levelsPerRank - 1} · от ${formatChips(levelThreshold(firstLevel))}',
                style: TextStyle(color: d.textMuted, fontSize: 12),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              children: rows,
            ),
          ),
        ),
      ));
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Звания')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: sections),
        ),
      ),
    );
  }
}
