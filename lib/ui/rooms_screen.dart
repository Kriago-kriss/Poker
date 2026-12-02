import 'dart:async';

import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import '../storage.dart';
import 'create_table_screen.dart';
import 'design.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'table_screen.dart';
import 'widgets.dart';

// Вкладка «Комнаты»: публичные столы, в которые можно зайти. Частные (по коду) здесь не видны.
class RoomsScreen extends StatefulWidget {
  final bool active;

  const RoomsScreen({super.key, required this.active});

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  List<Map<String, dynamic>> rooms = [];
  bool loading = true;
  String error = '';
  Timer? timer;

  @override
  void initState() {
    super.initState();
    load();
    // Пока вкладка открыта - обновляем список.
    timer = Timer.periodic(const Duration(seconds: 6), (t) {
      if (widget.active && mounted) {
        load(quiet: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant RoomsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      load(quiet: true);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        loading = true;
      });
    }
    Map<String, dynamic> r = await accountCall('rooms');
    if (!mounted) {
      return;
    }
    setState(() {
      loading = false;
      error = r['ok'] == true ? '' : (r['error'] ?? 'Ошибка').toString();
      rooms = [for (Object? x in (r['rooms'] as List<dynamic>?) ?? const []) x as Map<String, dynamic>];
    });
  }

  bool nameReady() {
    if (readTelegram().inTelegram || SavedSettings.load().name.trim().isNotEmpty) {
      return true;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Сначала введите имя на вкладке «Игра»')));
    return false;
  }

  Future<void> enter(Map<String, dynamic> room, String mode) async {
    if (!nameReady()) {
      return;
    }
    telegramHaptic('light');
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => TableScreen(enter: {'type': 'join', 'code': room['code'], 'mode': mode}),
    ));
    accountRequest('get');
    load(quiet: true);
  }

  Future<void> create() async {
    if (!nameReady()) {
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (context) => const CreateTableScreen(publicDefault: true)));
    accountRequest('get');
    load(quiet: true);
  }

  Widget roomCard(PokerDesign d, Map<String, dynamic> r, int i) {
    int humans = jsonInt(r['humans']);
    int bots = jsonInt(r['bots']);
    int seats = jsonInt(r['seats']);
    int watchers = jsonInt(r['watchers']);
    int maxWatchers = jsonInt(r['maxWatchers']);
    bool full = humans + bots >= seats;
    String seatsText = '$humans ${humans == 1 ? 'игрок' : (humans < 5 ? 'игрока' : 'игроков')}';
    if (bots > 0) {
      seatsText += ' + $bots ${bots == 1 ? 'бот' : (bots < 5 ? 'бота' : 'ботов')}';
    }
    Color accent = d.goldFrame ? d.accentLight : (d.lightActionBar ? const Color(0xFFFFD54A) : d.accent);
    return Appear(
      delayMs: (i < 8 ? i : 8) * 40,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (r['name'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: d.text, fontSize: 19, fontWeight: FontWeight.w900),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (r['started'] == true ? const Color(0xFF2FBF71) : d.textMuted).withAlpha(40),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      r['started'] == true ? 'идёт игра' : 'ждут игроков',
                      style: TextStyle(color: r['started'] == true ? const Color(0xFF7CE38B) : d.textMuted, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Хозяин: ${r['host'] ?? ''} · блайнды ${formatChips(jsonInt(r['smallBlind']))}/${formatChips(jsonInt(r['bigBlind']))} · стек ${formatChips(jsonInt(r['startStack']))}',
                style: TextStyle(color: d.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.event_seat_rounded, size: 18, color: accent),
                  const SizedBox(width: 4),
                  Text('$seatsText · ${humans + bots}/$seats', style: TextStyle(color: d.text, fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Icon(Icons.visibility_rounded, size: 16, color: d.textMuted),
                  const SizedBox(width: 4),
                  Text('$watchers/$maxWatchers', style: TextStyle(color: d.textMuted, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: full && bots == 0
                        ? SecondaryButton(label: 'Смотреть', icon: Icons.visibility_rounded, height: 46, fontSize: 16, onPressed: () => enter(r, 'watch'))
                        : AccentButton(
                            label: full ? 'Заменить бота' : 'Сесть за стол',
                            height: 46,
                            fontSize: 16,
                            onPressed: () => enter(r, full ? 'replace' : 'auto'),
                          ),
                  ),
                  if (!(full && bots == 0) && watchers < maxWatchers) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 56,
                      child: SecondaryButton(label: '', icon: Icons.visibility_rounded, height: 46, fontSize: 16, onPressed: () => enter(r, 'watch')),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [
      Text('Комнаты', style: TextStyle(color: d.text, fontSize: 30, fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(
        'Публичные столы — заходите к кому угодно. Частные столы по коду здесь не видны.',
        style: TextStyle(color: d.textMuted, fontSize: 14),
      ),
      const SizedBox(height: 14),
      AccentButton(label: 'Создать публичную комнату', icon: Icons.add_rounded, height: 52, fontSize: 17, onPressed: create),
      const SizedBox(height: 16),
    ];
    if (loading && rooms.isEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else if (error.isNotEmpty) {
      items.add(Text(error, style: TextStyle(color: d.text)));
    } else if (rooms.isEmpty) {
      items.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Icon(Icons.weekend_outlined, size: 56, color: d.textMuted),
            const SizedBox(height: 10),
            Text('Пока нет открытых комнат', style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Создайте свою — её увидят все', style: TextStyle(color: d.textMuted, fontSize: 14)),
          ],
        ),
      ));
    }
    for (int i = 0; i < rooms.length; i++) {
      items.add(roomCard(d, rooms[i], i));
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ScreenBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: load,
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 24), children: items),
          ),
        ),
      ),
    );
  }
}
