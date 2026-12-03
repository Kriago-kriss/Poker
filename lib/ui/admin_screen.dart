import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import 'bank_screen.dart' show parseUsdCents;
import 'card_widget.dart';
import 'decks_screen.dart' show cardCodeAt;
import 'design.dart';
import 'motion.dart';
import 'news_screen.dart';
import 'profile_art.dart';
import 'shop_screen.dart';
import 'widgets.dart';

// Админ-панель: игроки, промокоды, кейсы, каталог (приписки, рамки, аватарки) и новости.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  @override
  void initState() {
    super.initState();
    loadCatalog();
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = adminAccent(d);
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('Админ-панель'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: accent,
            labelColor: d.text,
            unselectedLabelColor: d.textMuted,
            labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            tabs: const [
              Tab(text: 'Игроки', icon: Icon(Icons.people_alt_outlined)),
              Tab(text: 'Промокоды', icon: Icon(Icons.redeem_rounded)),
              Tab(text: 'Кейсы', icon: Icon(Icons.inventory_2_outlined)),
              Tab(text: 'Каталог', icon: Icon(Icons.palette_outlined)),
              Tab(text: 'Новости', icon: Icon(Icons.campaign_outlined)),
            ],
          ),
        ),
        body: ScreenBackground(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: kToolbarHeight + 26),
              child: const TabBarView(children: [_UsersTab(), _PromosTab(), _CasesTab(), _CatalogTab(), _NewsTab()]),
            ),
          ),
        ),
      ),
    );
  }
}

Color adminAccent(PokerDesign d) => d.goldFrame ? d.accentLight : (d.lightActionBar ? const Color(0xFFFFD54A) : d.accent);

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

String _error(Map<String, dynamic> r) => (r['error'] ?? 'Ошибка').toString();

Future<bool> confirm(BuildContext context, String title, String text, {String yes = 'Удалить'}) async {
  bool? ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(yes)),
      ],
    ),
  );
  return ok == true;
}

// Дата и время окончания (для промокодов и кейсов).
Future<int?> pickDateTime(BuildContext context, int current) async {
  DateTime now = DateTime.now();
  DateTime initial = current > now.millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(current) : now.add(const Duration(days: 7));
  DateTime? date = await showDatePicker(context: context, initialDate: initial, firstDate: now, lastDate: now.add(const Duration(days: 3650)));
  if (date == null || !context.mounted) {
    return null;
  }
  TimeOfDay? time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  if (time == null) {
    return null;
  }
  return DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch;
}

String dateTimeText(int ms) {
  if (ms <= 0) {
    return 'не выбрано';
  }
  DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
}

Widget adminSection(PokerDesign d, String title, Widget child, {String hint = ''}) {
  return Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800)),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(hint, style: TextStyle(color: d.textMuted, fontSize: 12.5)),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

Widget numberField(PokerDesign d, TextEditingController c, String label, {bool decimal = false, String prefix = ''}) {
  return TextField(
    controller: c,
    keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.number,
    inputFormatters: [decimal ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')) : FilteringTextInputFormatter.digitsOnly],
    style: TextStyle(color: d.text, fontSize: 17),
    decoration: InputDecoration(labelText: label, prefixText: prefix.isEmpty ? null : prefix),
  );
}

// Плитка, которую можно включить и выключить.
class ToggleTile extends StatelessWidget {
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  const ToggleTile({super.key, required this.selected, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = adminAccent(d);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? accent : d.surfaceBorder, width: selected ? 2.5 : 1),
          color: selected ? accent.withAlpha(30) : null,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            if (selected) Positioned(right: -2, top: -2, child: Icon(Icons.check_circle_rounded, color: accent, size: 18)),
          ],
        ),
      ),
    );
  }
}

Widget frameTile(String spec, String name, FrameInfo f, bool selected, VoidCallback? onTap, PokerDesign d) {
  return ToggleTile(
    selected: selected,
    onTap: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AvatarView(spec: spec, name: name, size: 54, frame: f.id, dimmed: !selected),
        const SizedBox(height: 3),
        SizedBox(width: 64, child: Text(f.title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.text, fontSize: 11))),
      ],
    ),
  );
}

// ------------------------------------------------------------ игроки

class _UsersTab extends StatefulWidget {
  const _UsersTab();

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  final TextEditingController search = TextEditingController();
  List<Map<String, dynamic>> users = [];
  int total = 0;
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
    });
    Map<String, dynamic> r = await adminRequest('users', {'query': search.text.trim()});
    if (!mounted) {
      return;
    }
    setState(() {
      loading = false;
      error = r['ok'] == true ? '' : _error(r);
      users = [for (Object? u in (r['users'] as List<dynamic>?) ?? const []) u as Map<String, dynamic>];
      total = jsonInt(r['total']);
    });
  }

  Future<void> open(int pid) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (context) => AdminUserScreen(pid: pid)));
    load();
  }

  String seen(int ms) {
    if (ms <= 0) {
      return '';
    }
    Duration ago = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (ago.inMinutes < 2) {
      return 'в сети недавно';
    }
    if (ago.inHours < 1) {
      return '${ago.inMinutes} мин назад';
    }
    if (ago.inDays < 1) {
      return '${ago.inHours} ч назад';
    }
    return '${ago.inDays} дн назад';
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [
      TextField(
        controller: search,
        style: TextStyle(color: d.text, fontSize: 17),
        textInputAction: TextInputAction.search,
        onSubmitted: (String value) => load(),
        decoration: InputDecoration(
          hintText: 'ID или имя игрока',
          prefixIcon: Icon(Icons.search_rounded, color: d.accent2),
          suffixIcon: IconButton(onPressed: load, icon: Icon(Icons.arrow_forward_rounded, color: d.text)),
        ),
      ),
      const SizedBox(height: 8),
    ];
    if (loading) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else if (error.isNotEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(20), child: Text(error, style: TextStyle(color: d.text))));
    } else {
      items.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Text('Найдено: $total', style: TextStyle(color: d.textMuted, fontSize: 13)),
      ));
      for (int i = 0; i < users.length; i++) {
        Map<String, dynamic> u = users[i];
        int pid = jsonInt(u['pid']);
        int level = max(1, jsonInt(u['level']));
        items.add(Appear(
          delayMs: min(i, 10) * 25,
          child: Card(
            color: d.goldFrame ? const Color(0x55000000) : d.surface,
            margin: const EdgeInsets.symmetric(vertical: 4),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: d.surfaceBorder)),
            child: ListTile(
              onTap: () => open(pid),
              leading: RankBadge(level: level, size: 34),
              title: Row(
                children: [
                  Flexible(
                    child: Text((u['name'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  if (u['isAdmin'] == true) ...[const SizedBox(width: 6), Icon(Icons.admin_panel_settings, size: 18, color: d.accent2)],
                ],
              ),
              subtitle: Text(
                'ID $pid · ${formatChips(jsonInt(u['balance']))} фишек · ${formatUsd(jsonInt(u['usd']))} · ур. $level\n${seen(jsonInt(u['lastSeen']))}',
                style: TextStyle(color: d.textMuted, fontSize: 13),
              ),
              isThreeLine: true,
              trailing: Icon(Icons.chevron_right_rounded, color: d.textMuted),
            ),
          ),
        ));
      }
    }
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: items));
  }
}

// Карточка игрока для администратора.
class AdminUserScreen extends StatefulWidget {
  final int pid;
  final AccountInfo? previewUser; // для скриншотов: игрок без запроса к серверу

  const AdminUserScreen({super.key, required this.pid, this.previewUser});

  @override
  State<AdminUserScreen> createState() => _AdminUserScreenState();
}

class _AdminUserScreenState extends State<AdminUserScreen> {
  AccountInfo? user;
  late int pid = widget.pid;
  String error = '';
  bool busy = false;
  final TextEditingController chips = TextEditingController(text: '10000');
  final TextEditingController usd = TextEditingController(text: '10');
  final TextEditingController newPid = TextEditingController();
  final TextEditingController hands = TextEditingController();
  final TextEditingController wins = TextEditingController();
  final TextEditingController won = TextEditingController();
  final TextEditingController lost = TextEditingController();
  double level = 1;

