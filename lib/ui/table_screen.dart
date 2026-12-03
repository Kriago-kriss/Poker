import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:poker_engine/cards.dart';
import 'package:poker_engine/hand_eval.dart';
import 'package:poker_engine/table.dart' show maxSeats;

import '../net/client.dart';
import '../platform/bridge.dart';
import 'card_widget.dart';
import 'combos_sheet.dart';
import 'decks_screen.dart' show CardViewer;
import 'design.dart';
import 'festive.dart';
import 'motion.dart';
import 'perf_flags.dart';
import 'profile_art.dart';
import 'settings_screen.dart';
import 'widgets.dart';

// Экран стола: до начала игры - «комната» с кодом приглашения, потом - сам стол.
// Всё, что здесь показывается, приходит от сервера в state.
class TableScreen extends StatefulWidget {
  // С чем входим на сервер: {'type': 'create', ...настройки} или {'type': 'join', 'code': 'K7M4'}.
  final Map<String, dynamic> enter;

  // Только для скриншотов в тестах: готовое состояние стола без подключения.
  final Map<String, dynamic>? previewState;

  const TableScreen({
    super.key,
    required this.enter,
    this.previewState,
  });

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  late PokerClient client;
  Map<String, dynamic>? state;
  bool connected = false;
  int connectAttempt = 0; // сколько раз уже не удалось подключиться
  bool leaving = false;

  // Таймер хода.
  int turnDeadline = 0; // время на этом телефоне, когда ход закончится
  int turnTotalMs = 0;
  String turnKey = '';

  // Вскрытие карт: до какого времени ждём, пока игроки сами откроют карты.
  int revealDeadline = 0;
  int revealTotalMs = 20000;
  // Кончились фишки: до какого времени можно докупить (потом - в зрители).
  int rebuyDeadline = 0;
  int rebuyTotalMs = 10000;

  // Анимации: летящие фишки и смайлики над игроками.
  final List<_Flight> flights = [];
  int flightSeq = 0;
  final Map<int, _Bubble> bubbles = {}; // номер смайлика -> пузырь
  int lastEmoteSeen = 0;
  // Где на экране сидят игроки и где банк (запоминаем при отрисовке стола).
  final Map<String, Offset> seatPos = {};
  Offset potPos = Offset.zero;
  // С какой карты на столе начинаются только что открытые (для анимации).
  int boardShownBefore = 0;
  int boardHand = -1;

  // Панель повышения ставки.
  bool raiseOpen = false;
  double raiseValue = 0;
  String actionsKey = '';
  // Ход отправлен: кнопки прячем сразу, не дожидаясь ответа сервера. Если ответа нет
  // (или сервер не принял ход) - кнопки возвращаются.
  String sentActionsKey = '';
  Timer? sentTimer;

  @override
  void initState() {
    super.initState();
    client = PokerClient(
      url: serverSocketUrl(),
      hello: helloMessage(),
      enter: widget.enter,
    );
    client.onState = handleState;
    client.onError = (String message) {
      if (mounted && sentActionsKey.isNotEmpty) {
        setState(() {
          sentActionsKey = '';
        });
      }
      showMessage(message);
    };
    client.onFatal = handleFatal;
    client.onFull = handleFull;
    client.onRetrying = (int attempt) {
      if (mounted) {
        setState(() {
          connectAttempt = attempt;
        });
      }
    };
    client.onConnectionChanged = (bool value) {
      if (mounted) {
        setState(() {
          connected = value;
        });
      }
    };
    if (widget.previewState != null) {
      connected = true;
      WidgetsBinding.instance.addPostFrameCallback((Duration time) {
        handleState(widget.previewState!);
      });
    } else {
      client.connect();
    }
  }

  // Хозяин ли этот телефон (так говорит сервер).
  bool hostView() {
    return state != null && state!['isHost'] == true;
  }

  @override
  void dispose() {
    sentTimer?.cancel();
    client.close();
    super.dispose();
  }

  // Фишки летят из одной точки в другую (ставки - в банк, банк - победителю).
  void addFlight(Offset from, Offset to, {int delayMs = 0}) {
    if (from == Offset.zero || to == Offset.zero) {
      return;
    }
    int id = ++flightSeq;
    flights.add(_Flight(id, from, to, delayMs));
    Timer(Duration(milliseconds: delayMs + 900), () {
      if (mounted) {
        setState(() {
          flights.removeWhere((f) => f.id == id);
        });
      }
    });
  }

  // Что изменилось на столе - то и анимируем.
  void animateChanges(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    if (prev == null || prev['handNumber'] != s['handNumber']) {
      return;
    }
    Map<String, int> prevBets = {};
    for (dynamic item in prev['players'] as List<dynamic>) {
      Map<String, dynamic> p = item as Map<String, dynamic>;
      prevBets[p['id'] as String] = (p['bet'] ?? 0) as int;
    }
    int collected = 0;
    for (dynamic item in s['players'] as List<dynamic>) {
      Map<String, dynamic> p = item as Map<String, dynamic>;
      String id = p['id'] as String;
      int before = prevBets[id] ?? 0;
      // Ставки круга ушли в банк.
      if (before > 0 && (p['bet'] as int) == 0) {
        addFlight(seatPos[id] ?? Offset.zero, potPos);
        collected++;
      }
    }
    // Раздача закончилась - банк едет к победителям.
    if (s['stage'] == 'handover' && prev['stage'] != 'handover') {
      for (dynamic item in s['players'] as List<dynamic>) {
        Map<String, dynamic> p = item as Map<String, dynamic>;
        if (((p['won'] ?? 0) as int) > 0) {
          String id = p['id'] as String;
          addFlight(potPos, seatPos[id] ?? Offset.zero, delayMs: collected > 0 ? 450 : 0);
          addFlight(potPos, seatPos[id] ?? Offset.zero, delayMs: collected > 0 ? 560 : 110);
          if (id == s['you']) {
            telegramHaptic('heavy');
          }
        }
      }
    }
  }

  // Новые смайлики от игроков.
  void showEmotes(Map<String, dynamic> s) {
    for (dynamic item in (s['emotes'] as List<dynamic>?) ?? const []) {
      Map<String, dynamic> e = item as Map<String, dynamic>;
      int n = e['n'] as int;
      if (n <= lastEmoteSeen) {
        continue;
      }
      lastEmoteSeen = n;
      bubbles[n] = _Bubble(e['id'] as String, e['e'] as int);
      Timer(const Duration(milliseconds: 3200), () {
        if (mounted) {
          setState(() {
            bubbles.remove(n);
          });
        }
      });
    }
  }

  // ------------------------------------------------------------ события от сервера

  // Колоду-картинку стола загружаем заранее, по одной карте: открытые карты появляются сразу, без пустых рамок.
  String precachedSkin = '';

  Future<void> precacheDeck(String skin) async {
    if (precachedSkin == skin || !imageDeckFrames.containsKey(skin) || widget.previewState != null) {
      return;
    }
    precachedSkin = skin;
    List<String> names = ['back', for (String r in '23456789TJQKA'.split('')) for (String suit in 'shdc'.split('')) '$r$suit'];
    for (String name in names) {
      if (!mounted || precachedSkin != skin) {
        return;
      }
      await precacheImage(AssetImage('assets/decks/$skin/$name.webp'), context);
    }
  }

  void handleState(Map<String, dynamic> s) {
    if (!mounted) {
      return;
    }
    precacheDeck((s['skin'] ?? 'classic').toString());
    Map<String, dynamic>? actions = s['actions'] as Map<String, dynamic>?;
    String newActionsKey = '';
    if (actions != null) {
      newActionsKey = '${s['handNumber']}:${s['stage']}:${s['currentBet']}:${actions['minRaiseTo']}';
    }
    bool myNewTurn = actions != null && newActionsKey != actionsKey;
    if (myNewTurn) {
      HapticFeedback.mediumImpact();
      telegramHaptic('medium');
    }
    double minRaiseTo = 0;
    if (actions != null) {
      minRaiseTo = (actions['minRaiseTo'] as int).toDouble();
    }

    int now = DateTime.now().millisecondsSinceEpoch;
    int msLeft = s['turnMsLeft'] as int;
    String newTurnKey = '${s['handNumber']}:${s['stage']}:${s['turnSeat']}';
    Map<String, dynamic>? prev = state;

    // Надо открыть свои карты - напоминаем вибрацией.
    Map<String, dynamic>? meNow = findMe(s);
    if (s['stage'] == 'showdown' && meNow != null && meNow['mustReveal'] == true &&
        !(prev != null && prev['stage'] == 'showdown')) {
      telegramHaptic('medium');
    }
    // Кончились фишки - пошли 10 секунд на докупку.
    int rebuyLeft = ((s['rebuyMsLeft'] ?? 0) as int);
    if (rebuyLeft > 0 && (prev == null || ((prev['rebuyMsLeft'] ?? 0) as int) == 0)) {
      telegramHaptic('heavy');
    }
    // Не докупил (или сам встал) - теперь смотрит игру (внизу - кнопка «Сесть снова»).
    if (s['bustedOut'] == true && prev != null && prev['watching'] != true) {
      telegramHaptic('rigid');
    }

    setState(() {
      animateChanges(prev, s);
      showEmotes(s);
      // Сколько карт стола уже было видно - новые будем красиво переворачивать.
      int hand = s['handNumber'] as int;
      if (prev == null) {
        boardShownBefore = (s['board'] as List<dynamic>).length;
      } else if (hand != boardHand) {
        boardShownBefore = 0;
      } else {
        boardShownBefore = (prev['board'] as List<dynamic>).length;
      }
      boardHand = hand;
      int revealLeft = ((s['revealMsLeft'] ?? 0) as int);
      revealDeadline = revealLeft > 0 ? now + revealLeft : 0;
      revealTotalMs = ((s['revealSeconds'] ?? 20) as int) * 1000;
      rebuyDeadline = rebuyLeft > 0 ? now + rebuyLeft : 0;
      rebuyTotalMs = max(1000, ((s['rebuySeconds'] ?? 10) as int) * 1000);
      state = s;
      actionsKey = newActionsKey;
      if (myNewTurn) {
        raiseOpen = false;
        raiseValue = minRaiseTo;
      }
      if (actions == null) {
        raiseOpen = false;
      }
      if (msLeft > 0) {
        turnDeadline = now + msLeft;
        int full = (s['turnSeconds'] as int) * 1000;
        if (newTurnKey != turnKey) {
          turnTotalMs = max(full, msLeft);
        } else {
          turnTotalMs = max(turnTotalMs, msLeft);
        }
      } else {
        turnDeadline = 0;
      }
      turnKey = newTurnKey;
    });
  }

