import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import 'design.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'widgets.dart';

// Админ-панель: игроки (фишки, статистика, звание, рамки, приписки) и промокоды.
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('Админ-панель'),
          bottom: TabBar(
            indicatorColor: accent,
            labelColor: d.text,
            unselectedLabelColor: d.textMuted,
            labelStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            tabs: const [
              Tab(text: 'Игроки', icon: Icon(Icons.people_alt_outlined)),
              Tab(text: 'Промокоды', icon: Icon(Icons.redeem_rounded)),
            ],
          ),
        ),
        body: ScreenBackground(
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(top: kToolbarHeight + 26),
              child: const TabBarView(children: [_UsersTab(), _PromosTab()]),
            ),
          ),
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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
      error = r['ok'] == true ? '' : (r['error'] ?? 'Ошибка').toString();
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
                    child: Text(
                      (u['name'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (u['isAdmin'] == true) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.admin_panel_settings, size: 18, color: d.accent2),
                  ],
                ],
              ),
              subtitle: Text(
                'ID $pid · ${formatChips(jsonInt(u['balance']))} фишек · ур. $level\n${seen(jsonInt(u['lastSeen']))}',
                style: TextStyle(color: d.textMuted, fontSize: 13),
              ),
              isThreeLine: true,
              trailing: Icon(Icons.chevron_right_rounded, color: d.textMuted),
            ),
          ),
        ));
      }
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: items),
    );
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
  String error = '';
  bool busy = false;
  final TextEditingController chips = TextEditingController(text: '10000');
  final TextEditingController hands = TextEditingController();
  final TextEditingController wins = TextEditingController();
  final TextEditingController won = TextEditingController();
  final TextEditingController lost = TextEditingController();
  double level = 1;

  @override
  void initState() {
    super.initState();
    if (widget.previewUser != null) {
      user = widget.previewUser;
      fill(user!);
    } else {
      run('user', {});
    }
  }

  @override
  void dispose() {
    for (TextEditingController c in [chips, hands, wins, won, lost]) {
      c.dispose();
    }
    super.dispose();
  }

  void fill(AccountInfo u) {
    hands.text = '${u.hands}';
    wins.text = '${u.wins}';
    won.text = '${u.won}';
    lost.text = '${u.lost}';
    level = u.level.toDouble();
  }

  // Действие админки над этим игроком; ответ - обновлённый игрок.
  Future<void> run(String action, Map<String, dynamic> extra, {String done = ''}) async {
    setState(() {
      busy = true;
    });
    Map<String, dynamic> r = await adminRequest(action, {'pid': widget.pid, ...extra});
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
      if (r['ok'] == true && r['user'] is Map<String, dynamic>) {
        user = AccountInfo.fromJson(r['user'] as Map<String, dynamic>);
        fill(user!);
        error = '';
      } else if (user == null) {
        error = (r['error'] ?? 'Ошибка').toString();
      }
    });
    if (r['ok'] != true && user != null) {
      _toast(context, (r['error'] ?? 'Ошибка').toString());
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

  void saveStats() {
    int? parse(TextEditingController c) => int.tryParse(c.text.replaceAll(' ', ''));
    run('stats', {
      'hands': parse(hands),
      'wins': parse(wins),
      'won': parse(won),
      'lost': parse(lost),
    }, done: 'Статистика сохранена');
  }

  Widget numberField(PokerDesign d, TextEditingController c, String label) {
    return TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: TextStyle(color: d.text, fontSize: 17),
      decoration: InputDecoration(labelText: label),
    );
  }

  Widget section(PokerDesign d, String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    AccountInfo? u = user;
    Widget body;
    if (u == null) {
      body = Center(
        child: error.isNotEmpty
            ? Text(error, style: TextStyle(color: d.text, fontSize: 17))
            : CircularProgressIndicator(color: d.accent),
      );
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
                        if (u.titleText.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          TitleChip(text: u.titleText, special: isSpecialTitleText(u.titleText)),
                        ],
                        const SizedBox(height: 4),
                        Text('ID ${u.pid}${u.isAdmin ? ' · админ' : ''}', style: TextStyle(color: d.textMuted, fontSize: 14)),
                        Row(
                          children: [
                            RankBadge(level: u.level, size: 16),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${rankTitle(u.level)} · ур. ${u.level}',
                                style: TextStyle(color: d.textMuted, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatChips(u.balance)} на счету${u.atTables > 0 ? ' + ${formatChips(u.atTables)} за столами' : ''}',
                          style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          section(
            d,
            'Фишки',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                numberField(d, chips, 'Сколько фишек'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AccentButton(label: 'Выдать', icon: Icons.add_rounded, height: 50, fontSize: 17, onPressed: busy ? null : () => changeChips(1)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SecondaryButton(label: 'Забрать', icon: Icons.remove_rounded, height: 50, fontSize: 17, onPressed: busy ? null : () => changeChips(-1)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          section(
            d,
            'Звание',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    RankBadge(level: lv, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${rankFullTitle(lv)} · уровень $lv',
                        style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: level,
                  min: 1,
                  max: maxLevel.toDouble(),
                  divisions: maxLevel - 1,
                  activeColor: accent,
                  label: '$lv',
                  onChanged: (double v) {
                    setState(() {
                      level = v;
                    });
                  },
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() => level = max(1, level - 1)),
                      icon: Icon(Icons.remove_circle_outline, color: d.text),
                    ),
                    Expanded(
                      child: AccentButton(
                        label: 'Поставить уровень $lv',
                        height: 48,
                        fontSize: 16,
                        onPressed: busy ? null : () => run('level', {'level': lv}, done: 'Уровень $lv'),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => level = min(maxLevel.toDouble(), level + 1)),
                      icon: Icon(Icons.add_circle_outline, color: d.text),
                    ),
                  ],
                ),
              ],
            ),
          ),
          section(
            d,
            'Статистика',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [Expanded(child: numberField(d, hands, 'Раздач')), const SizedBox(width: 10), Expanded(child: numberField(d, wins, 'Побед'))]),
                const SizedBox(height: 8),
                Row(children: [Expanded(child: numberField(d, won, 'Выиграно')), const SizedBox(width: 10), Expanded(child: numberField(d, lost, 'Проиграно'))]),
                const SizedBox(height: 12),
                SecondaryButton(label: 'Сохранить статистику', icon: Icons.save_outlined, height: 50, fontSize: 17, onPressed: busy ? null : saveStats),
              ],
            ),
          ),
          section(
            d,
            'Рамки',
            Wrap(
              spacing: 6,
              runSpacing: 10,
              children: [
                for (FrameInfo f in grantFrames)
                  _ToggleTile(
                    selected: u.frames.contains(f.id),
                    onTap: busy
                        ? null
                        : () {
                            bool give = !u.frames.contains(f.id);
                            run('frame', {'frame': f.id, 'give': give}, done: give ? 'Рамка «${f.title}» выдана' : 'Рамка «${f.title}» забрана');
                          },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AvatarView(spec: u.avatar, name: u.name, size: 54, frame: f.id, dimmed: !u.frames.contains(f.id)),
                        const SizedBox(height: 3),
                        Text(f.title, style: TextStyle(color: d.text, fontSize: 11)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          section(
            d,
            'Приписки',
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (MapEntry<String, String> t in specialTitles.entries)
                  FilterChip(
                    label: Text(t.value),
                    selected: u.titles.contains(t.key),
                    selectedColor: accent.withAlpha(70),
                    checkmarkColor: d.text,
                    labelStyle: TextStyle(color: d.text, fontWeight: FontWeight.w700),
                    onSelected: busy
                        ? null
                        : (bool give) {
                            run('title', {'title': t.key, 'give': give}, done: give ? '«${t.value}» выдана' : '«${t.value}» забрана');
                          },
                  ),
              ],
            ),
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: d.accent)),
            ),
        ],
      ),
      body: ScreenBackground(child: SafeArea(child: body)),
    );
  }
}