  @override
  void initState() {
    super.initState();
    currentCatalog.addListener(refresh);
    if (widget.previewUser != null) {
      user = widget.previewUser;
      fill(user!);
    } else {
      run('user', {});
    }
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    currentCatalog.removeListener(refresh);
    for (TextEditingController c in [chips, usd, newPid, hands, wins, won, lost]) {
      c.dispose();
    }
    super.dispose();
  }

  void fill(AccountInfo u) {
    hands.text = '${u.hands}';
    wins.text = '${u.wins}';
    won.text = '${u.won}';
    lost.text = '${u.lost}';
    newPid.text = '${u.pid}';
    level = u.level.toDouble();
  }

  // Действие админки над этим игроком; ответ - обновлённый игрок.
  Future<void> run(String action, Map<String, dynamic> extra, {String done = ''}) async {
    setState(() {
      busy = true;
    });
    Map<String, dynamic> r = await adminRequest(action, {'pid': pid, ...extra});
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
      if (r['ok'] == true && r['user'] is Map<String, dynamic>) {
        user = AccountInfo.fromJson(r['user'] as Map<String, dynamic>);
        pid = user!.pid;
        fill(user!);
        error = '';
      } else if (user == null) {
        error = _error(r);
      }
    });
    if (r['ok'] != true && user != null) {
      _toast(context, _error(r));
    } else if (r['ok'] == true && done.isNotEmpty) {
      telegramHaptic('light');
      _toast(context, done);
    }
  }

  void changeChips(int sign) {
    int amount = int.tryParse(chips.text.replaceAll(' ', '')) ?? 0;
    if (amount <= 0) {
      _toast(context, 'Введите количество фишек');
      return;
    }
    run('chips', {'amount': amount * sign}, done: sign > 0 ? 'Выдано ${formatChips(amount)}' : 'Забрано ${formatChips(amount)}');
  }

  void changeUsd(int sign) {
    int? cents = parseUsdCents(usd.text);
    if (cents == null) {
      _toast(context, 'Введите сумму в долларах');
      return;
    }
    run('usd', {'cents': cents * sign}, done: sign > 0 ? 'Выдано ${formatUsd(cents)}' : 'Забрано ${formatUsd(cents)}');
  }

  void saveStats() {
    int? parse(TextEditingController c) => int.tryParse(c.text.replaceAll(' ', ''));
    run('stats', {'hands': parse(hands), 'wins': parse(wins), 'won': parse(won), 'lost': parse(lost)}, done: 'Статистика сохранена');
  }

  Future<void> deleteUser() async {
    AccountInfo? u = user;
    if (u == null) {
      return;
    }
    if (!await confirm(context, 'Удалить аккаунт ${u.name}?', 'ID ${u.pid}. Фишки, доллары, звание и коллекция пропадут насовсем.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('deleteUser', {'pid': pid});
    if (!mounted) {
      return;
    }
    if (r['ok'] == true) {
      _toast(context, 'Аккаунт удалён');
      Navigator.of(context).pop();
    } else {
      _toast(context, _error(r));
    }
  }

  Future<void> pickCards(DeckInfo deck) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _CardPickerDialog(deck: deck, onToggle: (String code, bool give) async {
        await run('cards', {'deck': deck.id, 'cards': [code], 'give': give});
        return user?.deckById(deck.id);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = adminAccent(d);
    AccountInfo? u = user;
    CatalogInfo cat = currentCatalog.value;
    Widget body;
    if (u == null) {
      body = Center(child: error.isNotEmpty ? Text(error, style: TextStyle(color: d.text, fontSize: 17)) : CircularProgressIndicator(color: d.accent));
    } else {
      int lv = level.round();
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Appear(
            child: Panel(
              child: Row(
                children: [
                  AvatarView(spec: u.avatar, name: u.name, size: 72, frame: u.frame),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(u.name, style: TextStyle(color: d.text, fontSize: 21, fontWeight: FontWeight.w900)),
                        if (u.titleText.isNotEmpty) ...[const SizedBox(height: 3), TitleChip(text: u.titleText, color: u.titleColor)],
                        const SizedBox(height: 4),
                        Text('ID ${u.pid}${u.isAdmin ? ' · админ' : ''}', style: TextStyle(color: d.textMuted, fontSize: 14)),
                        Text('${rankTitle(u.level)} · ур. ${u.level}', style: TextStyle(color: d.textMuted, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(
                          '${formatChips(u.balance)} фишек · ${formatUsd(u.usd)} · накоплено ${formatUsd(u.savings)}',
                          style: TextStyle(color: d.text, fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          adminSection(
            d,
            'Фишки',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                numberField(d, chips, 'Сколько фишек'),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: AccentButton(label: 'Выдать', icon: Icons.add_rounded, height: 48, fontSize: 16, onPressed: busy ? null : () => changeChips(1))),
                  const SizedBox(width: 10),
                  Expanded(child: SecondaryButton(label: 'Забрать', icon: Icons.remove_rounded, height: 48, fontSize: 16, onPressed: busy ? null : () => changeChips(-1))),
                ]),
              ],
            ),
          ),
          adminSection(
            d,
            'Доллары',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                numberField(d, usd, 'Сколько долларов', decimal: true, prefix: '\$ '),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: AccentButton(label: 'Выдать', icon: Icons.add_rounded, height: 48, fontSize: 16, onPressed: busy ? null : () => changeUsd(1))),
                  const SizedBox(width: 10),
                  Expanded(child: SecondaryButton(label: 'Забрать', icon: Icons.remove_rounded, height: 48, fontSize: 16, onPressed: busy ? null : () => changeUsd(-1))),
                ]),
              ],
            ),
          ),
          adminSection(
            d,
            'Звание',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  RankBadge(level: lv, size: 30),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${rankFullTitle(lv)} · уровень $lv', style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w700))),
                ]),
                Slider(
                  value: level,
                  min: 1,
                  max: maxLevel.toDouble(),
                  divisions: maxLevel - 1,
                  activeColor: accent,
                  label: '$lv',
                  onChanged: (double v) => setState(() => level = v),
                ),
                Row(children: [
                  IconButton(onPressed: () => setState(() => level = max(1, level - 1)), icon: Icon(Icons.remove_circle_outline, color: d.text)),
                  Expanded(child: AccentButton(label: 'Поставить уровень $lv', height: 46, fontSize: 15, onPressed: busy ? null : () => run('level', {'level': lv}, done: 'Уровень $lv'))),
                  IconButton(onPressed: () => setState(() => level = min(maxLevel.toDouble(), level + 1)), icon: Icon(Icons.add_circle_outline, color: d.text)),
                ]),
              ],
            ),
          ),
          adminSection(
            d,
            'Статистика',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [Expanded(child: numberField(d, hands, 'Раздач')), const SizedBox(width: 10), Expanded(child: numberField(d, wins, 'Побед'))]),
                const SizedBox(height: 8),
                Row(children: [Expanded(child: numberField(d, won, 'Выиграно')), const SizedBox(width: 10), Expanded(child: numberField(d, lost, 'Проиграно'))]),
                const SizedBox(height: 10),
                SecondaryButton(label: 'Сохранить статистику', icon: Icons.save_outlined, height: 48, fontSize: 16, onPressed: busy ? null : saveStats),
              ],
            ),
          ),
          adminSection(
            d,
            'Рамки',
            Wrap(spacing: 6, runSpacing: 10, children: [
              for (FrameInfo f in allGrantFrames())
                frameTile(u.avatar, u.name, f, u.frames.contains(f.id), busy ? null : () {
                  bool give = !u.frames.contains(f.id);
                  run('frame', {'frame': f.id, 'give': give}, done: give ? 'Рамка «${f.title}» выдана' : 'Рамка «${f.title}» забрана');
                }, d),
            ]),
          ),
          adminSection(
            d,
            'Приписки',
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (TitleItem t in cat.titles)
                ToggleTile(
                  selected: u.titles.contains(t.id),
                  onTap: busy
                      ? null
                      : () {
                          bool give = !u.titles.contains(t.id);
                          run('title', {'title': t.id, 'give': give}, done: give ? '«${t.text}» выдана' : '«${t.text}» забрана');
                        },
                  child: TitleChip(text: t.text, fontSize: 13, color: t.color),
                ),
            ]),
          ),
          if (cat.avatars.any((x) => !x.free))
            adminSection(
              d,
              'Аватарки',
              Wrap(spacing: 6, runSpacing: 8, children: [
                for (AvatarItem a in cat.avatars.where((x) => !x.free))
                  ToggleTile(
                    selected: u.avatars.contains(a.id),
                    onTap: busy
                        ? null
                        : () {
                            bool give = !u.avatars.contains(a.id);
                            run('avatar', {'avatar': a.id, 'give': give}, done: give ? 'Аватарка выдана' : 'Аватарка забрана');
                          },
                    child: AvatarView(spec: a.url, name: a.name, size: 52),
                  ),
              ]),
            ),
          adminSection(
            d,
            'Достижения',
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (AchievementInfo a in u.achievements)
                ToggleTile(
                  selected: a.unlocked,
                  onTap: busy
                      ? null
                      : () => run('achievement', {'achievement': a.id, 'give': !a.unlocked}, done: !a.unlocked ? '«${a.text}» выдано' : '«${a.text}» забрано'),
                  child: TitleChip(text: a.text, fontSize: 13),
                ),
            ]),
            hint: 'Забранное достижение само больше не откроется.',
          ),
          adminSection(
            d,
            'Колоды',
            Column(children: [
              for (DeckInfo deck in u.decks.where((x) => !x.free))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    SizedBox(width: 44, child: CardFace(code: 'As', width: 40, skin: deck.id)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(deck.name, style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w800)),
                        Text('${deck.count}/52${deck.built ? ' · собрана' : ''}', style: TextStyle(color: d.textMuted, fontSize: 13)),
                      ]),
                    ),
                    IconButton(tooltip: 'Выдать все карты', onPressed: busy ? null : () => run('cards', {'deck': deck.id, 'cards': 'all', 'give': true}, done: 'Все карты выданы'), icon: const Icon(Icons.library_add_rounded)),
                    IconButton(tooltip: 'Забрать все карты', onPressed: busy ? null : () => run('cards', {'deck': deck.id, 'cards': 'all', 'give': false}, done: 'Все карты забраны'), icon: const Icon(Icons.layers_clear_rounded)),
                    IconButton(tooltip: 'По карточкам', onPressed: busy ? null : () => pickCards(deck), icon: const Icon(Icons.grid_view_rounded)),
                  ]),
                ),
            ]),
          ),
          adminSection(
            d,
            'ID игрока',
            Row(children: [
              Expanded(child: numberField(d, newPid, 'Новый ID')),
              const SizedBox(width: 10),
              SizedBox(
                width: 130,
                child: AccentButton(label: 'Сменить', height: 50, fontSize: 16, onPressed: busy ? null : () => run('pid', {'newPid': int.tryParse(newPid.text) ?? 0}, done: 'ID изменён')),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          PokerButton(
            label: 'Удалить аккаунт',
            icon: Icons.delete_forever_rounded,
            height: 50,
            fontSize: 16,
            background: const Color(0x33FF4D4D),
            foreground: const Color(0xFFFF6B6B),
            borderColor: const Color(0xFFFF6B6B),
            onPressed: busy ? null : deleteUser,
          ),
        ],
      );
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(u == null ? 'Игрок' : 'ID ${u.pid}'),
        actions: [
          if (busy)
            Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: d.accent))),
        ],
      ),
      body: ScreenBackground(child: SafeArea(child: body)),
    );
  }
}