  void showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // Стол полный: заменить бота (если есть) или смотреть игру.
  Future<void> handleFull(Map<String, dynamic> info) async {
    if (!mounted || leaving) {
      return;
    }
    int bots = (info['bots'] ?? 0) as int;
    int watchers = (info['watchers'] ?? 0) as int;
    int maxWatchers = (info['maxWatchers'] ?? 3) as int;
    String code = (info['code'] ?? '').toString();
    String? choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('За столом нет мест'),
          content: Text(bots > 0
              ? 'Можно заменить одного из ботов ($bots) — сядете со следующей раздачи. Или просто посмотреть игру (зрителей $watchers из $maxWatchers).'
              : 'Можно посмотреть игру: зрителей $watchers из $maxWatchers. Когда место освободится — сядете за стол.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop('back'), child: const Text('Назад')),
            if (watchers < maxWatchers)
              TextButton(onPressed: () => Navigator.of(dialogContext).pop('watch'), child: const Text('Смотреть')),
            if (bots > 0)
              TextButton(onPressed: () => Navigator.of(dialogContext).pop('replace'), child: const Text('Заменить бота')),
          ],
        );
      },
    );
    if (!mounted) {
      return;
    }
    if (choice == 'watch' || choice == 'replace') {
      client.rejoin({'type': 'join', 'code': code, 'mode': choice});
      return;
    }
    leaving = true;
    client.close();
    Navigator.of(context).pop();
  }

  Future<void> handleFatal(String message) async {
    if (!mounted || leaving) {
      return;
    }
    leaving = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Игра окончена'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  // ------------------------------------------------------------ действия игрока

  Future<void> askLeave() async {
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Выйти из-за стола?'),
          content: Text(hostView()
              ? 'Ваше место освободится, а хозяином стола станет другой игрок.'
              : 'Ваше место за столом освободится.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Остаться'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Выйти'),
            ),
          ],
        );
      },
    );
    if (ok == true && mounted) {
      leaving = true;
      client.send({'type': 'leave'});
      Navigator.of(context).pop();
    }
  }

  void send(Map<String, dynamic> msg) {
    client.send(msg);
  }

  String inviteCode() {
    if (state == null) {
      return '····';
    }
    return (state!['code'] ?? '····').toString();
  }

  // Ссылка-приглашение: открывает игру прямо за этим столом.
  String inviteLink() {
    String code = inviteCode();
    if (client.botUsername.isNotEmpty) {
      return 'https://t.me/${client.botUsername}?startapp=$code';
    }
    return '${Uri.base.origin}/?room=$code';
  }

  Future<void> copyCode() async {
    await Clipboard.setData(ClipboardData(text: inviteCode()));
    showMessage('Код ${inviteCode()} скопирован');
  }

  // «Пригласить»: окно Telegram «Переслать в чат» с ссылкой на стол.
  Future<void> invite() async {
    String tableName = '';
    if (state != null) {
      tableName = state!['tableName'] as String;
    }
    String link = inviteLink();
    String text = 'Заходи играть в покер «$tableName»! Код стола: ${inviteCode()}';
    String shareUrl = 'https://t.me/share/url?url=${Uri.encodeComponent(link)}&text=${Uri.encodeComponent(text)}';
    if (!telegramOpenLink(shareUrl)) {
      // Не в Telegram - просто копируем приглашение.
      await Clipboard.setData(ClipboardData(text: '$text\n$link'));
      showMessage('Приглашение скопировано — отправьте его друзьям');
    }
  }

  // Округляем сумму повышения до малого блайнда (кроме олл-ина).
  int roundedRaise(int minTo, int maxTo) {
    int step = 1;
    if (state != null) {
      step = state!['smallBlind'] as int;
      if (step < 1) {
        step = 1;
      }
    }
    if (raiseValue >= maxTo - step / 2) {
      return maxTo;
    }
    int value = (raiseValue / step).round() * step;
    if (value < minTo) {
      value = minTo;
    }
    if (value > maxTo) {
      value = maxTo;
    }
    return value;
  }

  void sendRaise(int minTo, int maxTo) {
    int amount = roundedRaise(minTo, maxTo);
    if (amount >= maxTo) {
      act('allin', 0);
    } else {
      act('raise', amount);
    }
  }

  // Сделать ход. Повторное нажатие, пока ход летит на сервер, ничего не отправляет.
  void act(String action, int amount) {
    if (actionsKey.isEmpty || sentActionsKey == actionsKey) {
      return;
    }
    client.sendAction(action, amount);
    sentTimer?.cancel();
    sentTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && sentActionsKey.isNotEmpty) {
        setState(() {
          sentActionsKey = '';
        });
      }
    });
    setState(() {
      sentActionsKey = actionsKey;
      raiseOpen = false;
    });
  }

  double turnFraction() {
    if (turnDeadline <= 0 || turnTotalMs <= 0) {
      return 0;
    }
    int left = turnDeadline - DateTime.now().millisecondsSinceEpoch;
    double value = left / turnTotalMs;
    if (value < 0) {
      value = 0;
    }
    if (value > 1) {
      value = 1;
    }
    return value;
  }

  // ------------------------------------------------------------ меню (шестерёнка)

  void openSettings() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => const SettingsScreen(),
    ));
  }

  void showMenuSheet() {
    Map<String, dynamic>? s = state;
    if (s == null) {
      openSettings();
      return;
    }
    Map<String, dynamic>? me = findMe(s);
    List<Widget> tiles = [];

    void addTile(IconData icon, String title, VoidCallback action) {
      tiles.add(ListTile(
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontSize: 17)),
        onTap: () {
          Navigator.of(context).pop();
          action();
        },
      ));
    }

    addTile(Icons.style_outlined, 'Комбинации', () => openCombos(s, me));
    addTile(Icons.palette_outlined, 'Оформление', openSettings);
    if ((s['log'] as List<dynamic>).isNotEmpty) {
      addTile(Icons.history, 'История раздач', showLog);
    }
    if (hostView()) {
      bool paused = s['paused'] == true;
      if (s['gameStarted'] == true) {
        addTile(
          paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
          paused ? 'Продолжить игру' : 'Пауза после раздачи',
          () {
            send({'type': 'pause'});
          },
        );
      }
      addTile(Icons.toll_outlined, 'Изменить блайнды', showBlindsDialog);
      addTile(Icons.smart_toy_outlined, 'Добавить бота', addBot);
      addTile(Icons.person_remove_outlined, 'Убрать игрока', showKickDialog);
      addTile(Icons.qr_code_2, 'Код стола', showCode);
    }
    if (me != null && s['gameStarted'] == true) {
      if (me['sittingOut'] == true) {
        addTile(Icons.event_seat_outlined, 'Вернуться в игру', () {
          send({'type': 'sitout', 'value': false});
        });
      } else {
        addTile(Icons.coffee_outlined, 'Отойти от стола', () {
          send({'type': 'sitout', 'value': true});
        });
      }
    }
    addTile(Icons.logout, 'Выйти из-за стола', askLeave);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: tiles),
        );
      },
    );
  }

  Future<void> showBlindsDialog() async {
    Map<String, dynamic> s = state!;
    TextEditingController sbController = TextEditingController(text: '${s['smallBlind']}');
    TextEditingController bbController = TextEditingController(text: '${s['bigBlind']}');
    TextEditingController stackController = TextEditingController(text: '${s['startStack']}');
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Блайнды'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: sbController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Малый блайнд'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bbController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Большой блайнд'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: stackController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Фишек при докупке'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Сохранить'),
            ),
          ],
        );
      },
    );
    if (ok == true) {
      send({
        'type': 'settings',
        'smallBlind': int.tryParse(sbController.text.trim()) ?? 0,
        'bigBlind': int.tryParse(bbController.text.trim()) ?? 0,
        'startStack': int.tryParse(stackController.text.trim()) ?? 0,
        'turnSeconds': s['turnSeconds'],
      });
    }
    sbController.dispose();
    bbController.dispose();
    stackController.dispose();
  }

  void addBot() {
    telegramHaptic('light');
    send({'type': 'addBot'});
  }

  Future<void> showKickDialog() async {
    List<dynamic> players = state!['players'] as List<dynamic>;
    String? kickId = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        List<Widget> options = [];
        for (dynamic item in players) {
          Map<String, dynamic> p = item as Map<String, dynamic>;
          if (p['id'] == state!['you']) {
            continue;
          }
          String status = p['bot'] == true ? ' (бот)' : (p['connected'] == true ? '' : ' (не в сети)');
          options.add(SimpleDialogOption(
            onPressed: () {
              Navigator.of(dialogContext).pop(p['id'] as String);
            },
            child: Text('${p['name']}$status', style: const TextStyle(fontSize: 17)),
          ));
        }
        if (options.isEmpty) {
          options.add(const Padding(
            padding: EdgeInsets.all(16),
            child: Text('За столом больше никого нет'),
          ));
        }
        return SimpleDialog(title: const Text('Убрать игрока'), children: options);
      },
    );
    if (kickId != null) {
      send({'type': 'kick', 'playerId': kickId});
    }
  }

  void showCode() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Код стола'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(inviteCode(), style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w900, letterSpacing: 4)),
              const SizedBox(height: 8),
              const Text('Друзья нажимают «Войти по коду» и вводят его.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                invite();
              },
              child: const Text('Пригласить'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  void showLog() {
    List<dynamic> log = state!['log'] as List<dynamic>;
    List<Widget> lines = [];
    for (int i = log.length - 1; i >= 0; i--) {
      lines.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(log[i].toString()),
      ));
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: lines,
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ экран

  Map<String, dynamic>? findMe(Map<String, dynamic> s) {
    for (dynamic item in s['players'] as List<dynamic>) {
      Map<String, dynamic> p = item as Map<String, dynamic>;
      if (p['id'] == s['you']) {
        return p;
      }
    }
    return null;
  }

  bool isLobby(Map<String, dynamic> s) {
    return s['gameStarted'] != true && s['stage'] == 'waiting';
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Map<String, dynamic>? s = state;
    String title = 'Подключение…';
    if (s != null) {
      title = s['tableName'] as String;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && !leaving) {
          askLeave();
        }
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          // Телефон боком: шапка ниже, столу больше места.
          toolbarHeight: MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height * 1.3 ? 42 : null,
          leading: IconButton(
            onPressed: askLeave,
            icon: Icon(Icons.arrow_back_ios_new_rounded, color: d.text),
            tooltip: 'Выйти',
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              onPressed: showMenuSheet,
              icon: Icon(Icons.settings_outlined, color: d.text, size: 28),
              tooltip: 'Меню',
            ),
          ],
        ),
        body: ScreenBackground(
          child: SafeArea(
            // Карты стола рисуются колодой, которой сейчас играют.
            child: DeckSkin(skin: (s?['skin'] ?? 'classic').toString(), child: buildBody()),
          ),
        ),
      ),
    );
  }

  Widget buildBody() {
    PokerDesign d = designOf(context);
    Map<String, dynamic>? s = state;
    if (s == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: d.accent),
            const SizedBox(height: 16),
            Text('Подключаемся к столу…', style: TextStyle(color: d.text)),
            if (connectAttempt > 1) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  'Сервер не отвечает, пробуем ещё раз (попытка $connectAttempt)…',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: d.textMuted, fontSize: 13),
                ),
              ),
            ],
          ],
        ),
      );
    }
    Map<String, dynamic>? me = findMe(s);

    List<Widget> children = [];
    if (!connected) {
      children.add(Container(
        width: double.infinity,
        color: const Color(0xFFB26A00),
        padding: const EdgeInsets.all(6),
        child: const Text(
          'Связь потеряна, переподключаемся…',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white),
        ),
      ));
    }
    if (isLobby(s)) {
      children.add(Expanded(child: buildLobby(s)));
      return Column(children: children);
    }
    // Место под кнопками внизу - постоянной высоты: когда появляются кнопки хода, стол не прыгает.
    // Высокие панели (рейз, докупка) ложатся поверх низа стола.
    double reserve = me == null ? 0 : bottomReserve();
    children.add(Expanded(
      child: Padding(
        padding: EdgeInsets.only(bottom: reserve),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return buildTable(s, me, constraints);
          },
        ),
      ),
    ));
    if (me == null) {
      children.add(buildBottomArea(s, me));
      return Column(children: children);
    }
    return Stack(
      children: [
        Positioned.fill(child: Column(children: children)),
        Positioned(left: 0, right: 0, bottom: 0, child: buildBottomArea(s, me)),
      ],
    );
  }

  bool get wideScreen {
    Size size = MediaQuery.sizeOf(context);
    return size.width > size.height * 1.3;
  }

  // Высота места под кнопками внизу: строка с комбинацией и панель с кнопками хода.
  double bottomReserve() {
    if (wideScreen) {
      return panelMinHeight() + 10;
    }
    return 24 + panelMinHeight() + 16;
  }

  double panelMinHeight() {
    PokerDesign d = designOf(context);
    double buttons = wideScreen ? (d.lightActionBar ? 52 : 46) : (d.lightActionBar ? 64 : 58);
    return 5 + (wideScreen ? 6 : 10) + buttons;
  }

  // ------------------------------------------------------------ комната ожидания

  Widget buildLobby(Map<String, dynamic> s) {
    PokerDesign d = designOf(context);
    List<dynamic> players = s['players'] as List<dynamic>;
    int count = players.length;

    // Список игроков.
    List<Widget> rows = [];
    List<Map<String, dynamic>> ordered = [];
    for (dynamic item in players) {
      ordered.add(item as Map<String, dynamic>);
    }
    ordered.sort((a, b) => (a['seat'] as int).compareTo(b['seat'] as int));
    for (int i = 0; i < ordered.length; i++) {
      Map<String, dynamic> p = ordered[i];
      bool isMe = p['id'] == s['you'];
      if (i > 0) {
        rows.add(Divider(height: 1, color: d.surfaceBorder, indent: 76));
      }
      String statusText;
      Widget statusIcon;
      if (p['connected'] != true) {
        statusText = 'Не в сети';
        statusIcon = Icon(Icons.wifi_off, size: 16, color: d.textMuted);
      } else if (d.goldFrame) {
        statusText = 'Сидит';
        statusIcon = Icon(Icons.event_seat_outlined, size: 18, color: d.accent2);
      } else {
        statusText = 'Готов';
        statusIcon = Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(color: d.ready, shape: BoxShape.circle),
        );
      }
      rows.add(Appear(
        key: ValueKey<String>('lobby-${p['id']}'),
        child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? (d.goldFrame ? const Color(0x22D4AF6A) : const Color(0x22A78BFA)) : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            AvatarView(
              spec: (p['avatar'] ?? '').toString(),
              name: p['name'] as String,
              size: 50,
              frame: ((p['frame'] ?? '') as String).isEmpty ? 'none' : p['frame'] as String,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMe ? 'Вы' : p['name'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  if (((p['level'] ?? 0) as int) > 0)
                    Row(
                      children: [
                        RankBadge(level: p['level'] as int, size: 13),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            rankTitle(p['level'] as int),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: d.textMuted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  if (p['bot'] == true)
                    Row(
                      children: [
                        Icon(Icons.smart_toy_outlined, size: 14, color: d.textMuted),
                        const SizedBox(width: 5),
                        Text('Бот', style: TextStyle(color: d.textMuted, fontSize: 12)),
                      ],
                    )
                  else if (((p['title'] ?? '') as String).isNotEmpty) ...[
                    const SizedBox(height: 3),
                    TitleChip(
                      text: p['title'] as String,
                      fontSize: 11,
                      special: isSpecialTitleText(p['title'] as String),
                      color: (p['titleColor'] ?? '').toString(),
                    ),
                  ],
                ],
              ),
            ),
            statusIcon,
            const SizedBox(width: 8),
            Text(statusText, style: TextStyle(color: d.textMuted, fontSize: 15)),
            if (hostView() && p['bot'] == true)
              IconButton(
                onPressed: () {
                  send({'type': 'kick', 'playerId': p['id']});
                },
                icon: Icon(Icons.close_rounded, color: d.textMuted, size: 20),
                tooltip: 'Убрать бота',
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
      ));
    }

    Widget stat(IconData icon, String label, String value) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: d.accent2, size: 32),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: d.textMuted, fontSize: 13)),
              Text(value, style: TextStyle(color: d.text, fontSize: 28, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      );
    }

    List<Widget> items = [
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        child: Column(
          children: [
            Text('Код приглашения', style: TextStyle(color: d.textMuted, fontSize: 16)),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 40),
                Text(
                  inviteCode(),
                  style: TextStyle(color: d.text, fontSize: 58, fontWeight: FontWeight.w900, letterSpacing: 4),
                ),
                IconButton(
                  onPressed: copyCode,
                  icon: Icon(Icons.copy_rounded, color: d.accent2, size: 28),
                  tooltip: 'Скопировать',
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      AccentButton(
        label: d.goldFrame ? 'Пригласить друзей' : 'Пригласить',
        icon: Icons.person_add_alt_1_outlined,
        onPressed: invite,
      ),
      const SizedBox(height: 16),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: rows),
      ),
      const SizedBox(height: 22),
      const SpadeDivider(),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: stat(Icons.people_outline, 'Игроки', '$count/$maxSeats')),
          Container(width: 1, height: 48, color: d.surfaceBorder),
          Expanded(child: stat(Icons.toll_outlined, 'Блайнды', '${s['smallBlind']}/${s['bigBlind']}')),
        ],
      ),
      const SizedBox(height: 24),
    ];
    if (hostView()) {
      items.add(AccentButton(
        label: 'Начать игру',
        height: 64,
        fontSize: 24,
        onPressed: count >= 2
            ? () {
                send({'type': 'start'});
              }
            : null,
      ));
      if (count < 2) {
        items.add(const SizedBox(height: 8));
        items.add(Text(
          'Ждём хотя бы одного друга — или добавьте бота',
          textAlign: TextAlign.center,
          style: TextStyle(color: d.textMuted),
        ));
      }
      if (count < maxSeats) {
        items.add(const SizedBox(height: 12));
        items.add(SecondaryButton(
          label: 'Добавить бота',
          icon: Icons.smart_toy_outlined,
          height: 52,
          fontSize: 18,
          onPressed: addBot,
        ));
      }
    } else {
      if (s['watching'] == true) {
        // Зритель: видно, что он смотрит, и можно сесть на свободное место.
        items.add(buildWatcherPanel(s));
        items.add(const SizedBox(height: 6));
      }
      items.add(Panel(
        child: Text(
          'Ждём, когда хозяин начнёт игру',
          textAlign: TextAlign.center,
          style: TextStyle(color: d.text, fontSize: 17),
        ),
      ));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: items,
    );
  }

  // ------------------------------------------------------------ игровой стол

  bool isBettingStage(String stage) {
    return stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
  }

  // Какие карты подсветить: моя комбинация во время раздачи, комбинация победителя в конце.
  Set<String> myCoreCards(Map<String, dynamic> s, Map<String, dynamic>? me) {
    if (me == null || me['folded'] == true) {
      return {};
    }
    List<dynamic> myCards = me['cards'] as List<dynamic>;
    List<dynamic> board = s['board'] as List<dynamic>;
    if (myCards.length != 2 || board.length < 3) {
      return {};
    }
    List<PlayingCard> all = [
      for (dynamic code in myCards) PlayingCard.fromCode(code as String),
      for (dynamic code in board) PlayingCard.fromCode(code as String),
    ];
    HandValue v = evaluateBest(all);
    return {for (PlayingCard c in v.core) c.code};
  }

  Set<String> winnerCoreCards(Map<String, dynamic> s) {
    Set<String> result = {};
    for (dynamic item in s['players'] as List<dynamic>) {
      Map<String, dynamic> p = item as Map<String, dynamic>;
      if (((p['won'] ?? 0) as int) > 0) {
        for (dynamic code in (p['coreCards'] as List<dynamic>?) ?? const []) {
          result.add(code as String);
        }
      }
    }
    return result;
  }

  Color myGlow(PokerDesign d) => d.comboHighlight ?? (d.goldFrame ? d.accentLight : d.accent);
  static const Color winGlow = Color(0xFFFFD54F);

  Widget buildTable(Map<String, dynamic> s, Map<String, dynamic>? me, BoxConstraints constraints) {
    PokerDesign d = designOf(context);
    double w = constraints.maxWidth;
    double h = constraints.maxHeight;
    // Телефон боком: стол широкий и низкий, места - сверху и по бокам, свои карты - рядом с плашкой.
    bool landscape = w > h * 1.3;
    double cx = w / 2;
    double cy = h / 2;

    // Игроки по порядку мест, начиная с себя.
    List<Map<String, dynamic>> ordered = [];
    for (dynamic item in s['players'] as List<dynamic>) {
      ordered.add(item as Map<String, dynamic>);
    }
    ordered.sort((a, b) => (a['seat'] as int).compareTo(b['seat'] as int));
    int myIndex = -1;
    for (int i = 0; i < ordered.length; i++) {
      if (ordered[i]['id'] == s['you']) {
        myIndex = i;
      }
    }
    if (myIndex > 0) {
      List<Map<String, dynamic>> rotated = [];
      rotated.addAll(ordered.sublist(myIndex));
      rotated.addAll(ordered.sublist(0, myIndex));
      ordered = rotated;
    }

    String stage = s['stage'] as String;
    Set<String> highlightBoard = {};
    Color boardGlow = myGlow(d);
    if (stage == 'handover') {
      highlightBoard = winnerCoreCards(s);
      boardGlow = winGlow;
    } else if (isBettingStage(stage) || stage == 'showdown') {
      highlightBoard = myCoreCards(s, me);
    }

    // Мои карты и плашка «Вы».
    double heroCardW = landscape ? min(62.0, h * 0.26) : min(74.0, h * 0.15);
    double heroW = landscape ? heroCardW * 1.72 + 12 + 112 : max(132.0, heroCardW * 1.72 + 8);
    double heroH = landscape ? max(heroCardW * 1.5, 82.0) : 26 + heroCardW * 1.45 + 56;

    // Где сидят соперники.
    int n = ordered.length;
    int first = me != null ? 1 : 0;
    // Стоя: соперники в верхнем ряду и по бокам от меня внизу, а между ними - полоса во всю ширину
    // для карт стола. others - сколько мест раскладывать (у зрителя первый игрок сидит внизу по центру).
    int others = max(0, n - 1);
    int topCount = others <= 3 ? others : others - 2;
    bool lowRow = me == null || others >= 4;
    double seatW;
    double seatH;
    if (landscape) {
      seatW = min(100.0, w / 8.0);
      seatH = min(110.0, (h - 60) / 2);
    } else {
      seatW = topCount <= 3 ? min(104.0, w / 3.75) : min(104.0, (w - 6) / topCount - (topCount == 4 ? 4 : 3));
      // Места повыше, если под ними остаётся полоса для карт стола во всю ширину.
      double boardCardW = min(84.0, (w - 32) / 5);
      double need = boardSlotH + 6 + boardCardW * 1.4 + 8;
      seatH = 96;
      for (double sh = 146; sh >= 96; sh -= 2) {
        double bandTop = sh + 8;
        double bandBottom = (me != null ? h - heroH : h - 58 - sh) - 4;
        if (lowRow) {
          bandBottom = min(bandBottom, h - 58 - sh - 4);
        }
        if (bandBottom - bandTop >= need) {
          seatH = sh;
          break;
        }
      }
    }
    List<Offset> seatCenters = [];
    if (landscape) {
      // Сначала углы сверху, потом бока, потом верхний ряд ближе к центру: середина остаётся картам стола.
      double colX = seatW / 2 + 4;
      double topY = seatH / 2 + 2;
      double midY = topY + seatH + 4;
      List<Offset> slots = [
        Offset(colX, topY),
        Offset(w - colX, topY),
        Offset(colX, midY),
        Offset(w - colX, midY),
        Offset(colX + seatW + 8, topY),
        Offset(w - colX - seatW - 8, topY),
        // Седьмой соперник - внизу слева рядом со мной: верх по центру остаётся картам стола.
        Offset(colX + seatW + 8, h - seatH / 2 - 2),
      ];
      int opponents = n - first;
      List<int> order = opponents == 1 ? [1] : [0, 1, 2, 3, 4, 5, 6];
      List<Offset> picked = [for (int i = 0; i < opponents && i < order.length; i++) slots[order[i]]];
      // По кругу по часовой стрелке от меня: слева снизу вверх, потом сверху направо и вниз.
      picked.sort((a, b) {
        double angle(Offset o) {
          double t = atan2(o.dy - cy, o.dx - cx);
          return (t - pi / 2 + 4 * pi) % (2 * pi);
        }
        return angle(a).compareTo(angle(b));
      });
      seatCenters = picked;
    } else {
      // Телефон стоя: верхний ряд соперников, ещё двое - внизу по бокам от меня,
      // а вся полоса посередине, от края до края, - картам стола.
      double colX = seatW / 2 + 3;
      double y0 = seatH / 2 + 2;
      double yLow = h - 58 - seatH / 2;
      List<Offset> topRow = [
        if (topCount == 1) Offset(cx, y0),
        if (topCount >= 2)
          for (int i = 0; i < topCount; i++) Offset(colX + i * (w - 2 * colX) / (topCount - 1), y0),
      ];
      // По часовой стрелке от меня: слева внизу, верхний ряд слева направо, справа внизу.
      List<Offset> layout = others >= 4 ? [Offset(colX, yLow), ...topRow, Offset(w - colX, yLow)] : topRow;
      if (me != null) {
        seatCenters = layout;
      } else {
        // Зритель: первый игрок садится внизу, на место «Вы».
        seatCenters = n == 0 ? [] : [Offset(cx, yLow), ...layout];
      }
    }

    // Карты стола - настолько крупные, насколько позволяет свободное место.
    List<Rect> obstacles = [
      for (Offset c in seatCenters) Rect.fromCenter(center: c, width: seatW, height: seatH).inflate(4),
      if (me != null) Rect.fromLTWH(cx - heroW / 2, h - heroH, heroW, heroH).inflate(4),
      Rect.fromLTWH(4, h - 54, 52, 54),
      Rect.fromLTWH(w - 56, h - 54, 52, 54),
    ];
    // Сукно овального стола (у дизайнов, где стол - весь экран, ограничений нет).
    Rect tableRect = Rect.fromLTRB(4, landscape ? 4 : seatH * 0.28, w - 4, h - 2);
    Rect? felt = d.fullFelt ? null : tableRect.deflate(min(tableRect.width, tableRect.height) * 0.045 + 10);
    _BoardFit fit = fitBoard(w, h, obstacles, landscape, felt);

    potPos = landscape ? Offset(cx - fit.width / 2 + 52, fit.top + fit.cardW * 0.7) : Offset(cx, fit.top + boardSlotH - 16);
    List<Widget> children = [];
    // Стол: бортик и сукно.
    children.add(Positioned.fromRect(
      rect: tableRect,
      child: RepaintBoundary(child: CustomPaint(painter: TablePainter(d))),
    ));
    // Центр: банк и карты стола.
    children.add(Positioned(
      left: 0,
      right: 0,
      top: fit.top,
      child: Center(child: buildCenter(s, fit.cardW, landscape, highlightBoard, boardGlow)),
    ));
    for (int k = first; k < n && k - first < seatCenters.length; k++) {
      Offset c = seatCenters[k - first];
      Map<String, dynamic> p = ordered[k];
      seatPos[p['id'] as String] = c;
      children.add(Positioned(
        left: c.dx - seatW / 2,
        top: c.dy - seatH / 2,
        width: seatW,
        height: seatH,
        child: buildSeat(s, p, Offset(cx - c.dx, cy - c.dy)),
      ));
    }
    // Я внизу: крупные карты и плашка «Вы».
    if (me != null) {
      seatPos[me['id'] as String] = landscape ? Offset(cx + heroW / 2 - 56, h - heroH / 2) : Offset(cx, h - 46);
      children.add(Positioned(
        left: cx - heroW / 2,
        width: heroW,
        bottom: 0,
        child: buildHero(s, me, heroCardW, landscape),
      ));
    }
    // Кнопки по углам: смайлики и подсказка по комбинациям.
    if (me != null) {
      children.add(Positioned(
        left: 8,
        bottom: 6,
        child: roundButton(
          d,
          tooltip: 'Смайлики',
          onTap: showEmotePicker,
          child: const Smiley(index: 0, size: 28),
        ),
      ));
    }
    children.add(Positioned(
      right: 8,
      bottom: 6,
      child: roundButton(
        d,
        tooltip: 'Комбинации',
        onTap: () => openCombos(s, me),
        child: Text('?', style: TextStyle(color: d.text, fontSize: 22, fontWeight: FontWeight.w900)),
      ),
    ));
    // Смайлики над игроками.
    for (MapEntry<int, _Bubble> entry in bubbles.entries) {
      Offset? at = seatPos[entry.value.playerId];
      if (at == null) {
        continue;
      }
      bool mine = entry.value.playerId == s['you'];
      double top = mine ? at.dy - 150 : at.dy - seatH / 2 - 26;
      children.add(Positioned(
        key: ValueKey<int>(entry.key),
        left: at.dx - 26,
        top: max(0.0, top),
        child: IgnorePointer(child: _EmoteBubble(index: entry.value.emote)),
      ));
    }
    // Летящие фишки - поверх всего.
    for (_Flight f in flights) {
      children.add(_ChipFlight(key: ValueKey<int>(f.id), flight: f));
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  // Самые крупные карты стола, которые помещаются, не задевая игроков (и не вылезая за бортик), и где их поставить.
  final Map<String, _BoardFit> _fitCache = {};

  _BoardFit fitBoard(double w, double h, List<Rect> obstacles, bool landscape, Rect? felt) {
    String key = '${w.round()}x${h.round()}-$landscape-${felt?.size}-${obstacles.map((r) => '${r.left.round()},${r.top.round()}').join(';')}';
    _BoardFit? cached = _fitCache[key];
    if (cached != null) {
      return cached;
    }
    // Точка на сукне овального стола.
    bool onFelt(Offset p) {
      if (felt == null) {
        return true;
      }
      double dx = (p.dx - felt.center.dx) / (felt.width / 2);
      double dy = (p.dy - felt.center.dy) / (felt.height / 2);
      return dx * dx + dy * dy <= 1;
    }

    bool rectOnFelt(Rect r) => onFelt(r.topLeft) && onFelt(r.topRight) && onFelt(r.bottomLeft) && onFelt(r.bottomRight);

    double preferTop = landscape ? h * 0.42 : h * 0.30;
    _BoardFit best = _BoardFit(26, preferTop, 5 * 26 + 20);
    // Стоя - от края до края экрана (по 6 точек с боков), боком - рядом с банком.
    double widest = landscape ? 66 : min(84.0, ((w - 32) / 5).floorToDouble());
    for (double cardW = widest; cardW >= 26; cardW -= 2) {
      double cardsW = 5 * cardW + 20;
      double cardsH = cardW * 1.4;
      double width = landscape ? cardsW + 110 : max(cardsW, 160.0);
      // Банк и итоги раздачи - над картами (боком - слева от них).
      double above = landscape ? 0 : boardSlotH + 6;
      double below = 4;
      double height = above + cardsH + below;
      double centerTop = landscape ? (h - height) * 0.45 : h * 0.46 - height / 2;
      double? found;
      for (double shift = 0; shift <= h && found == null; shift += 4) {
        for (double top in [centerTop - shift, centerTop + shift]) {
          if (top < 2 || top + height > h - 2) {
            continue;
          }
          Rect r = Rect.fromLTWH(w / 2 - width / 2, top, width, height);
          if (r.left < 2 || obstacles.any((o) => o.overlaps(r))) {
            continue;
          }
          // На овальном столе карты (и банк над ними) не заезжают на бортик.
          Rect cards = Rect.fromLTWH(w / 2 - width / 2, top + above, width, cardsH);
          if (!rectOnFelt(cards) || (above > 0 && !rectOnFelt(Rect.fromLTWH(w / 2 - 75, top + 4, 150, above - 10)))) {
            continue;
          }
          found = top;
          break;
        }
      }
      if (found != null) {
        best = _BoardFit(cardW, found, width);
        break;
      }
    }
    if (_fitCache.length > 40) {
      _fitCache.clear();
    }
    _fitCache[key] = best;
    return best;
  }

  Widget roundButton(PokerDesign d, {required String tooltip, required VoidCallback onTap, required Widget child}) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: d.goldFrame ? const Color(0xCC0E271B) : const Color(0xCC1C1C20),
        shape: CircleBorder(side: BorderSide(color: d.goldFrame ? d.accent2 : d.surfaceBorder, width: 1.2)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Center(child: child)),
        ),
      ),
    );
  }

  void openCombos(Map<String, dynamic> s, Map<String, dynamic>? me) {
    int category = -1;
    bool royal = false;
    if (me != null) {
      List<dynamic> myCards = me['cards'] as List<dynamic>;
      List<dynamic> board = s['board'] as List<dynamic>;
      if (myCards.length == 2 && board.length >= 3) {
        HandValue v = evaluateBest([
          for (dynamic code in myCards) PlayingCard.fromCode(code as String),
          for (dynamic code in board) PlayingCard.fromCode(code as String),
        ]);
        category = v.category;
        royal = v.category == 8 && v.name == 'Роял-флеш';
      } else if (myCards.length == 2) {
        PlayingCard a = PlayingCard.fromCode(myCards[0] as String);
        PlayingCard b = PlayingCard.fromCode(myCards[1] as String);
        category = a.rank == b.rank ? 1 : 0;
      }
    }
    showCombosSheet(context, category: category, royal: royal);
  }

  void showEmotePicker() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Wrap(
              spacing: 14,
              runSpacing: 14,
              alignment: WrapAlignment.center,
              children: [
                for (int i = 0; i < smileyCount; i++)
                  Appear(
                    delayMs: 25 * i,
                    fromScale: 0.5,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        send({'type': 'emote', 'e': i});
                        telegramHaptic('light');
                      },
                      child: Smiley(index: i, size: 56),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Над картами стола (стоя) - строка высотой с плашку банка: банк, отсчёт вскрытия, итоги раздачи.
  static const double boardSlotH = 40;

  Widget buildCenter(Map<String, dynamic> s, double cardW, bool landscape, Set<String> highlight, Color glow) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    List<dynamic> board = s['board'] as List<dynamic>;
    Widget? paused = s['paused'] == true ? Text('Пауза', style: TextStyle(color: d.text)) : null;

    if (stage == 'waiting') {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Ждём игроков…', style: TextStyle(color: d.text, fontSize: 16)),
        if (paused != null) ...[const SizedBox(height: 6), paused],
      ]);
    }

    Widget? potPill;
    if (stage != 'handover') {
      potPill = Container(
        padding: const EdgeInsets.fromLTRB(10, 5, 14, 5),
        decoration: BoxDecoration(
          color: d.goldFrame ? const Color(0xDD0E271B) : const Color(0xDD1C1C20),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: d.goldFrame ? d.accent2 : d.surfaceBorder, width: 1.2),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ChipStack(width: 16, count: 2),
              const SizedBox(width: 6),
              Text('Банк ', style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800)),
              CountUp(
                value: s['potTotal'] as int,
                format: formatChips,
                style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      );
    }

    List<Widget> cards = [];
    for (int i = 0; i < 5; i++) {
      if (i > 0) {
        cards.add(const SizedBox(width: 5));
      }
      if (i < board.length) {
        String code = board[i] as String;
        int order = max(0, i - boardShownBefore);
        cards.add(GestureDetector(
          // Карту можно рассмотреть поближе.
          onTap: () => zoomCard(s, code),
          child: FlipCard(
            key: ValueKey<String>('board-${s['handNumber']}-$code'),
            code: code,
            width: cardW,
            flipIn: i >= boardShownBefore,
            delayMs: order * 140,
            highlight: highlight.contains(code) ? glow : null,
            dimmed: stage == 'handover' && highlight.isNotEmpty && !highlight.contains(code),
          ),
        ));
      } else {
        cards.add(CardSlot(width: cardW));
      }
    }
    Widget boardRow = Row(mainAxisSize: MainAxisSize.min, children: cards);

    Widget? showdownChip;
    if (stage == 'showdown') {
      showdownChip = Appear(
        key: ValueKey<String>('showdown-${s['handNumber']}'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(12)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.visibility_rounded, color: myGlow(d), size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: EveryFrame(builder: (context) {
                  int left = max(0, revealDeadline - DateTime.now().millisecondsSinceEpoch);
                  return Text(
                    'Вскрытие · ${(left / 1000).ceil()} с',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: d.text),
                  );
                }),
              ),
            ],
          ),
        ),
      );
    }

    List<Widget> results = [];
    if (stage == 'handover') {
      List<dynamic> lines = s['results'] as List<dynamic>;
      for (int i = 0; i < lines.length; i++) {
        results.add(Appear(
          key: ValueKey<String>('result-${s['handNumber']}-$i'),
          delayMs: 500 + i * 120,
          fromScale: 0.7,
          child: Container(
            margin: const EdgeInsets.only(top: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xCC000000),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: winGlow.withAlpha(120)),
            ),
            child: Text(
              lines[i].toString(),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: landscape ? 12 : 13, fontWeight: FontWeight.w800, color: d.goldFrame ? d.accentLight : d.accent),
            ),
          ),
        ));
      }
    }

    if (landscape) {
      // Боком банк и итоги раздачи - слева от карт, чтобы карты были выше.
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 104,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (potPill != null) potPill,
              if (showdownChip != null) ...[const SizedBox(height: 8), showdownChip],
              ...results,
              if (paused != null) Padding(padding: const EdgeInsets.only(top: 6), child: paused),
            ]),
          ),
          const SizedBox(width: 6),
          boardRow,
        ],
      );
    }

    // Стоя карты стола во всю ширину, а всё остальное - в строке над ними.
    // Если строк итогов несколько, лишние уходят вверх, а не сдвигают карты.
    List<Widget> slot = [
      if (paused != null) paused,
      if (stage == 'handover')
        ...results
      else
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (potPill != null) potPill,
            if (showdownChip != null) ...[const SizedBox(width: 8), Flexible(child: showdownChip)],
          ],
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: boardSlotH,
          child: OverflowBox(
            minHeight: 0,
            maxHeight: double.infinity,
            alignment: Alignment.bottomCenter,
            child: Column(mainAxisSize: MainAxisSize.min, children: slot),
          ),
        ),
        const SizedBox(height: 6),
        boardRow,
      ],
    );
  }

  // Открытая карта крупно: все открытые карты стола и свои, листать и крутить.
  void zoomCard(Map<String, dynamic> s, String code, {List<String> first = const []}) {
    List<String> codes = [...first];
    Map<String, dynamic>? me = findMe(s);
    if (me != null && first.isEmpty) {
      for (dynamic c in me['cards'] as List<dynamic>) {
        codes.add(c as String);
      }
    }
    for (dynamic c in s['board'] as List<dynamic>) {
      if (!codes.contains(c)) {
        codes.add(c as String);
      }
    }
    if (!codes.contains(code)) {
      codes.add(code);
    }
    telegramHaptic('light');
    String skin = (s['skin'] ?? 'classic').toString();
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, a, b) => FadeTransition(
        opacity: a,
        child: CardViewer(skin: skin, codes: codes, start: code),
      ),
    ));
  }

  // Подпись под игроком: олл-ин, выигрыш, фолд и т.д.
  String seatTag(Map<String, dynamic> s, Map<String, dynamic> p) {
    String stage = s['stage'] as String;
    bool betting = isBettingStage(stage);
    int won = p['won'] as int;
    if (stage == 'handover' && won > 0) {
      return '+${formatChips(won)}';
    }
    if (stage == 'showdown' && p['mustReveal'] == true) {
      return 'открывает…';
    }
    if ((stage == 'showdown' || stage == 'handover') && p['revealed'] == true && (p['handName'] ?? '') != '') {
      return p['handName'] as String;
    }
    if (p['connected'] != true) {
      return 'не в сети';
    }
    if (p['sittingOut'] == true) {
      return 'отошёл';
    }
    if ((p['stack'] as int) == 0 && !(p['inHand'] == true && (betting || stage == 'showdown'))) {
      Map<String, dynamic>? rebuying = s['rebuying'] as Map<String, dynamic>?;
      return rebuying != null && rebuying.containsKey(p['id']) ? 'докупает…' : 'без фишек';
    }
    if (p['allIn'] == true) {
      return 'Олл-ин';
    }
    String last = p['lastAction'] as String;
    if (last == 'Фолд' || last == 'Чек' || last == 'Вышел') {
      return last;
    }
    return '';
  }

  Widget tagWidget(String tag) {
    PokerDesign d = designOf(context);
    Color background = d.goldFrame ? const Color(0xCC0E271B) : const Color(0xCC1C1C20);
    Color color = d.text;
    if (tag == 'Олл-ин') {
      background = const Color(0xFFB71C1C);
      color = Colors.white;
    } else if (tag.startsWith('+')) {
      background = d.accent;
      color = d.onAccent;
    } else if (tag == 'открывает…') {
      background = const Color(0xCC4A3A00);
      color = winGlow;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: FadeTransition(opacity: animation, child: child)),
      child: Container(
        key: ValueKey<String>(tag),
        constraints: const BoxConstraints(maxWidth: 110),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
        child: Text(
          tag,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
        ),
      ),
    );
  }

  Widget betWidget(int bet) {
    PokerDesign d = designOf(context);
    return Appear(
      key: ValueKey<int>(bet),
      from: Offset.zero,
      fromScale: 0.6,
      durationMs: 260,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ChipStack(width: 16, count: 2),
          const SizedBox(width: 3),
          Text(
            formatChips(bet),
            style: TextStyle(color: d.text, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget dealerBadge() {
    PokerDesign d = designOf(context);
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: d.goldFrame ? d.accentLight : Colors.white,
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3)],
      ),
      child: const Text(
        'D',
        style: TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w900),
      ),
    );
  }

  // Аватарка игрока с рамкой; у того, чей ход, - кольцо таймера.
  Widget seatAvatar(Map<String, dynamic> p, double size, bool isTurn) {
    PokerDesign d = designOf(context);
    String spec = (p['avatar'] ?? '').toString();
    Widget avatar = AvatarView(
      spec: spec,
      name: p['name'] as String,
      size: size,
      frame: (p['frame'] ?? 'none').toString().isEmpty ? 'none' : (p['frame'] ?? 'none').toString(),
    );
    if (!isTurn) {
      return avatar;
    }
    bool staticGlow = perfFlag('pulse', 'anim') == 'static';
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (staticGlow)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: myGlow(d).withAlpha(150), blurRadius: 13, spreadRadius: 2)],
                ),
              ),
            )
          else
          Positioned.fill(
            child: Pulse(
              periodMs: 1400,
              builder: (context, t) => Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: myGlow(d).withAlpha((90 + 90 * t).round()), blurRadius: 8 + 10 * t, spreadRadius: 1 + 2 * t)],
                ),
              ),
            ),
          ),
          avatar,
          if (turnDeadline > 0)
            Positioned.fill(
              child: EveryFrame(
                builder: (context) => CustomPaint(painter: _TimerRingPainter(turnFraction(), myGlow(d))),
              ),
            ),
        ],
      ),
    );
  }

  Widget buildSeat(Map<String, dynamic> s, Map<String, dynamic> p, Offset towardCenter) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    bool betting = isBettingStage(stage);
    bool isTurn = betting && s['turnSeat'] == p['seat'] && s['runout'] != true;
    bool isDealer = s['dealerSeat'] == p['seat'] && (s['handNumber'] as int) > 0;
    bool folded = p['folded'] == true;
    bool away = p['connected'] != true || p['sittingOut'] == true;
    List<dynamic> cards = p['cards'] as List<dynamic>;
    bool hasCards = p['hasCards'] == true;
    int bet = p['bet'] as int;
    int level = ((p['level'] ?? 0) as int);
    const double avatar = 46;
    bool winner = stage == 'handover' && ((p['won'] ?? 0) as int) > 0;
    Set<String> core = {for (dynamic c in (p['coreCards'] as List<dynamic>?) ?? const []) c as String};

    String fadeMode = perfFlag('fade', 'layer');
    bool faded = (folded || away) && !isTurn;
    const Color clearScrim = Color(0x00000000);
    const Color darkScrim = Color(0x8C000000);
    Widget pill = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      foregroundDecoration: fadeMode == 'scrim'
          ? BoxDecoration(color: faded ? darkScrim : clearScrim, borderRadius: BorderRadius.circular(16))
          : null,
      constraints: const BoxConstraints(minWidth: 84, maxWidth: 104),
      padding: const EdgeInsets.fromLTRB(8, avatar * 0.34 + 2, 8, 4),
      decoration: BoxDecoration(
        color: d.goldFrame ? const Color(0xEE0E271B) : const Color(0xEE1C1C20),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: winner ? winGlow : (isTurn ? myGlow(d) : (d.goldFrame ? d.accent2 : d.surfaceBorder)),
          width: isTurn || winner ? 2.5 : 1.2,
        ),
        boxShadow: winner ? [BoxShadow(color: winGlow.withAlpha(120), blurRadius: 14)] : const [],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (level > 0) ...[RankBadge(level: level, size: 11), const SizedBox(width: 3)],
              if (p['bot'] == true) ...[Icon(Icons.smart_toy_outlined, size: 12, color: d.textMuted), const SizedBox(width: 3)],
              Flexible(
                child: Text(
                  p['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (p['bot'] != true && ((p['title'] ?? '') as String).isNotEmpty)
            Text(
              p['title'] as String,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: titleTextColor((p['titleColor'] ?? '').toString().isEmpty
                    ? (isSpecialTitleText(p['title'] as String) ? 'gold' : 'blue')
                    : p['titleColor'] as String),
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            ),
          CountUp(
            value: p['stack'] as int,
            format: formatChips,
            style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );

    Widget head = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Padding(padding: const EdgeInsets.only(top: avatar * 0.66), child: pill),
        seatAvatar(p, avatar, isTurn),
        if (fadeMode == 'scrim')
          IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: avatar,
              height: avatar,
              decoration: BoxDecoration(shape: BoxShape.circle, color: faded ? darkScrim : clearScrim),
            ),
          ),
        if (isDealer) Positioned(right: -4, top: avatar * 0.5, child: dealerBadge()),
      ],
    );

    // Карты: рубашкой вверх, а при вскрытии - переворачиваются. Ставка рядом.
    List<Widget> under = [];
    // Открытые карты крупнее рубашек: их нужно разглядеть. По нажатию - совсем крупно.
    double cardW = cards.isNotEmpty ? 30 : 22;
    if ((hasCards || cards.isNotEmpty) && stage != 'waiting') {
      for (int i = 0; i < 2; i++) {
        String? code = i < cards.length ? cards[i] as String : null;
        if (i > 0) {
          under.add(const SizedBox(width: 2));
        }
        Widget card = FlipCard(
          code: code,
          width: cardW,
          dimmed: folded,
          highlight: code != null && core.contains(code) ? (winner ? winGlow : myGlow(d)) : null,
        );
        if (code != null) {
          card = GestureDetector(
            onTap: () => zoomCard(s, code, first: [for (dynamic c in cards) c as String]),
            child: card,
          );
        }
        under.add(Appear(
          key: ValueKey<String>('deal-${s['handNumber']}-${p['id']}-$i'),
          delayMs: 80 + i * 90,
          durationMs: 420,
          from: towardCenter * 0.85,
          fromScale: 0.5,
          child: card,
        ));
      }
    }
    if (bet > 0) {
      if (under.isNotEmpty) {
        under.add(const SizedBox(width: 4));
      }
      under.add(betWidget(bet));
    }

    List<Widget> column = [head];
    if (under.isNotEmpty) {
      column.add(const SizedBox(height: 3));
      column.add(Row(mainAxisSize: MainAxisSize.min, children: under));
    }
    String tag = seatTag(s, p);
    if (tag.isNotEmpty) {
      column.add(const SizedBox(height: 3));
      column.add(p['mustReveal'] == true
          ? Pulse(builder: (context, t) => Opacity(opacity: 0.55 + 0.45 * t, child: tagWidget(tag)))
          : tagWidget(tag));
    }

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 350),
      opacity: faded && fadeMode == 'layer' ? 0.5 : 1.0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: column),
      ),
    );
  }

  // Моё место внизу стола: две крупные карты и плашка «Вы».
  Widget buildHero(Map<String, dynamic> s, Map<String, dynamic> me, double cardW, bool landscape) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    bool betting = isBettingStage(stage);
    bool isTurn = betting && s['turnSeat'] == me['seat'] && s['runout'] != true;
    bool isDealer = s['dealerSeat'] == me['seat'] && (s['handNumber'] as int) > 0;
    List<dynamic> myCards = me['cards'] as List<dynamic>;
    bool dim = me['folded'] == true;
    int bet = me['bet'] as int;
    int level = ((me['level'] ?? 0) as int);
    bool winner = stage == 'handover' && ((me['won'] ?? 0) as int) > 0;
    Set<String> core = winner
        ? {for (dynamic c in (me['coreCards'] as List<dynamic>?) ?? const []) c as String}
        : (stage == 'handover' ? <String>{} : myCoreCards(s, me));
    Color glow = winner ? winGlow : myGlow(d);

    List<Widget> column = [];
    Widget? cardsBox;
    String tag = seatTag(s, me);
    if (tag == 'открывает…') {
      tag = '';
    }
    if (bet > 0 || tag.isNotEmpty) {
      List<Widget> row = [];
      if (bet > 0) {
        row.add(betWidget(bet));
      }
      if (tag.isNotEmpty) {
        if (row.isNotEmpty) {
          row.add(const SizedBox(width: 6));
        }
        row.add(tagWidget(tag));
      }
      column.add(Row(mainAxisSize: MainAxisSize.min, children: row));
      column.add(const SizedBox(height: 4));
    }

    double cardsWidth = cardW * 1.72;
    if (myCards.length == 2 && stage != 'waiting') {
      Widget card(int i, double angle) {
        String code = myCards[i] as String;
        return Appear(
          key: ValueKey<String>('my-deal-${s['handNumber']}-$i'),
          delayMs: 60 + i * 110,
          durationMs: 450,
          from: const Offset(0, -160),
          fromScale: 0.4,
          child: Transform.rotate(
            angle: angle,
            child: GestureDetector(
              onTap: () => zoomCard(s, code),
              child: FlipCard(
                key: ValueKey<String>('my-card-${s['handNumber']}-$i'),
                code: code,
                width: cardW,
                dimmed: dim,
                flipIn: true,
                delayMs: 420 + i * 120,
                highlight: core.contains(code) ? glow : null,
              ),
            ),
          ),
        );
      }

      cardsBox = SizedBox(
        width: cardsWidth,
        height: cardW * 1.45,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(left: 0, top: 2, child: card(0, -0.12)),
            Positioned(left: cardW * 0.72, top: 0, child: card(1, 0.1)),
          ],
        ),
      );
      if (!landscape) {
        column.add(cardsBox);
      }
    }

    Widget pill = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: BoxDecoration(
        color: d.goldFrame ? const Color(0xF00E271B) : const Color(0xF01C1C20),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: winner ? winGlow : myGlow(d), width: isTurn || winner ? 3.5 : 2),
        boxShadow: isTurn || winner ? [BoxShadow(color: glow.withAlpha(110), blurRadius: 14)] : const [],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (level > 0) ...[RankBadge(level: level, size: 12), const SizedBox(width: 4)],
              Text('Вы', style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w800)),
            ],
          ),
          CountUp(
            value: me['stack'] as int,
            format: formatChips,
            style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
    column.add(Stack(
      clipBehavior: Clip.none,
      children: [
        pill,
        if (isDealer) Positioned(right: -10, top: -6, child: dealerBadge()),
      ],
    ));

    if (landscape) {
      // Боком: карты слева, плашка и ставка справа.
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (cardsBox != null) ...[cardsBox, const SizedBox(width: 12)],
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Column(mainAxisSize: MainAxisSize.min, children: column)),
        ],
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: column);
  }

  // ------------------------------------------------------------ кнопки внизу

  String myHandName(Map<String, dynamic> s, Map<String, dynamic> me) {
    List<dynamic> myCards = me['cards'] as List<dynamic>;
    List<dynamic> board = s['board'] as List<dynamic>;
    String handName = me['handName'] as String;
    if (handName.isEmpty && myCards.length == 2 && board.length >= 3) {
      List<PlayingCard> all = [];
      for (dynamic code in myCards) {
        all.add(PlayingCard.fromCode(code as String));
      }
      for (dynamic code in board) {
        all.add(PlayingCard.fromCode(code as String));
      }
      handName = evaluateBest(all).name;
    }
    if (handName.isEmpty && myCards.length == 2) {
      PlayingCard a = PlayingCard.fromCode(myCards[0] as String);
      PlayingCard b = PlayingCard.fromCode(myCards[1] as String);
      if (a.rank == b.rank) {
        handName = 'Пара ${rankNamePluralOf[a.rank]}';
      }
    }
    return handName;
  }

  // Зритель: смотрит игру, может сесть на свободное место или заменить бота.
  Widget buildWatcherPanel(Map<String, dynamic> s) {
    PokerDesign d = designOf(context);
    int free = (s['seatsFree'] ?? 0) as int;
    int bots = (s['botsCount'] ?? 0) as int;
    List<dynamic> watchers = (s['watchers'] as List<dynamic>?) ?? const [];
    int maxWatchers = (s['maxWatchers'] ?? 3) as int;
    String code = (s['code'] ?? '').toString();
    String status;
    Widget? button;
    bool busted = s['bustedOut'] == true;
    if (s['pending'] == true) {
      status = 'Вы заменили бота — сядете со следующей раздачи';
    } else if (free > 0) {
      status = 'Есть свободное место';
      button = AccentButton(
        label: busted ? 'Сесть снова — ${formatChips((s['startStack'] ?? 0) as int)} со счёта' : 'Сесть',
        height: 48,
        fontSize: busted ? 16 : 17,
        onPressed: () => client.rejoin({'type': 'join', 'code': code, 'mode': 'seat'}),
      );
    } else if (bots > 0) {
      status = 'Мест нет, но можно заменить бота';
      button = AccentButton(label: 'Заменить бота', height: 48, fontSize: 16, onPressed: () => client.rejoin({'type': 'join', 'code': code, 'mode': 'replace'}));
    } else {
      status = 'Мест нет — ждём, когда кто-то выйдет';
    }
    BoxDecoration box = BoxDecoration(
      color: d.surface.withAlpha(230),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: d.surfaceBorder),
    );
    if (busted) {
      // Не докупил фишки: крупная кнопка «Сесть снова» под текстом.
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: box,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.visibility_rounded, color: d.accent2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Фишки закончились — вы смотрите игру', style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800)),
                        Text(button != null ? 'Можно сесть снова, когда захотите' : '$status · зрителей ${watchers.length}/$maxWatchers',
                            style: TextStyle(color: d.textMuted, fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
              if (button != null) ...[const SizedBox(height: 10), button],
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: box,
        child: Row(
          children: [
            Icon(Icons.visibility_rounded, color: d.accent2),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Вы смотрите игру', style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800)),
                  Text('$status · зрителей ${watchers.length}/$maxWatchers', style: TextStyle(color: d.textMuted, fontSize: 13)),
                ],
              ),
            ),
            if (button != null) ...[const SizedBox(width: 8), SizedBox(width: 140, child: button)],
          ],
        ),
      ),
    );
  }

  Widget buildBottomArea(Map<String, dynamic> s, Map<String, dynamic>? me) {
    PokerDesign d = designOf(context);
    if (me == null) {
      return s['watching'] == true ? buildWatcherPanel(s) : const SizedBox(height: 8);
    }
    bool wide = wideScreen;
    Map<String, dynamic>? actions = s['actions'] as Map<String, dynamic>?;
    String handName = '';
    if (s['stage'] != 'waiting' && me['folded'] != true) {
      handName = myHandName(s, me);
    }
    Widget panel;
    String panelKey;
    bool tall = false;
    if (s['stage'] == 'showdown' && me['mustReveal'] == true) {
      panel = buildReveal(s);
      panelKey = 'reveal';
    } else if (actions != null && sentActionsKey != actionsKey) {
      panel = buildActions(s, actions);
      panelKey = 'actions-${raiseOpen ? 'raise' : 'main'}';
      tall = raiseOpen;
    } else if (rebuyDeadline > 0 && (me['stack'] as int) == 0) {
      panel = buildRebuy(s);
      panelKey = 'rebuy';
      tall = true;
    } else {
      panel = buildIdle(s, me);
      panelKey = 'idle';
    }
    if (panelKey == 'rebuy') {
      handName = ''; // раздача кончилась, фишек нет - комбинация уже ни к чему, панели нужно место
    }
    Widget hand = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Text(
        handName,
        key: ValueKey<String>(handName),
        textAlign: wide ? TextAlign.left : TextAlign.center,
        maxLines: wide ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: d.goldFrame ? d.accentLight : d.accent2, fontSize: 15, fontWeight: FontWeight.w800, height: 1.2),
      ),
    );
    Widget switcher = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      // Панели прижаты к низу: старая и новая не двигают друг друга.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomCenter,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey<String>(panelKey), child: panel),
    );
    Widget area;
    if (wide) {
      // Боком: комбинация слева, кнопки справа - одна строка.
      area = Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 2,
              child: SizedBox(height: panelMinHeight(), child: Align(alignment: Alignment.centerLeft, child: hand)),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: ConstrainedBox(constraints: BoxConstraints(minHeight: panelMinHeight()), child: switcher),
            ),
          ],
        ),
      );
    } else {
      area = Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!(tall && handName.isEmpty)) SizedBox(height: 24, child: Center(child: hand)),
            ConstrainedBox(constraints: BoxConstraints(minHeight: panelMinHeight()), child: switcher),
          ],
        ),
      );
    }
    // Рейз и докупка выше обычного места: лежат на подложке поверх низа стола.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: tall ? [d.background.withAlpha(0), d.background, d.background] : [d.background.withAlpha(0), d.background.withAlpha(0), d.background.withAlpha(0)],
          stops: const [0, 0.14, 1],
        ),
      ),
      child: area,
    );
  }

  // Вскрытие: открыть свои карты (иначе откроются сами через 20 секунд).
  Widget buildReveal(Map<String, dynamic> s) {
    PokerDesign d = designOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EveryFrame(builder: (context) {
          int left = max(0, revealDeadline - DateTime.now().millisecondsSinceEpoch);
          return LinearProgressIndicator(
            value: revealTotalMs > 0 ? (left / revealTotalMs).clamp(0.0, 1.0) : 0,
            minHeight: 5,
            borderRadius: BorderRadius.circular(3),
            color: winGlow,
            backgroundColor: const Color(0x33FFFFFF),
          );
        }),
        SizedBox(height: wideScreen ? 6 : 10),
        Pulse(
          builder: (context, t) => Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: myGlow(d).withAlpha((70 + 90 * t).round()), blurRadius: 10 + 10 * t)],
            ),
            child: AccentButton(
              label: 'Открыть карты',
              icon: Icons.visibility_rounded,
              height: wideScreen ? 46 : 58,
              fontSize: 20,
              onPressed: () {
                telegramHaptic('medium');
                send({'type': 'reveal'});
              },
            ),
          ),
        ),
      ],
    );
  }

  // Кончились фишки: 10 секунд, чтобы докупить. Не успел - встаёшь из-за стола и смотришь.
  Widget buildRebuy(Map<String, dynamic> s) {
    PokerDesign d = designOf(context);
    int startStack = (s['startStack'] ?? 0) as int;
    const Color urgent = Color(0xFFFF5A4F);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EveryFrame(builder: (context) {
          int left = max(0, rebuyDeadline - DateTime.now().millisecondsSinceEpoch);
          int seconds = (left / 1000).ceil();
          bool hurry = left <= 3000;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.timer_outlined, size: 20, color: hurry ? urgent : d.accent2),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Фишки закончились — докупите, иначе станете зрителем',
                      style: TextStyle(color: d.textMuted, fontSize: 14, height: 1.15),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$seconds с',
                    style: TextStyle(color: hurry ? urgent : d.text, fontSize: 20, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              LinearProgressIndicator(
                value: (left / rebuyTotalMs).clamp(0.0, 1.0),
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
                color: hurry ? urgent : d.accent2,
                backgroundColor: const Color(0x33FFFFFF),
              ),
            ],
          );
        }),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: SecondaryButton(
                label: 'Смотреть',
                icon: Icons.visibility_outlined,
                height: wideScreen ? 46 : 54,
                fontSize: 16,
                onPressed: () {
                  telegramHaptic('light');
                  send({'type': 'spectate'});
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Pulse(
                builder: (context, t) => Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: d.accent.withAlpha((50 + 80 * t).round()), blurRadius: 8 + 10 * t)],
                  ),
                  child: AccentButton(
                    label: startStack > 0 ? 'Докупить ${formatChips(startStack)}' : 'Докупить',
                    height: wideScreen ? 46 : 54,
                    fontSize: 17,
                    onPressed: () {
                      telegramHaptic('medium');
                      send({'type': 'rebuy'});
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget buildActions(Map<String, dynamic> s, Map<String, dynamic> a) {
    PokerDesign d = designOf(context);
    bool canCheck = a['canCheck'] == true;
    bool canRaise = a['canRaise'] == true;
    bool isFirstBet = a['isFirstBet'] == true;
    int callAmount = a['callAmount'] as int;
    int minTo = a['minRaiseTo'] as int;
    int maxTo = a['maxRaiseTo'] as int;
    int myStack = maxTo - (a['myBet'] as int);
    bool wide = wideScreen;
    double buttonH = wide ? 46 : 58;

    List<Widget> column = [];
    if (turnDeadline > 0) {
      column.add(EveryFrame(
        builder: (context) => LinearProgressIndicator(
          value: turnFraction(),
          minHeight: 5,
          borderRadius: BorderRadius.circular(3),
          color: turnFraction() < 0.25 ? const Color(0xFFFF6B6B) : d.accent,
          backgroundColor: const Color(0x33FFFFFF),
        ),
      ));
      column.add(SizedBox(height: wide ? 6 : 10));
    }

    if (raiseOpen && canRaise && maxTo > minTo) {
      int value = roundedRaise(minTo, maxTo);
      int pot = s['potTotal'] as int;
      int currentBet = s['currentBet'] as int;
      int potAfterCall = pot + callAmount;
      int halfPot = currentBet + potAfterCall ~/ 2;
      int fullPot = currentBet + potAfterCall;
      double sliderValue = raiseValue;
      if (sliderValue < minTo) {
        sliderValue = minTo.toDouble();
      }
      if (sliderValue > maxTo) {
        sliderValue = maxTo.toDouble();
      }

      Widget slider = Slider(
        value: sliderValue,
        min: minTo.toDouble(),
        max: maxTo.toDouble(),
        onChanged: (double v) {
          setState(() {
            raiseValue = v;
          });
        },
      );
      Widget valueText = SizedBox(
        width: 80,
        child: Text(
          formatChips(value),
          textAlign: TextAlign.right,
          style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
        ),
      );
      List<Widget> quick = [
        quickButton('Мин', minTo, minTo, maxTo),
        quickButton('½ банка', halfPot, minTo, maxTo),
        quickButton('Банк', fullPot, minTo, maxTo),
        quickButton('Олл-ин', maxTo, minTo, maxTo),
      ];
      if (wide) {
        // Боком: быстрые суммы и сумма в одной строке, ползунок - между «Назад» и «Рейз» (ниже).
        column.add(Row(children: [...quick, valueText]));
        column.add(const SizedBox(height: 6));
      } else {
        column.add(Row(children: [Expanded(child: slider), valueText]));
        column.add(Row(children: quick));
        column.add(const SizedBox(height: 10));
      }
      String label;
      if (value >= maxTo) {
        label = 'Олл-ин ${formatChips(maxTo)}';
      } else if (isFirstBet) {
        label = 'Ставка ${formatChips(value)}';
      } else {
        label = 'Рейз до ${formatChips(value)}';
      }
      Widget confirm = AccentButton(
        label: label,
        height: wide ? buttonH : 56,
        fontSize: wide ? 17 : 19,
        onPressed: () {
          sendRaise(minTo, maxTo);
        },
      );
      column.add(Row(
        children: [
          SizedBox(
            width: wide ? 96 : 100,
            child: SecondaryButton(
              label: 'Назад',
              height: wide ? buttonH : 56,
              fontSize: 17,
              onPressed: () {
                setState(() {
                  raiseOpen = false;
                });
              },
            ),
          ),
          const SizedBox(width: 10),
          if (wide) ...[
            Expanded(child: slider),
            const SizedBox(width: 10),
            SizedBox(width: 210, child: confirm),
          ] else
            Expanded(child: confirm),
        ],
      ));
      return Column(mainAxisSize: MainAxisSize.min, children: column);
    }

    if (d.lightActionBar) {
      // «Релиз»: белая панель с тремя кнопками, как в мобильных покер-румах.
      String callText = canCheck ? 'Чек' : (callAmount >= myStack ? 'Олл-ин' : 'Колл');
      String callSub = canCheck ? '' : formatChips(callAmount);
      List<Widget> items = [
        if (!canCheck) lightActionButton(Icons.close_rounded, 'Пас', '', () => act('fold', 0)),
        lightActionButton(Icons.check_rounded, callText, callSub, () => act(canCheck ? 'check' : 'call', 0)),
        if (canRaise)
          lightActionButton(
            Icons.arrow_upward_rounded,
            maxTo <= minTo ? 'Олл-ин' : (isFirstBet ? 'Ставка' : 'Рейз'),
            maxTo <= minTo ? formatChips(maxTo) : formatChips(minTo),
            () {
              if (maxTo <= minTo) {
                act('allin', 0);
              } else {
                setState(() {
                  raiseOpen = true;
                  raiseValue = minTo.toDouble();
                });
              }
            },
          ),
      ];
      column.add(Container(
        height: wide ? 52 : 64,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Row(children: items),
      ));
      return Column(mainAxisSize: MainAxisSize.min, children: column);
    }

    List<Widget> buttons = [];
    if (!canCheck) {
      buttons.add(Expanded(
        child: PokerButton(
          label: 'Пас',
          height: buttonH,
          fontSize: 19,
          background: d.foldButton,
          foreground: d.onFoldButton,
          borderColor: d.festive ? d.accent2 : (d.goldFrame ? null : d.surfaceBorder),
          onPressed: () {
            act('fold', 0);
          },
        ),
      ));
    }
    String callLabel;
    if (canCheck) {
      callLabel = 'Чек';
    } else if (callAmount >= myStack) {
      callLabel = 'Олл-ин ${formatChips(callAmount)}';
    } else {
      callLabel = 'Колл ${formatChips(callAmount)}';
    }
    if (buttons.isNotEmpty) {
      buttons.add(const SizedBox(width: 10));
    }
    buttons.add(Expanded(
      child: PokerButton(
        label: callLabel,
        height: buttonH,
        fontSize: 19,
        background: d.callButton,
        foreground: d.onCallButton,
        borderColor: d.festive ? d.accent2 : (d.goldFrame ? null : d.surfaceBorder),
        onPressed: () {
          act(canCheck ? 'check' : 'call', 0);
        },
      ),
    ));
    if (canRaise) {
      buttons.add(const SizedBox(width: 10));
      if (maxTo <= minTo) {
        // Фишек хватает только на олл-ин.
        buttons.add(Expanded(
          child: AccentButton(
            label: 'Олл-ин',
            height: buttonH,
            fontSize: 19,
            onPressed: () {
              act('allin', 0);
            },
          ),
        ));
      } else {
        buttons.add(Expanded(
          child: AccentButton(
            label: isFirstBet ? 'Ставка' : 'Рейз',
            height: buttonH,
            fontSize: 19,
            onPressed: () {
              setState(() {
                raiseOpen = true;
                raiseValue = minTo.toDouble();
              });
            },
          ),
        ));
      }
    }
    column.add(Row(children: buttons));
    return Column(mainAxisSize: MainAxisSize.min, children: column);
  }

  Widget lightActionButton(IconData icon, String label, String sub, VoidCallback onTap) {
    const Color red = Color(0xFFD9443A);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          telegramHaptic('light');
          onTap();
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: red, size: wideScreen ? 20 : 26),
            Text(label, style: const TextStyle(color: red, fontSize: 14, fontWeight: FontWeight.w600, height: 1.1)),
            if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 12, height: 1.1)),
          ],
        ),
      ),
    );
  }

  Widget quickButton(String label, int amount, int minTo, int maxTo) {
    int value = amount;
    if (value < minTo) {
      value = minTo;
    }
    if (value > maxTo) {
      value = maxTo;
    }
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SecondaryButton(
          label: label,
          height: wideScreen ? 34 : 40,
          fontSize: 14,
          onPressed: () {
            setState(() {
              raiseValue = value.toDouble();
            });
          },
        ),
      ),
    );
  }

  // Когда не мой ход: статус и кнопки «Докупить» / «Вернуться».
  Widget buildIdle(Map<String, dynamic> s, Map<String, dynamic> me) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    bool betting = isBettingStage(stage) || stage == 'showdown';
    bool inHand = me['inHand'] == true;
    int stack = me['stack'] as int;
    String status;
    Widget? button;

    if (stack == 0 && !(betting && inHand)) {
      status = 'У вас закончились фишки';
      button = AccentButton(
        label: 'Докупить',
        height: wideScreen ? 42 : 50,
        fontSize: 17,
        onPressed: () {
          send({'type': 'rebuy'});
        },
      );
    } else if (me['sittingOut'] == true) {
      status = 'Вы отошли — карты не раздаются';
      button = AccentButton(
        label: 'Вернуться',
        height: wideScreen ? 42 : 50,
        fontSize: 17,
        onPressed: () {
          send({'type': 'sitout', 'value': false});
        },
      );
    } else if (stage == 'waiting') {
      status = 'Ждём игроков…';
    } else if (stage == 'showdown') {
      status = inHand && me['folded'] != true ? 'Карты открыты — ждём остальных…' : 'Вскрытие карт…';
    } else if (stage == 'handover') {
      status = s['paused'] == true ? 'Пауза' : 'Следующая раздача скоро…';
    } else if (!inHand) {
      status = 'Вы сыграете со следующей раздачи';
    } else if (s['runout'] == true) {
      status = 'Все в олл-ине — открываем карты';
    } else if (sentActionsKey.isNotEmpty && sentActionsKey == actionsKey) {
      status = 'Ход отправлен…';
    } else {
      String who = '';
      for (dynamic item in s['players'] as List<dynamic>) {
        Map<String, dynamic> p = item as Map<String, dynamic>;
        if (p['seat'] == s['turnSeat']) {
          who = p['name'] as String;
        }
      }
      status = me['folded'] == true ? 'Вы сбросили карты. Ходит: $who' : 'Ходит: $who';
    }

    List<Widget> row = [
      Expanded(
        child: Text(status, style: TextStyle(color: d.textMuted, fontSize: 15)),
      ),
    ];
    if (button != null) {
      row.add(const SizedBox(width: 10));
      row.add(SizedBox(width: 150, child: button));
    }
    return SizedBox(height: wideScreen ? 46 : 58, child: Row(children: row));
  }
}