// Плитка, которую можно включить и выключить.
class _ToggleTile extends StatelessWidget {
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  const _ToggleTile({required this.selected, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : d.accent;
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
            if (selected)
              Positioned(
                right: -2,
                top: -2,
                child: Icon(Icons.check_circle_rounded, color: accent, size: 18),
              ),
          ],
        ),
      ),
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
      error = r['ok'] == true ? '' : (r['error'] ?? 'Ошибка').toString();
      promos = [for (Object? p in (r['promos'] as List<dynamic>?) ?? const []) p as Map<String, dynamic>];
    });
  }

  Future<void> load() async {
    setState(() {
      loading = true;
    });
    Map<String, dynamic> r = await adminRequest('promos');
    if (mounted) {
      apply(r);
    }
  }

  Future<void> edit([Map<String, dynamic>? promo]) async {
    bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => PromoEditScreen(promo: promo)),
    );
    if (saved == true) {
      load();
    }
  }

  Future<void> delete(String code) async {
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Удалить $code?'),
        content: const Text('Промокод перестанет работать.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    Map<String, dynamic> r = await adminRequest('promoDelete', {'code': code});
    if (mounted) {
      apply(r);
      _toast(context, r['ok'] == true ? 'Промокод удалён' : (r['error'] ?? 'Ошибка').toString());
    }
  }

  String rewards(Map<String, dynamic> p) {
    List<String> parts = [];
    int chips = jsonInt(p['chips']);
    if (chips > 0) {
      parts.add('${formatChips(chips)} фишек');
    }
    for (String f in jsonStrings(p['frames'])) {
      parts.add('рамка «${frameTitle(f)}»');
    }
    for (String t in jsonStrings(p['titles'])) {
      parts.add('«${specialTitles[t] ?? t}»');
    }
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [
      AccentButton(label: 'Создать промокод', icon: Icons.add_rounded, height: 54, fontSize: 18, onPressed: () => edit()),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Каждый игрок может ввести промокод один раз. Когда использования закончатся, промокод удалится сам.',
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
      items.add(Padding(
        padding: const EdgeInsets.all(24),
        child: Text('Промокодов пока нет', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 16)),
      ));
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
            subtitle: Text(
              'осталось ${jsonInt(p['uses'])} · использовали ${jsonInt(p['used'])}\n${rewards(p)}',
              style: TextStyle(color: d.textMuted, fontSize: 13),
            ),
            isThreeLine: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    _toast(context, 'Скопировано: $code');
                  },
                  icon: Icon(Icons.copy_rounded, color: d.textMuted),
                  tooltip: 'Скопировать',
                ),
                IconButton(
                  onPressed: () => delete(code),
                  icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B)),
                  tooltip: 'Удалить',
                ),
              ],
            ),
          ),
        ),
      ));
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: items),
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
  Set<String> frames = {};
  Set<String> titles = {};
  bool busy = false;

  bool get editing => widget.promo != null;

  @override
  void initState() {
    super.initState();
    Map<String, dynamic>? p = widget.promo;
    if (p != null) {
      code.text = (p['code'] ?? '').toString();
      uses.text = '${jsonInt(p['uses'])}';
      chips.text = '${jsonInt(p['chips'])}';
      frames = jsonStrings(p['frames']).toSet();
      titles = jsonStrings(p['titles']).toSet();
    } else {
      generate();
    }
  }

  @override
  void dispose() {
    code.dispose();
    uses.dispose();
    chips.dispose();
    super.dispose();
  }

  void generate() {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    Random random = Random.secure();
    code.text = String.fromCharCodes([for (int i = 0; i < 8; i++) alphabet.codeUnitAt(random.nextInt(alphabet.length))]);
  }

  Future<void> save() async {
    setState(() {
      busy = true;
    });
    Map<String, dynamic> r = await adminRequest('promoSave', {
      'code': code.text.trim(),
      'uses': int.tryParse(uses.text) ?? 0,
      'chips': int.tryParse(chips.text) ?? 0,
      'frames': frames.toList(),
      'titles': titles.toList(),
    });
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
    });
    if (r['ok'] == true) {
      telegramHaptic('medium');
      Navigator.of(context).pop(true);
    } else {
      _toast(context, (r['error'] ?? 'Ошибка').toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color accent = d.goldFrame ? d.accentLight : d.accent;
    TextStyle head = TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w800);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(editing ? 'Промокод ${widget.promo!['code']}' : 'Новый промокод')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: code,
                      enabled: !editing,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 2),
                      decoration: InputDecoration(
                        labelText: 'Промокод',
                        suffixIcon: editing
                            ? null
                            : IconButton(onPressed: generate, icon: Icon(Icons.casino_outlined, color: d.accent2), tooltip: 'Случайный'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: uses,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: TextStyle(color: d.text, fontSize: 17),
                            decoration: const InputDecoration(labelText: 'Сколько раз можно ввести'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: chips,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: TextStyle(color: d.text, fontSize: 17),
                            decoration: const InputDecoration(labelText: 'Фишки'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Рамки', style: head),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 10,
                      children: [
                        for (FrameInfo f in grantFrames)
                          _ToggleTile(
                            selected: frames.contains(f.id),
                            onTap: () {
                              setState(() {
                                if (!frames.remove(f.id)) {
                                  frames.add(f.id);
                                }
                              });
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AvatarView(spec: 'icon:${grantFrames.indexOf(f) % avatarIcons.length}', name: '', size: 54, frame: f.id),
                                const SizedBox(height: 3),
                                Text(f.title, style: TextStyle(color: d.text, fontSize: 11)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Приписки', style: head),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (MapEntry<String, String> t in specialTitles.entries)
                          FilterChip(
                            label: Text(t.value),
                            selected: titles.contains(t.key),
                            selectedColor: accent.withAlpha(70),
                            checkmarkColor: d.text,
                            labelStyle: TextStyle(color: d.text, fontWeight: FontWeight.w700),
                            onSelected: (bool on) {
                              setState(() {
                                if (on) {
                                  titles.add(t.key);
                                } else {
                                  titles.remove(t.key);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              AccentButton(
                label: busy ? 'Сохраняем…' : (editing ? 'Сохранить' : 'Создать'),
                icon: Icons.check_rounded,
                onPressed: busy ? null : save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