// Выдать или забрать карты колоды по одной.
class _CardPickerDialog extends StatefulWidget {
  final DeckInfo deck;
  final Future<DeckInfo?> Function(String code, bool give) onToggle;

  const _CardPickerDialog({required this.deck, required this.onToggle});

  @override
  State<_CardPickerDialog> createState() => _CardPickerDialogState();
}

class _CardPickerDialogState extends State<_CardPickerDialog> {
  late DeckInfo deck = widget.deck;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return AlertDialog(
      title: Text('${deck.name} · ${deck.count}/52'),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (int i = 0; i < 52; i++)
              GestureDetector(
                onTap: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        DeckInfo? next = await widget.onToggle(cardCodeAt(i), !deck.has(i));
                        if (mounted) {
                          setState(() {
                            busy = false;
                            if (next != null) {
                              deck = next;
                            }
                          });
                        }
                      },
                child: Opacity(opacity: deck.has(i) ? 1 : 0.25, child: CardFace(code: cardCodeAt(i), width: 38, skin: deck.id)),
              ),
          ]),
        ),
      ),
      actions: [
        Text('Нажмите на карту: выдать / забрать', style: TextStyle(color: d.textMuted, fontSize: 12)),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Готово')),
      ],
    );
  }
}

// ------------------------------------------------------------ промокоды

class _PromosTab extends StatefulWidget {
  const _PromosTab();

  @override
  State<_PromosTab> createState() => _PromosTabState();
}

class _PromosTabState extends State<_PromosTab> {
  List<Map<String, dynamic>> promos = [];
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  void apply(Map<String, dynamic> r) {
    setState(() {
      loading = false;
      error = r['ok'] == true ? '' : _error(r);
      promos = [for (Object? p in (r['promos'] as List<dynamic>?) ?? const []) p as Map<String, dynamic>];
    });
  }

  Future<void> load() async {
    setState(() => loading = true);
    Map<String, dynamic> r = await adminRequest('promos');
    if (mounted) {
      apply(r);
    }
  }

  Future<void> edit([Map<String, dynamic>? promo]) async {
    bool? saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (context) => PromoEditScreen(promo: promo)));
    if (saved == true) {
      load();
    }
  }

  Future<void> delete(String code) async {
    if (!await confirm(context, 'Удалить $code?', 'Промокод перестанет работать.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('promoDelete', {'code': code});
    if (mounted) {
      apply(r);
      _toast(context, r['ok'] == true ? 'Промокод удалён' : _error(r));
    }
  }

  String rewards(Map<String, dynamic> p) {
    CatalogInfo cat = currentCatalog.value;
    List<String> parts = [];
    if (jsonInt(p['chips']) > 0) {
      parts.add('${formatChips(jsonInt(p['chips']))} фишек');
    }
    if (jsonInt(p['usd']) > 0) {
      parts.add(formatUsd(jsonInt(p['usd'])));
    }
    for (String f in jsonStrings(p['frames'])) {
      parts.add('рамка «${frameTitle(f)}»');
    }
    for (String t in jsonStrings(p['titles'])) {
      parts.add('«${cat.title(t)?.text ?? t}»');
    }
    for (String a in jsonStrings(p['avatars'])) {
      parts.add('аватарка «${cat.avatar(a)?.name ?? a}»');
    }
    for (String id in jsonStrings(p['designs'])) {
      parts.add('оформление «${designById(id).title}»');
    }
    for (String id in jsonStrings(p['decks'])) {
      parts.add('колода «${deckNames[id] ?? id}»');
    }
    return parts.join(', ');
  }

  String modeText(Map<String, dynamic> p) {
    switch ((p['mode'] ?? 'uses').toString()) {
      case 'until':
        return 'до ${dateTimeText(jsonInt(p['until']))}';
      case 'forever':
        return 'бессрочный';
      default:
        return 'осталось ${jsonInt(p['uses'])}';
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [
      AccentButton(label: 'Создать промокод', icon: Icons.add_rounded, height: 52, fontSize: 17, onPressed: () => edit()),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Каждый аккаунт может ввести один и тот же промокод только один раз. По числу использований — удаляется, когда они кончатся; по времени — когда выйдет срок.',
          style: TextStyle(color: d.textMuted, fontSize: 13),
        ),
      ),
      const SizedBox(height: 8),
    ];
    if (loading) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else if (error.isNotEmpty) {
      items.add(Text(error, style: TextStyle(color: d.text)));
    } else if (promos.isEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(24), child: Text('Промокодов пока нет', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 16))));
    }
    for (int i = 0; i < promos.length && !loading; i++) {
      Map<String, dynamic> p = promos[i];
      String code = (p['code'] ?? '').toString();
      items.add(Appear(
        delayMs: min(i, 10) * 25,
        child: Card(
          color: d.goldFrame ? const Color(0x55000000) : d.surface,
          margin: const EdgeInsets.symmetric(vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: d.surfaceBorder)),
          child: ListTile(
            onTap: () => edit(p),
            leading: Icon(Icons.confirmation_number_outlined, color: d.accent2, size: 30),
            title: Text(code, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 1)),
            subtitle: Text('${modeText(p)} · ввели ${jsonInt(p['used'])}\n${rewards(p)}', style: TextStyle(color: d.textMuted, fontSize: 13)),
            isThreeLine: true,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  _toast(context, 'Скопировано: $code');
                },
                icon: Icon(Icons.copy_rounded, color: d.textMuted),
              ),
              IconButton(onPressed: () => delete(code), icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B))),
            ]),
          ),
        ),
      ));
    }
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: items));
  }
}