// Рисует стол: бортик и сукно.
class TablePainter extends CustomPainter {
  final PokerDesign d;

  TablePainter(this.d);

  @override
  void paint(Canvas canvas, Size size) {
    if (d.fullFelt) {
      return; // «Релиз»: стол - весь экран
    }
    Rect outer = Offset.zero & size;
    // Тень под столом: несколько полупрозрачных овалов вместо размытия - размытие дорого перерисовывать каждый кадр.
    for (int i = 3; i >= 1; i--) {
      canvas.drawOval(
        outer.shift(const Offset(0, 5)).inflate(i * 2.5),
        Paint()..color = Color.fromARGB(34, 0, 0, 0),
      );
    }
    // Бортик.
    canvas.drawOval(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [d.rimInner, d.rimOuter],
        ).createShader(outer),
    );
    double rimWidth = min(size.width, size.height) * 0.045 + 6;
    Rect felt = outer.deflate(rimWidth);
    // Сукно чуть светлее в центре.
    canvas.drawOval(
      felt,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(d.felt, Colors.white, 0.08)!, d.felt],
        ).createShader(felt),
    );
    canvas.drawOval(
      felt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x66000000),
    );
    // Тонкая линия на сукне (в «Классике»).
    if (d.feltLine != const Color(0x00000000)) {
      Rect line = felt.deflate(felt.shortestSide * 0.09);
      canvas.drawOval(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = d.feltLine,
      );
    }
    if (d.festive) {
      // «Новый год»: тёплая гирлянда по деревянному бортику.
      paintGarland(canvas, outer.deflate(rimWidth / 2), bulbs: 40, size: max(2.0, rimWidth * 0.14));
    }
  }

  @override
  bool shouldRepaint(covariant TablePainter oldDelegate) {
    return oldDelegate.d.id != d.id;
  }
}