// Выбор наград: рамки, приписки, аватарки (общий кусок для промокода).
class RewardPicker extends StatelessWidget {
  final Set<String> frames;
  final Set<String> titles;
  final Set<String> avatars;
  final Set<String>? designs; // секретные оформления (только в промокодах)
  final Set<String>? decks; // колоды целиком (только в промокодах)
  final VoidCallback onChanged;

  const RewardPicker({
    super.key,
    required this.frames,
    required this.titles,
    required this.avatars,
    this.designs,
    this.decks,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    CatalogInfo cat = currentCatalog.value;
    void flip(Set<String> set, String id) {
      if (!set.remove(id)) {
        set.add(id);
      }
      onChanged();
    }

    Set<String>? designSet = designs;
    Set<String>? deckSet = decks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (deckSet != null)
          adminSection(
            d,
            'Колоды целиком',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (MapEntry<String, String> e in deckNames.entries)
                if (e.key != 'classic')
                  _PromoDeckTile(deck: e.key, name: e.value, selected: deckSet.contains(e.key), onTap: () => flip(deckSet, e.key)),
            ]),
          ),
        if (designSet != null)
          adminSection(
            d,
            'Секретное оформление',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (PokerDesign design in allDesigns.where((x) => x.secret))
                _SecretDesignTile(design: design, selected: designSet.contains(design.id), onTap: () => flip(designSet, design.id)),
            ]),
          ),
        adminSection(
          d,
          'Рамки',
          Wrap(spacing: 6, runSpacing: 10, children: [
            for (FrameInfo f in allGrantFrames()) frameTile('icon:${f.id.hashCode.abs() % avatarIcons.length}', '', f, frames.contains(f.id), () => flip(frames, f.id), d),
          ]),
        ),
        adminSection(
          d,
          'Приписки',
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (TitleItem t in cat.titles) ToggleTile(selected: titles.contains(t.id), onTap: () => flip(titles, t.id), child: TitleChip(text: t.text, fontSize: 13, color: t.color)),
          ]),
        ),
        if (cat.avatars.isNotEmpty)
          adminSection(
            d,
            'Аватарки',
            Wrap(spacing: 6, runSpacing: 8, children: [
              for (AvatarItem a in cat.avatars) ToggleTile(selected: avatars.contains(a.id), onTap: () => flip(avatars, a.id), child: AvatarView(spec: a.url, name: a.name, size: 50)),
            ]),
          ),
      ],
    );
  }
}

// Колода в промокоде: две карты этой колоды, название и переключатель.
class _PromoDeckTile extends StatelessWidget {
  final String deck;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  const _PromoDeckTile({required this.deck, required this.name, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: selected ? d.accent.withAlpha(36) : const Color(0x00000000),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? d.accent : d.surfaceBorder, width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 62,
                height: 50,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(left: 0, top: 4, child: Transform.rotate(angle: -0.18, child: CardBack(width: 32, skin: deck))),
                    Positioned(left: 22, top: 2, child: Transform.rotate(angle: 0.1, child: CardFace(code: 'As', width: 32, skin: deck))),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('«$name»', style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800)),
                  Text('Все 52 карты сразу', style: TextStyle(color: d.textMuted, fontSize: 13)),
                ]),
              ),
              Icon(selected ? Icons.check_circle_rounded : Icons.circle_outlined, color: selected ? d.accent : d.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

// Плитка секретного оформления в промокоде: мини-превью и переключатель.
class _SecretDesignTile extends StatelessWidget {
  final PokerDesign design;
  final bool selected;
  final VoidCallback onTap;

  const _SecretDesignTile({required this.design, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? d.accent.withAlpha(36) : const Color(0x00000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? d.accent : d.surfaceBorder, width: selected ? 2 : 1),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [design.surface, design.background]),
                border: Border.all(color: design.accent2, width: 1.5),
              ),
              child: Stack(alignment: Alignment.center, children: [
                Container(width: 34, height: 22, decoration: BoxDecoration(color: design.felt, borderRadius: BorderRadius.circular(12), border: Border.all(color: design.rimInner, width: 3))),
                Positioned(top: 2, child: Icon(Icons.park_rounded, size: 15, color: design.accent2)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('«${design.title}»', style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800)),
                Text('Зелёный бархат с золотом, ёлочные ветки и шары, гирлянда у стола, рубашки с лисами. '
                    'Игрок увидит его в настройках только после промокода.',
                    style: TextStyle(color: d.textMuted, fontSize: 13)),
              ]),
            ),
            const SizedBox(width: 8),
            Icon(selected ? Icons.check_circle_rounded : Icons.circle_outlined, color: selected ? d.accent : d.textMuted),
          ],
        ),
      ),
    );
  }
}

// Создание и изменение промокода.
class PromoEditScreen extends StatefulWidget {
  final Map<String, dynamic>? promo;

  const PromoEditScreen({super.key, this.promo});

  @override
  State<PromoEditScreen> createState() => _PromoEditScreenState();
}

class _PromoEditScreenState extends State<PromoEditScreen> {
  final TextEditingController code = TextEditingController();
  final TextEditingController uses = TextEditingController(text: '1');
  final TextEditingController chips = TextEditingController(text: '0');
  final TextEditingController usd = TextEditingController(text: '0');
  String mode = 'uses';
  int until = 0;
  Set<String> frames = {};
  Set<String> titles = {};
  Set<String> avatars = {};
  Set<String> designs = {};
  Set<String> decks = {};
  bool busy = false;

  bool get editing => widget.promo != null;

  @override
  void initState() {
    super.initState();
    Map<String, dynamic>? p = widget.promo;
    if (p != null) {
      code.text = (p['code'] ?? '').toString();
      mode = (p['mode'] ?? 'uses').toString();
      uses.text = '${max(1, jsonInt(p['uses']))}';
      until = jsonInt(p['until']);
      chips.text = '${jsonInt(p['chips'])}';
      usd.text = (jsonInt(p['usd']) / 100).toStringAsFixed(2);
      frames = jsonStrings(p['frames']).toSet();
      titles = jsonStrings(p['titles']).toSet();
      avatars = jsonStrings(p['avatars']).toSet();
      designs = jsonStrings(p['designs']).toSet();
      decks = jsonStrings(p['decks']).toSet();
    } else {
      generate();
    }
  }

  @override
  void dispose() {
    for (TextEditingController c in [code, uses, chips, usd]) {
      c.dispose();
    }
    super.dispose();
  }

  void generate() {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    Random random = Random.secure();
    code.text = String.fromCharCodes([for (int i = 0; i < 8; i++) alphabet.codeUnitAt(random.nextInt(alphabet.length))]);
  }

  Future<void> save() async {
    setState(() => busy = true);
    Map<String, dynamic> r = await adminRequest('promoSave', {
      'code': code.text.trim(),
      'mode': mode,
      'uses': int.tryParse(uses.text) ?? 0,
      'until': until,
      'chips': int.tryParse(chips.text) ?? 0,
      'usd': parseUsdCents(usd.text) ?? 0,
      'frames': frames.toList(),
      'titles': titles.toList(),
      'avatars': avatars.toList(),
      'designs': designs.toList(),
      'decks': decks.toList(),
    });
    if (!mounted) {
      return;
    }
    setState(() => busy = false);
    if (r['ok'] == true) {
      telegramHaptic('medium');
      Navigator.of(context).pop(true);
    } else {
      _toast(context, _error(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(editing ? 'Промокод ${widget.promo!['code']}' : 'Новый промокод')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    controller: code,
                    enabled: !editing,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 2),
                    decoration: InputDecoration(
                      labelText: 'Промокод',
                      suffixIcon: editing ? null : IconButton(onPressed: generate, icon: Icon(Icons.casino_outlined, color: d.accent2), tooltip: 'Случайный'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'uses', label: Text('Кол-во')),
                      ButtonSegment(value: 'until', label: Text('По времени')),
                      ButtonSegment(value: 'forever', label: Text('Бессрочно')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (Set<String> v) => setState(() => mode = v.first),
                  ),
                  const SizedBox(height: 12),
                  if (mode == 'uses') numberField(d, uses, 'Сколько раз можно ввести'),
                  if (mode == 'until')
                    SecondaryButton(
                      label: 'Действует до: ${dateTimeText(until)}',
                      icon: Icons.event_rounded,
                      height: 50,
                      fontSize: 15,
                      onPressed: () async {
                        int? t = await pickDateTime(context, until);
                        if (t != null) {
                          setState(() => until = t);
                        }
                      },
                    ),
                  if (mode == 'forever') Text('Работает всегда, пока вы его не удалите.', style: TextStyle(color: d.textMuted, fontSize: 13)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: numberField(d, chips, 'Фишки')),
                    const SizedBox(width: 10),
                    Expanded(child: numberField(d, usd, 'Доллары', decimal: true, prefix: '\$ ')),
                  ]),
                ]),
              ),
              RewardPicker(
                frames: frames,
                titles: titles,
                avatars: avatars,
                designs: designs,
                decks: decks,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 18),
              AccentButton(label: busy ? 'Сохраняем…' : (editing ? 'Сохранить' : 'Создать'), icon: Icons.check_rounded, onPressed: busy ? null : save),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ кейсы

class _CasesTab extends StatefulWidget {
  const _CasesTab();

  @override
  State<_CasesTab> createState() => _CasesTabState();
}

class _CasesTabState extends State<_CasesTab> {
  List<Map<String, dynamic>> cases = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    Map<String, dynamic> r = await adminRequest('cases');
    if (!mounted) {
      return;
    }
    setState(() {
      loading = false;
      cases = [for (Object? x in (r['cases'] as List<dynamic>?) ?? const []) x as Map<String, dynamic>];
    });
  }

  Future<void> edit([String? id]) async {
    bool? saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (context) => CaseEditScreen(caseId: id)));
    if (saved == true) {
      load();
    }
  }

  Future<void> relaunch(Map<String, dynamic> c) async {
    String mode = 'forever';
    int until = 0;
    TextEditingController limit = TextEditingController(text: '100');
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setLocal) {
        PokerDesign d = designOf(context);
        return AlertDialog(
          title: Text('«${c['name']}» снова в продажу'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'forever', label: Text('Всегда')),
                ButtonSegment(value: 'until', label: Text('До даты')),
                ButtonSegment(value: 'count', label: Text('N раз')),
              ],
              selected: {mode},
              onSelectionChanged: (Set<String> v) => setLocal(() => mode = v.first),
            ),
            const SizedBox(height: 12),
            if (mode == 'until')
              SecondaryButton(
                label: 'До: ${dateTimeText(until)}',
                icon: Icons.event_rounded,
                height: 46,
                fontSize: 14,
                onPressed: () async {
                  int? t = await pickDateTime(context, until);
                  if (t != null) {
                    setLocal(() => until = t);
                  }
                },
              ),
            if (mode == 'count') numberField(d, limit, 'Сколько открытий'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Запустить')),
          ],
        );
      }),
    );
    if (ok != true) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('caseRelaunch', {'id': c['id'], 'mode': mode, 'until': until, 'limit': int.tryParse(limit.text) ?? 0});
    if (mounted) {
      _toast(context, r['ok'] == true ? 'Кейс снова в продаже' : _error(r));
      load();
    }
  }

  Future<void> stop(Map<String, dynamic> c) async {
    if (!await confirm(context, 'Снять «${c['name']}» с продажи?', 'Кейс останется в магазине с надписью SOLD OUT.', yes: 'Снять')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('caseStop', {'id': c['id']});
    if (mounted) {
      _toast(context, r['ok'] == true ? 'Снят с продажи' : _error(r));
      load();
    }
  }

  Future<void> delete(Map<String, dynamic> c) async {
    if (!await confirm(context, 'Удалить «${c['name']}» насовсем?', 'Кейс исчезнет из магазина.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('caseDelete', {'id': c['id']});
    if (mounted) {
      _toast(context, r['ok'] == true ? 'Кейс удалён' : _error(r));
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [
      AccentButton(label: 'Создать кейс', icon: Icons.add_rounded, height: 52, fontSize: 17, onPressed: () => edit()),
      const SizedBox(height: 12),
    ];
    if (loading) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else if (cases.isEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(24), child: Text('Кейсов пока нет', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 16))));
    }
    for (Map<String, dynamic> c in cases) {
      bool soldOut = c['status'] == 'soldout';
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(children: [
            CaseArt(color: parseHexColor((c['color'] ?? '#7C4DFF').toString()), size: 64),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => edit(c['id'] as String),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((c['name'] ?? '').toString(), style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w900)),
                  Text('${formatUsd(jsonInt(c['price']))} · ${caseLimitText(c)} · открыли ${jsonInt(c['opened'])}', style: TextStyle(color: soldOut ? const Color(0xFFFF6B6B) : d.textMuted, fontSize: 13)),
                  Text('${((c['drops'] as List<dynamic>?) ?? const []).length} предметов', style: TextStyle(color: d.textMuted, fontSize: 12)),
                ]),
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: d.text),
              onSelected: (String v) {
                if (v == 'edit') {
                  edit(c['id'] as String);
                } else if (v == 'relaunch') {
                  relaunch(c);
                } else if (v == 'stop') {
                  stop(c);
                } else if (v == 'delete') {
                  delete(c);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Изменить')),
                const PopupMenuItem(value: 'relaunch', child: Text('Снова в продажу')),
                if (!soldOut) const PopupMenuItem(value: 'stop', child: Text('Снять с продажи')),
                const PopupMenuItem(value: 'delete', child: Text('Удалить насовсем')),
              ],
            ),
          ]),
        ),
      ));
    }
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: items));
  }
}

const List<String> caseColors = ['#7C4DFF', '#E53935', '#FF8F00', '#2FBF71', '#1E88E5', '#D81B60', '#00ACC1', '#6D4C41', '#FFD54A', '#455A64'];

// Создание и изменение кейса.
class CaseEditScreen extends StatefulWidget {
  final String? caseId;

  const CaseEditScreen({super.key, this.caseId});

  @override
  State<CaseEditScreen> createState() => _CaseEditScreenState();
}