// ------------------------------------------------------------ анимации стола

class _Flight {
  final int id;
  final Offset from;
  final Offset to;
  final int delayMs;

  _Flight(this.id, this.from, this.to, this.delayMs);
}

class _Bubble {
  final String playerId;
  final int emote;

  _Bubble(this.playerId, this.emote);
}

// Фишки летят по дуге: ставки - в банк, банк - победителю.
class _ChipFlight extends StatefulWidget {
  final _Flight flight;

  const _ChipFlight({super.key, required this.flight});

  @override
  State<_ChipFlight> createState() => _ChipFlightState();
}

class _ChipFlightState extends State<_ChipFlight> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.flight.delayMs), () {
      if (mounted) {
        controller.forward();
      }
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        double t = Curves.easeInOutCubic.transform(controller.value);
        Offset p = Offset.lerp(widget.flight.from, widget.flight.to, t)!;
        p = p.translate(0, -36 * sin(pi * t));
        double opacity = controller.value == 0 ? 0 : (t > 0.85 ? (1 - t) / 0.15 : 1);
        return Positioned(
          left: p.dx - 11,
          top: p.dy - 11,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(scale: 1 + 0.25 * sin(pi * t), child: child),
            ),
          ),
        );
      },
      child: const ChipStack(width: 22, count: 3),
    );
  }
}

// Смайлик над игроком: выпрыгивает, покачивается и исчезает.
class _EmoteBubble extends StatefulWidget {
  final int index;

  const _EmoteBubble({required this.index});

  @override
  State<_EmoteBubble> createState() => _EmoteBubbleState();
}

class _EmoteBubbleState extends State<_EmoteBubble> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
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
      builder: (context, child) {
        double v = controller.value;
        double pop = Curves.elasticOut.transform((v / 0.25).clamp(0.0, 1.0));
        double fade = v > 0.82 ? 1 - (v - 0.82) / 0.18 : 1;
        double wobble = sin(v * 18) * 0.08 * (1 - v);
        return Opacity(
          opacity: fade.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -18 * v),
            child: Transform.rotate(angle: wobble, child: Transform.scale(scale: 0.3 + 0.7 * pop, child: child)),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: const BoxDecoration(
          color: Color(0xEEFFFFFF),
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: Smiley(index: widget.index, size: 44),
      ),
    );
  }
}

// Кольцо таймера хода вокруг аватарки.
class _TimerRingPainter extends CustomPainter {
  final double fraction;
  final Color color;

  _TimerRingPainter(this.fraction, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    double stroke = 3.5;
    Rect rect = (Offset.zero & size).deflate(-stroke / 2 - 1);
    Color c = fraction < 0.25 ? const Color(0xFFFF6B6B) : color;
    canvas.drawArc(
      rect,
      -pi / 2,
      2 * pi * fraction,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = c,
    );
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter oldDelegate) {
    return oldDelegate.fraction != fraction || oldDelegate.color != color;
  }
}

// Размер и место карт стола.
class _BoardFit {
  final double cardW;
  final double top;
  final double width;

  _BoardFit(this.cardW, this.top, this.width);
}