class _CaseEditScreenState extends State<CaseEditScreen> {
  final TextEditingController name = TextEditingController();
  final TextEditingController price = TextEditingController(text: '5');
  final TextEditingController cashback = TextEditingController(text: '0.50');
  final TextEditingController limit = TextEditingController(text: '100');
  String color = caseColors.first;
  String mode = 'forever';
  int until = 0;
  List<Map<String, dynamic>> drops = [];
  List<TextEditingController> weights = [];
  bool loading = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.caseId != null) {
      load();
    }
  }

  @override
  void dispose() {
    for (TextEditingController c in [name, price, cashback, limit, ...weights]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => loading = true);
    Map<String, dynamic> r = await adminRequest('caseGet', {'id': widget.caseId});
    if (!mounted) {
      return;
    }
    Map<String, dynamic>? c = r['case'] as Map<String, dynamic>?;
    setState(() {
      loading = false;
      if (c != null) {
        name.text = (c['name'] ?? '').toString();
        price.text = (jsonInt(c['price']) / 100).toStringAsFixed(2);
        cashback.text = (jsonInt(c['cashback']) / 100).toStringAsFixed(2);
        color = (c['color'] ?? caseColors.first).toString();
        mode = (c['mode'] ?? 'forever').toString();
        until = jsonInt(c['until']);
        limit.text = '${max(1, jsonInt(c['limit']))}';
        for (Object? x in (c['drops'] as List<dynamic>?) ?? const []) {
          Map<String, dynamic> dr = Map<String, dynamic>.from(x as Map<String, dynamic>);
          drops.add(dr);
          weights.add(TextEditingController(text: '${(dr['weight'] as num?) ?? 1}'));
        }
      }
    });
  }

  void addDrop(Map<String, dynamic> drop) {
    setState(() {
      drops.add(drop);
      weights.add(TextEditingController(text: '10'));
    });
  }

  String dropName(Map<String, dynamic> dr) {
    CatalogInfo cat = currentCatalog.value;
    switch (dr['kind']) {
      case 'card':
        return 'Карта колоды «${deckNames[dr['deck']] ?? dr['deck']}»';
      case 'frame':
        return 'Рамка «${frameTitle((dr['id'] ?? '').toString())}»';
      case 'title':
        return 'Приписка «${cat.title((dr['id'] ?? '').toString())?.text ?? dr['id']}»';
      case 'avatar':
        return 'Аватарка «${cat.avatar((dr['id'] ?? '').toString())?.name ?? dr['id']}»';
      case 'chips':
        return '${formatChips(jsonInt(dr['amount']))} фишек';
      case 'usd':
        return formatUsd(jsonInt(dr['cents']));
      default:
        return '?';
    }
  }

  Map<String, dynamic> dropForView(Map<String, dynamic> dr) {
    CatalogInfo cat = currentCatalog.value;
    Map<String, dynamic> v = Map<String, dynamic>.from(dr);
    if (dr['kind'] == 'title') {
      TitleItem? t = cat.title((dr['id'] ?? '').toString());
      v['name'] = t?.text ?? '';
      v['color'] = t?.color ?? 'gold';
    } else if (dr['kind'] == 'avatar') {
      AvatarItem? a = cat.avatar((dr['id'] ?? '').toString());
      v['url'] = a?.url ?? '';
      v['name'] = a?.name ?? '';
    }
    return v;
  }

  Future<void> pickDrop() async {
    PokerDesign d = designOf(context);
    CatalogInfo cat = currentCatalog.value;
    String? kind = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (List<Object> k in [
            [Icons.style_rounded, 'Карта колоды', 'card'],
            [Icons.circle_outlined, 'Рамка', 'frame'],
            [Icons.label_rounded, 'Приписка', 'title'],
            [Icons.face_rounded, 'Аватарка', 'avatar'],
            [Icons.toll_rounded, 'Фишки', 'chips'],
            [Icons.attach_money_rounded, 'Доллары', 'usd'],
          ])
            ListTile(
              leading: Icon(k[0] as IconData, color: d.accent2),
              title: Text(k[1] as String, style: TextStyle(color: d.text, fontWeight: FontWeight.w700)),
              onTap: () => Navigator.of(sheetContext).pop(k[2] as String),
            ),
        ]),
      ),
    );
    if (kind == null || !mounted) {
      return;
    }
    if (kind == 'chips' || kind == 'usd') {
      TextEditingController amount = TextEditingController(text: kind == 'chips' ? '5000' : '1');
      bool? ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(kind == 'chips' ? 'Сколько фишек' : 'Сколько долларов'),
          content: numberField(d, amount, kind == 'chips' ? 'Фишки' : 'Доллары', decimal: kind == 'usd', prefix: kind == 'usd' ? '\$ ' : ''),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Добавить')),
          ],
        ),
      );
      if (ok == true) {
        if (kind == 'chips') {
          addDrop({'kind': 'chips', 'amount': int.tryParse(amount.text) ?? 0});
        } else {
          addDrop({'kind': 'usd', 'cents': parseUsdCents(amount.text) ?? 0});
        }
      }
      return;
    }
    List<List<Object>> options = [];
    if (kind == 'card') {
      for (MapEntry<String, String> e in deckNames.entries) {
        if (e.key != 'classic') {
          options.add([e.key, e.value, CardFace(code: 'As', width: 34, skin: e.key)]);
        }
      }
    } else if (kind == 'frame') {
      for (FrameInfo f in allGrantFrames()) {
        options.add([f.id, f.title, AvatarView(spec: 'icon:3', name: '', size: 40, frame: f.id)]);
      }
    } else if (kind == 'title') {
      for (TitleItem t in cat.titles) {
        options.add([t.id, t.text, TitleChip(text: t.text, color: t.color)]);
      }
    } else if (kind == 'avatar') {
      for (AvatarItem a in cat.avatars) {
        options.add([a.id, a.name, AvatarView(spec: a.url, name: a.name, size: 40)]);
      }
    }
    if (options.isEmpty) {
      _toast(context, 'Сначала создайте это в «Каталоге»');
      return;
    }
    if (!mounted) {
      return;
    }
    String? id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            for (List<Object> o in options)
              ListTile(
                leading: SizedBox(width: 48, child: Center(child: o[2] as Widget)),
                title: Text(o[1] as String, style: TextStyle(color: d.text)),
                onTap: () => Navigator.of(sheetContext).pop(o[0] as String),
              ),
          ]),
        ),
      ),
    );
    if (id == null) {
      return;
    }
    addDrop(kind == 'card' ? {'kind': 'card', 'deck': id} : {'kind': kind, 'id': id});
  }

  Future<void> save() async {
    List<Map<String, dynamic>> list = [];
    for (int i = 0; i < drops.length; i++) {
      Map<String, dynamic> dr = Map<String, dynamic>.from(drops[i]);
      dr['weight'] = double.tryParse(weights[i].text.replaceAll(',', '.')) ?? 0;
      list.add(dr);
    }
    setState(() => busy = true);
    Map<String, dynamic> r = await adminRequest('caseSave', {
      if (widget.caseId != null) 'id': widget.caseId,
      'name': name.text.trim(),
      'color': color,
      'price': parseUsdCents(price.text) ?? 0,
      'cashback': parseUsdCents(cashback.text) ?? 0,
      'mode': mode,
      'until': until,
      'limit': int.tryParse(limit.text) ?? 0,
      'drops': list,
    });
    if (!mounted) {
      return;
    }
    setState(() => busy = false);
    if (r['ok'] == true) {
      telegramHaptic('medium');
      Navigator.of(context).pop(true);
    } else {
      _toast(context, _error(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    double totalWeight = 0;
    for (TextEditingController w in weights) {
      totalWeight += double.tryParse(w.text.replaceAll(',', '.')) ?? 0;
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(widget.caseId == null ? 'Новый кейс' : 'Кейс')),
      body: ScreenBackground(
        child: SafeArea(
          child: loading
              ? Center(child: CircularProgressIndicator(color: d.accent))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    Center(child: CaseArt(color: parseHexColor(color), size: 120)),
                    Panel(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        TextField(controller: name, maxLength: 32, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800), decoration: const InputDecoration(labelText: 'Название', counterText: '')),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (String c in caseColors)
                            GestureDetector(
                              onTap: () => setState(() => color = c),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: parseHexColor(c),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: color == c ? Colors.white : Colors.transparent, width: 3),
                                ),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: numberField(d, price, 'Цена', decimal: true, prefix: '\$ ')),
                          const SizedBox(width: 10),
                          Expanded(child: numberField(d, cashback, 'Кешбэк за повторку', decimal: true, prefix: '\$ ')),
                        ]),
                        const SizedBox(height: 12),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'forever', label: Text('Бессрочно')),
                            ButtonSegment(value: 'until', label: Text('До даты')),
                            ButtonSegment(value: 'count', label: Text('N открытий')),
                          ],
                          selected: {mode},
                          onSelectionChanged: (Set<String> v) => setState(() => mode = v.first),
                        ),
                        const SizedBox(height: 10),
                        if (mode == 'until')
                          SecondaryButton(
                            label: 'В продаже до: ${dateTimeText(until)}',
                            icon: Icons.event_rounded,
                            height: 48,
                            fontSize: 15,
                            onPressed: () async {
                              int? t = await pickDateTime(context, until);
                              if (t != null) {
                                setState(() => until = t);
                              }
                            },
                          ),
                        if (mode == 'count') numberField(d, limit, 'Сколько всего открытий'),
                        const SizedBox(height: 6),
                        Text(
                          'Когда срок или открытия кончатся, кейс останется в магазине с надписью SOLD OUT — его можно снова запустить.',
                          style: TextStyle(color: d.textMuted, fontSize: 12.5),
                        ),
                      ]),
                    ),
                    adminSection(
                      d,
                      'Что внутри',
                      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (int i = 0; i < drops.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(children: [
                              SizedBox(width: 52, height: 52, child: Center(child: DropView(drop: dropForView(drops[i]), size: 52))),
                              const SizedBox(width: 8),
                              Expanded(child: Text(dropName(drops[i]), style: TextStyle(color: d.text, fontSize: 14))),
                              SizedBox(
                                width: 70,
                                child: TextField(
                                  controller: weights[i],
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (v) => setState(() {}),
                                  style: TextStyle(color: d.text, fontSize: 15),
                                  decoration: InputDecoration(
                                    labelText: 'Вес',
                                    helperText: totalWeight > 0 ? '${((double.tryParse(weights[i].text.replaceAll(',', '.')) ?? 0) / totalWeight * 100).toStringAsFixed(1)}%' : null,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => setState(() {
                                  drops.removeAt(i);
                                  weights.removeAt(i).dispose();
                                }),
                                icon: const Icon(Icons.close_rounded, color: Color(0xFFFF6B6B)),
                              ),
                            ]),
                          ),
                        SecondaryButton(label: 'Добавить предмет', icon: Icons.add_rounded, height: 48, fontSize: 16, onPressed: pickDrop),
                      ]),
                      hint: 'Шанс = вес предмета / сумма весов. Каждые 10 открытий без новой карты — следующая карта точно новая.',
                    ),
                    const SizedBox(height: 18),
                    AccentButton(label: busy ? 'Сохраняем…' : 'Сохранить кейс', icon: Icons.check_rounded, onPressed: busy ? null : save),
                  ],
                ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ каталог

class _CatalogTab extends StatefulWidget {
  const _CatalogTab();

  @override
  State<_CatalogTab> createState() => _CatalogTabState();
}

class _CatalogTabState extends State<_CatalogTab> {
  @override
  void initState() {
    super.initState();
    currentCatalog.addListener(refresh);
    loadCatalog();
  }

  @override
  void dispose() {
    currentCatalog.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void applyCatalog(Map<String, dynamic> r) {
    if (r['ok'] == true && r['catalog'] is Map<String, dynamic>) {
      currentCatalog.value = CatalogInfo.fromJson(r['catalog'] as Map<String, dynamic>);
    } else if (r['ok'] != true) {
      _toast(context, _error(r));
    }
  }

  Future<void> editTitle([TitleItem? t]) async {
    TextEditingController text = TextEditingController(text: t?.text ?? '');
    String color = t?.color ?? 'gold';
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setLocal) {
        PokerDesign d = designOf(context);
        return AlertDialog(
          title: Text(t == null ? 'Новая приписка' : 'Приписка'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: text, maxLength: 28, onChanged: (v) => setLocal(() {}), style: TextStyle(color: d.text, fontSize: 17), decoration: const InputDecoration(labelText: 'Текст')),
            const SizedBox(height: 8),
            TitleChip(text: text.text.isEmpty ? 'Пример' : text.text, fontSize: 15, color: color),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (MapEntry<String, String> c in titleColorNames.entries)
                ChoiceChip(label: Text(c.value), selected: color == c.key, onSelected: (v) => setLocal(() => color = c.key)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Сохранить')),
          ],
        );
      }),
    );
    if (ok != true) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('titleSave', {if (t != null) 'id': t.id, 'text': text.text, 'color': color});
    if (mounted) {
      applyCatalog(r);
    }
  }

  Future<void> deleteTitle(TitleItem t) async {
    if (!await confirm(context, 'Удалить «${t.text}»?', 'Приписка пропадёт у всех, у кого она есть.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('titleDelete', {'id': t.id});
    if (mounted) {
      applyCatalog(r);
    }
  }

  Future<void> editFrame([FrameItem? f]) async {
    bool? saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (context) => FrameEditScreen(frame: f)));
    if (saved == true) {
      loadCatalog();
    }
  }

  Future<void> deleteFrame(FrameItem f) async {
    if (!await confirm(context, 'Удалить рамку «${f.name}»?', 'Рамка пропадёт у всех.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('frameDelete', {'id': f.id});
    if (mounted) {
      applyCatalog(r);
    }
  }

  Future<void> editAvatar([AvatarItem? a]) async {
    String? image;
    if (a == null) {
      image = await pickImageDataUrl(320);
      if (image == null || !mounted) {
        return;
      }
      if (image == 'error') {
        _toast(context, 'Не получилось открыть картинку');
        return;
      }
    }
    TextEditingController name = TextEditingController(text: a?.name ?? '');
    bool free = a?.free ?? true;
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setLocal) {
        PokerDesign d = designOf(context);
        return AlertDialog(
          title: Text(a == null ? 'Новая аватарка' : 'Аватарка'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            AvatarView(spec: image ?? a!.url, name: name.text, size: 90),
            const SizedBox(height: 10),
            TextField(controller: name, maxLength: 24, style: TextStyle(color: d.text), decoration: const InputDecoration(labelText: 'Название')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: free,
              title: Text(free ? 'Доступна всем' : 'Только из кейса / промокода / выдачи', style: TextStyle(color: d.text, fontSize: 14)),
              onChanged: (v) => setLocal(() => free = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Сохранить')),
          ],
        );
      }),
    );
    if (ok != true) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('avatarSave', {if (a != null) 'id': a.id, 'name': name.text, 'free': free, if (image != null) 'image': image});
    if (mounted) {
      applyCatalog(r);
    }
  }

  Future<void> deleteAvatar(AvatarItem a) async {
    if (!await confirm(context, 'Удалить аватарку «${a.name}»?', 'У кого она стоит — вернётся обычная.')) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('avatarDelete', {'id': a.id});
    if (mounted) {
      applyCatalog(r);
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    CatalogInfo cat = currentCatalog.value;
    AccountInfo? me = currentAccount.value;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        adminSection(
          d,
          'Приписки',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (TitleItem t in cat.titles)
              Row(children: [
                Expanded(child: Align(alignment: Alignment.centerLeft, child: TitleChip(text: t.text, fontSize: 14, color: t.color))),
                IconButton(onPressed: () => editTitle(t), icon: Icon(Icons.edit_rounded, color: d.textMuted, size: 20)),
                IconButton(onPressed: () => deleteTitle(t), icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B), size: 20)),
              ]),
            const SizedBox(height: 6),
            SecondaryButton(label: 'Новая приписка', icon: Icons.add_rounded, height: 46, fontSize: 15, onPressed: () => editTitle()),
          ]),
          hint: 'Приписки за достижения открываются сами — их здесь нет.',
        ),
        adminSection(
          d,
          'Рамки',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (FrameItem f in cat.frames)
                GestureDetector(
                  onTap: () => editFrame(f),
                  onLongPress: () => deleteFrame(f),
                  child: Column(children: [
                    AvatarView(spec: me?.avatar ?? 'icon:3', name: me?.name ?? '', size: 60, frame: f.id),
                    SizedBox(width: 70, child: Text(f.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.text, fontSize: 12))),
                  ]),
                ),
            ]),
            if (cat.frames.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Нажмите — изменить, долгое нажатие — удалить', style: TextStyle(color: d.textMuted, fontSize: 12))),
            const SizedBox(height: 8),
            SecondaryButton(label: 'Новая рамка', icon: Icons.add_rounded, height: 46, fontSize: 15, onPressed: () => editFrame()),
          ]),
        ),
        adminSection(
          d,
          'Аватарки',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (AvatarItem a in cat.avatars)
                GestureDetector(
                  onTap: () => editAvatar(a),
                  onLongPress: () => deleteAvatar(a),
                  child: Column(children: [
                    AvatarView(spec: a.url, name: a.name, size: 60),
                    SizedBox(width: 70, child: Text(a.free ? a.name : '🔒 ${a.name}', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.text, fontSize: 12))),
                  ]),
                ),
            ]),
            if (cat.avatars.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('🔒 — только из кейса, промокода или от вас', style: TextStyle(color: d.textMuted, fontSize: 12))),
            const SizedBox(height: 8),
            SecondaryButton(label: 'Загрузить аватарку', icon: Icons.add_photo_alternate_outlined, height: 46, fontSize: 15, onPressed: () => editAvatar()),
          ]),
        ),
      ],
    );
  }
}

const List<String> framePalette = [
  '#FFD86B', '#B8860B', '#FFFFFF', '#9AA4B2', '#FF4D8D', '#E53935', '#FF8F00', '#FFE066',
  '#7CE38B', '#2FBF71', '#4DE8FF', '#1E63D6', '#B388FF', '#5B2EFF', '#3A1252', '#111111',
];

// Своя рамка: цвета, свечение, значки по кругу - или картинка (PNG с прозрачной серединой).
class FrameEditScreen extends StatefulWidget {
  final FrameItem? frame;

  const FrameEditScreen({super.key, this.frame});

  @override
  State<FrameEditScreen> createState() => _FrameEditScreenState();
}

class _FrameEditScreenState extends State<FrameEditScreen> {
  late final TextEditingController name = TextEditingController(text: widget.frame?.name ?? '');
  late final TextEditingController emoji = TextEditingController(text: widget.frame?.emoji ?? '');
  late List<String> colors = List<String>.from(widget.frame?.colors ?? ['#FFD86B', '#FF8F00']);
  late bool glow = widget.frame?.glow ?? true;
  late double count = (widget.frame?.count ?? 6).toDouble();
  String? image; // новая картинка
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    emoji.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    String? data = await pickImageDataUrl(360, png: true);
    if (data == null || !mounted) {
      return;
    }
    if (data == 'error') {
      _toast(context, 'Не получилось открыть картинку');
      return;
    }
    setState(() => image = data);
  }

  Future<void> save() async {
    setState(() => busy = true);
    Map<String, dynamic> r = await adminRequest('frameSave', {
      if (widget.frame != null) 'id': widget.frame!.id,
      'name': name.text,
      'colors': colors,
      'glow': glow,
      'emoji': emoji.text.trim(),
      'count': count.round(),
      if (image != null) 'image': image,
    });
    if (!mounted) {
      return;
    }
    setState(() => busy = false);
    if (r['ok'] == true) {
      Navigator.of(context).pop(true);
    } else {
      _toast(context, _error(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? me = currentAccount.value;
    String existingImage = widget.frame?.image ?? '';
    FrameItem preview = FrameItem('f_preview', name.text, colors, glow, emoji.text.trim(), count.round(), image ?? existingImage);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(widget.frame == null ? 'Новая рамка' : 'Рамка')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Center(child: AvatarView(spec: me?.avatar ?? 'icon:3', name: me?.name ?? '', size: 130, customFrame: preview)),
              const SizedBox(height: 14),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(controller: name, maxLength: 24, onChanged: (v) => setState(() {}), style: TextStyle(color: d.text, fontSize: 17), decoration: const InputDecoration(labelText: 'Название', counterText: '')),
                  const SizedBox(height: 12),
                  Text('Цвета (до 4)', style: TextStyle(color: d.textMuted, fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (String c in framePalette)
                      GestureDetector(
                        onTap: () => setState(() {
                          if (colors.contains(c)) {
                            colors.remove(c);
                          } else if (colors.length < 4) {
                            colors.add(c);
                          }
                        }),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: parseHexColor(c),
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.contains(c) ? const Color(0xFF7CE38B) : const Color(0x55FFFFFF), width: colors.contains(c) ? 3 : 1),
                          ),
                          child: colors.contains(c) ? Center(child: Text('${colors.indexOf(c) + 1}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900))) : null,
                        ),
                      ),
                  ]),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(contentPadding: EdgeInsets.zero, value: glow, title: Text('Свечение', style: TextStyle(color: d.text)), onChanged: (v) => setState(() => glow = v)),
                  ),
                  TextField(controller: emoji, onChanged: (v) => setState(() {}), style: TextStyle(color: d.text, fontSize: 22), decoration: const InputDecoration(labelText: 'Значок по кругу (эмодзи, например ❄ 🔥 ⭐)')),
                  Row(children: [
                    Text('Сколько значков: ${count.round()}', style: TextStyle(color: d.text)),
                    Expanded(child: Slider(value: count, min: 0, max: 12, divisions: 12, onChanged: (v) => setState(() => count = v))),
                  ]),
                ]),
              ),
              adminSection(
                d,
                'Или картинка',
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SecondaryButton(label: image != null || existingImage.isNotEmpty ? 'Заменить картинку' : 'Загрузить PNG', icon: Icons.add_photo_alternate_outlined, height: 46, fontSize: 15, onPressed: pick),
                ]),
                hint: 'Квадратная картинка PNG с прозрачной серединой ляжет поверх аватарки вместо нарисованной рамки.',
              ),
              const SizedBox(height: 18),
              AccentButton(label: busy ? 'Сохраняем…' : 'Сохранить рамку', icon: Icons.check_rounded, onPressed: busy ? null : save),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ новости

class _NewsTab extends StatefulWidget {
  const _NewsTab();

  @override
  State<_NewsTab> createState() => _NewsTabState();
}

class _NewsTabState extends State<_NewsTab> {
  List<NewsItem> items = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    List<NewsItem> list = await fetchNews();
    if (mounted) {
      setState(() {
        items = list;
        loading = false;
      });
    }
  }

  Future<void> edit([NewsItem? n]) async {
    TextEditingController title = TextEditingController(text: n?.title ?? '');
    TextEditingController text = TextEditingController(text: n?.text ?? '');
    bool? ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (context) {
      PokerDesign d = designOf(context);
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(title: Text(n == null ? 'Новая новость' : 'Новость')),
        body: ScreenBackground(
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              TextField(controller: title, maxLength: 80, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800), decoration: const InputDecoration(labelText: 'Заголовок')),
              const SizedBox(height: 10),
              TextField(controller: text, maxLines: 14, minLines: 8, maxLength: 4000, style: TextStyle(color: d.text, fontSize: 15), decoration: const InputDecoration(labelText: 'Текст', alignLabelWithHint: true)),
              const SizedBox(height: 14),
              AccentButton(label: 'Опубликовать', icon: Icons.send_rounded, onPressed: () => Navigator.of(context).pop(true)),
            ]),
          ),
        ),
      );
    }));
    if (ok != true) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('newsSave', {if (n != null) 'id': n.id, 'title': title.text, 'text': text.text});
    if (mounted) {
      _toast(context, r['ok'] == true ? 'Опубликовано' : _error(r));
      load();
    }
  }

  Future<void> delete(NewsItem n) async {
    if (!await confirm(context, 'Удалить новость?', n.title)) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('newsDelete', {'id': n.id});
    if (mounted) {
      _toast(context, r['ok'] == true ? 'Удалено' : _error(r));
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        AccentButton(label: 'Написать новость', icon: Icons.edit_note_rounded, height: 52, fontSize: 17, onPressed: () => edit()),
        const SizedBox(height: 12),
        if (loading) Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))),
        for (NewsItem n in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(newsDate(n.at), style: TextStyle(color: d.textMuted, fontSize: 12)),
                    Text(n.title, style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(n.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: d.textMuted, fontSize: 13)),
                  ]),
                ),
                IconButton(onPressed: () => edit(n), icon: Icon(Icons.edit_rounded, color: d.textMuted)),
                IconButton(onPressed: () => delete(n), icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B))),
              ]),
            ),
          ),
      ]),
    );
  }
}
