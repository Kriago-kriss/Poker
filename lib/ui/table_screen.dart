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
import 'design.dart';
import 'settings_screen.dart';
import 'widgets.dart';

// 1480 -> "1 480"
String formatChips(int value) {
  String digits = value.abs().toString();
  String result = '';
  int count = 0;
  for (int i = digits.length - 1; i >= 0; i--) {
    result = digits[i] + result;
    count++;
    if (count % 3 == 0 && i > 0) {
      result = ' $result';
    }
  }
  if (value < 0) {
    result = '-$result';
  }
  return result;
}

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
  Timer? ticker;

  // Таймер хода.
  int turnDeadline = 0; // время на этом телефоне, когда ход закончится
  int turnTotalMs = 0;
  String turnKey = '';

  // Панель повышения ставки.
  bool raiseOpen = false;
  double raiseValue = 0;
  String actionsKey = '';

  @override
  void initState() {
    super.initState();
    client = PokerClient(
      url: serverSocketUrl(),
      hello: helloMessage(),
      enter: widget.enter,
    );
    client.onState = handleState;
    client.onError = showMessage;
    client.onFatal = handleFatal;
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

    // Каждые 250 мс перерисовываем полоску таймера хода.
    ticker = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (mounted && turnDeadline > 0) {
        setState(() {});
      }
    });
  }

  // Хозяин ли этот телефон (так говорит сервер).
  bool hostView() {
    return state != null && state!['isHost'] == true;
  }

  @override
  void dispose() {
    ticker?.cancel();
    client.close();
    super.dispose();
  }

  // ------------------------------------------------------------ события от сервера

  void handleState(Map<String, dynamic> s) {
    if (!mounted) {
      return;
    }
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

    setState(() {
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
      client.sendAction('allin', 0);
    } else {
      client.sendAction('raise', amount);
    }
    setState(() {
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
          String status = p['connected'] == true ? '' : ' (не в сети)';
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
          child: SafeArea(child: buildBody()),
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
    } else {
      children.add(Expanded(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return buildTable(s, me, constraints);
          },
        ),
      ));
      children.add(buildBottomArea(s, me));
    }
    return Column(children: children);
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
      rows.add(Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? (d.goldFrame ? const Color(0x22D4AF6A) : const Color(0x22A78BFA)) : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            PlayerAvatar(
              name: p['name'] as String,
              colorIndex: p['seat'] as int,
              size: 48,
              imageUrl: (p['avatar'] ?? '').toString(),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                isMe ? 'Вы' : p['name'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            statusIcon,
            const SizedBox(width: 8),
            Text(statusText, style: TextStyle(color: d.textMuted, fontSize: 15)),
          ],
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
          'Ждём хотя бы одного друга',
          textAlign: TextAlign.center,
          style: TextStyle(color: d.textMuted),
        ));
      }
    } else {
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

  Widget buildTable(Map<String, dynamic> s, Map<String, dynamic>? me, BoxConstraints constraints) {
    PokerDesign d = designOf(context);
    double w = constraints.maxWidth;
    double h = constraints.maxHeight;
    double seatW = min(100.0, w / 4.0);
    double seatH = min(116.0, h / 3.4);
    double cx = w / 2;
    double cy = h / 2;
    double rx = max(40.0, w / 2 - seatW / 2 - 2);
    double ry = max(40.0, h / 2 - seatH / 2 - 2);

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

    List<Widget> children = [];
    // Стол: бортик и сукно.
    children.add(Positioned(
      left: 4,
      right: 4,
      top: seatH * 0.28,
      bottom: 2,
      child: CustomPaint(painter: TablePainter(d)),
    ));
    // Центр: банк и карты стола.
    children.add(Positioned.fill(
      child: Align(
        alignment: const Alignment(0, -0.08),
        child: buildCenter(s, w, seatW),
      ),
    ));
    // Соперники по эллипсу. Место внизу - моё.
    int n = ordered.length;
    int first = me != null ? 1 : 0;
    for (int k = first; k < n; k++) {
      double angle = pi / 2 + k * 2 * pi / n;
      double x = cx + rx * cos(angle);
      double y = cy + ry * sin(angle);
      children.add(Positioned(
        left: x - seatW / 2,
        top: y - seatH / 2,
        width: seatW,
        height: seatH,
        child: buildSeat(s, ordered[k]),
      ));
    }
    // Я внизу: крупные карты и плашка «Вы».
    if (me != null) {
      double cardW = min(58.0, h * 0.14);
      double heroW = 124;
      children.add(Positioned(
        left: cx - heroW / 2,
        width: heroW,
        bottom: 0,
        child: buildHero(s, me, cardW),
      ));
    }
    return Stack(children: children);
  }

  Widget buildCenter(Map<String, dynamic> s, double w, double seatW) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    List<dynamic> board = s['board'] as List<dynamic>;
    double cardW = (w - 2 * seatW - 30) / 5.4;
    if (cardW > 48) {
      cardW = 48;
    }
    if (cardW < 26) {
      cardW = 26;
    }
    List<Widget> column = [];

    if (stage == 'waiting') {
      column.add(Text('Ждём игроков…', style: TextStyle(color: d.text, fontSize: 16)));
    } else {
      if (stage != 'handover') {
        column.add(Container(
          padding: const EdgeInsets.fromLTRB(10, 5, 14, 5),
          decoration: BoxDecoration(
            color: d.goldFrame ? const Color(0xDD0E271B) : const Color(0xDD1C1C20),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: d.goldFrame ? d.accent2 : d.surfaceBorder, width: 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ChipStack(width: 16, count: 2),
              const SizedBox(width: 6),
              Text(
                'Банк ${formatChips(s['potTotal'] as int)}',
                style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ));
        column.add(const SizedBox(height: 10));
      }
      List<Widget> cards = [];
      for (int i = 0; i < 5; i++) {
        if (i > 0) {
          cards.add(const SizedBox(width: 5));
        }
        if (i < board.length) {
          cards.add(CardFace(code: board[i] as String, width: cardW));
        } else {
          cards.add(CardSlot(width: cardW));
        }
      }
      column.add(Row(mainAxisSize: MainAxisSize.min, children: cards));
      if (stage == 'handover') {
        column.add(const SizedBox(height: 8));
        for (dynamic line in s['results'] as List<dynamic>) {
          column.add(Container(
            margin: const EdgeInsets.only(top: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xCC000000),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              line.toString(),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: d.goldFrame ? d.accentLight : d.accent),
            ),
          ));
        }
      }
    }
    if (s['paused'] == true) {
      column.add(const SizedBox(height: 6));
      column.add(Text('Пауза', style: TextStyle(color: d.text)));
    }
    // Не залезаем на места игроков по бокам.
    double maxWidth = w - 2 * seatW - 12;
    if (maxWidth < 160) {
      maxWidth = 160;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Column(mainAxisSize: MainAxisSize.min, children: column),
    );
  }

  // Подпись под игроком: олл-ин, выигрыш, фолд и т.д.
  String seatTag(Map<String, dynamic> s, Map<String, dynamic> p) {
    String stage = s['stage'] as String;
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    int won = p['won'] as int;
    if (stage == 'handover' && won > 0) {
      return '+${formatChips(won)}';
    }
    if (p['connected'] != true) {
      return 'не в сети';
    }
    if (p['sittingOut'] == true) {
      return 'отошёл';
    }
    if ((p['stack'] as int) == 0 && !(p['inHand'] == true && betting)) {
      return 'без фишек';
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
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Text(tag, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
    );
  }

  Widget betWidget(int bet) {
    PokerDesign d = designOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ChipStack(width: 16, count: 2),
        const SizedBox(width: 3),
        Text(
          formatChips(bet),
          style: TextStyle(color: d.text, fontSize: 12, fontWeight: FontWeight.w800),
        ),
      ],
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

  Widget buildSeat(Map<String, dynamic> s, Map<String, dynamic> p) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    bool isTurn = betting && s['turnSeat'] == p['seat'];
    bool isDealer = s['dealerSeat'] == p['seat'] && (s['handNumber'] as int) > 0;
    bool folded = p['folded'] == true;
    bool away = p['connected'] != true || p['sittingOut'] == true;
    List<dynamic> cards = p['cards'] as List<dynamic>;
    bool hasCards = p['hasCards'] == true;
    int bet = p['bet'] as int;
    const double avatar = 42;

    Widget pill = Container(
      constraints: const BoxConstraints(minWidth: 84, maxWidth: 100),
      padding: const EdgeInsets.fromLTRB(10, avatar * 0.34 + 2, 10, 4),
      decoration: BoxDecoration(
        color: d.goldFrame ? const Color(0xEE0E271B) : const Color(0xEE1C1C20),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isTurn ? d.accent : (d.goldFrame ? d.accent2 : d.surfaceBorder),
          width: isTurn ? 2.5 : 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            p['name'] as String,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w800),
          ),
          Text(
            formatChips(p['stack'] as int),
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
        PlayerAvatar(
          name: p['name'] as String,
          colorIndex: p['seat'] as int,
          size: avatar,
          highlighted: isTurn,
          imageUrl: (p['avatar'] ?? '').toString(),
        ),
        if (isDealer) Positioned(right: -4, top: avatar * 0.5, child: dealerBadge()),
      ],
    );

    // Карты (рубашкой вверх или открытые на вскрытии) и ставка.
    List<Widget> under = [];
    const double cardW = 22;
    if (cards.isNotEmpty && stage != 'waiting') {
      under.add(CardFace(code: cards[0] as String, width: cardW, dimmed: folded));
      under.add(const SizedBox(width: 2));
      under.add(CardFace(code: cards[1] as String, width: cardW, dimmed: folded));
    } else if (hasCards) {
      under.add(const CardBack(width: cardW));
      under.add(const SizedBox(width: 2));
      under.add(const CardBack(width: cardW));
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
      column.add(tagWidget(tag));
    }
    if (isTurn && turnDeadline > 0) {
      column.add(const SizedBox(height: 3));
      column.add(SizedBox(
        width: 80,
        child: LinearProgressIndicator(
          value: turnFraction(),
          minHeight: 4,
          borderRadius: BorderRadius.circular(2),
          color: d.accent,
          backgroundColor: const Color(0x33FFFFFF),
        ),
      ));
    }

    return Opacity(
      opacity: (folded || away) && !isTurn ? 0.5 : 1.0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: column),
      ),
    );
  }

  // Моё место внизу стола: две крупные карты и плашка «Вы».
  Widget buildHero(Map<String, dynamic> s, Map<String, dynamic> me, double cardW) {
    PokerDesign d = designOf(context);
    String stage = s['stage'] as String;
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    bool isTurn = betting && s['turnSeat'] == me['seat'];
    bool isDealer = s['dealerSeat'] == me['seat'] && (s['handNumber'] as int) > 0;
    List<dynamic> myCards = me['cards'] as List<dynamic>;
    bool dim = me['folded'] == true;
    int bet = me['bet'] as int;

    List<Widget> column = [];
    String tag = seatTag(s, me);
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
      column.add(SizedBox(
        width: cardsWidth,
        height: cardW * 1.45,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 2,
              child: Transform.rotate(
                angle: -0.12,
                child: CardFace(code: myCards[0] as String, width: cardW, dimmed: dim),
              ),
            ),
            Positioned(
              left: cardW * 0.72,
              top: 0,
              child: Transform.rotate(
                angle: 0.1,
                child: CardFace(code: myCards[1] as String, width: cardW, dimmed: dim),
              ),
            ),
          ],
        ),
      ));
    }

    Widget pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      decoration: BoxDecoration(
        color: d.goldFrame ? const Color(0xF00E271B) : const Color(0xF01C1C20),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: d.accent, width: isTurn ? 3.5 : 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Вы', style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w800)),
          Text(
            formatChips(me['stack'] as int),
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

  Widget buildBottomArea(Map<String, dynamic> s, Map<String, dynamic>? me) {
    PokerDesign d = designOf(context);
    if (me == null) {
      return const SizedBox(height: 8);
    }
    Map<String, dynamic>? actions = s['actions'] as Map<String, dynamic>?;
    String handName = '';
    if (s['stage'] != 'waiting') {
      handName = myHandName(s, me);
    }
    List<Widget> column = [];
    if (handName.isNotEmpty) {
      column.add(Text(
        handName,
        textAlign: TextAlign.center,
        style: TextStyle(color: d.goldFrame ? d.accentLight : d.accent2, fontSize: 15, fontWeight: FontWeight.w800),
      ));
      column.add(const SizedBox(height: 6));
    }
    if (actions != null) {
      column.add(buildActions(s, actions));
    } else {
      column.add(buildIdle(s, me));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: column,
      ),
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

    List<Widget> column = [];
    if (turnDeadline > 0) {
      column.add(LinearProgressIndicator(
        value: turnFraction(),
        minHeight: 5,
        borderRadius: BorderRadius.circular(3),
        color: d.accent,
        backgroundColor: const Color(0x33FFFFFF),
      ));
      column.add(const SizedBox(height: 10));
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

      column.add(Row(
        children: [
          Expanded(
            child: Slider(
              value: sliderValue,
              min: minTo.toDouble(),
              max: maxTo.toDouble(),
              onChanged: (double v) {
                setState(() {
                  raiseValue = v;
                });
              },
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              formatChips(value),
              textAlign: TextAlign.right,
              style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ));
      column.add(Row(
        children: [
          quickButton('Мин', minTo, minTo, maxTo),
          quickButton('½ банка', halfPot, minTo, maxTo),
          quickButton('Банк', fullPot, minTo, maxTo),
          quickButton('Олл-ин', maxTo, minTo, maxTo),
        ],
      ));
      column.add(const SizedBox(height: 10));
      String label;
      if (value >= maxTo) {
        label = 'Олл-ин ${formatChips(maxTo)}';
      } else if (isFirstBet) {
        label = 'Ставка ${formatChips(value)}';
      } else {
        label = 'Рейз до ${formatChips(value)}';
      }
      column.add(Row(
        children: [
          SizedBox(
            width: 100,
            child: SecondaryButton(
              label: 'Назад',
              height: 56,
              fontSize: 17,
              onPressed: () {
                setState(() {
                  raiseOpen = false;
                });
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AccentButton(
              label: label,
              height: 56,
              fontSize: 19,
              onPressed: () {
                sendRaise(minTo, maxTo);
              },
            ),
          ),
        ],
      ));
      return Column(mainAxisSize: MainAxisSize.min, children: column);
    }

    List<Widget> buttons = [];
    if (!canCheck) {
      buttons.add(Expanded(
        child: PokerButton(
          label: 'Пас',
          height: 58,
          fontSize: 19,
          background: d.foldButton,
          foreground: d.onFoldButton,
          borderColor: d.goldFrame ? null : d.surfaceBorder,
          onPressed: () {
            client.sendAction('fold', 0);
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
        height: 58,
        fontSize: 19,
        background: d.callButton,
        foreground: d.onCallButton,
        borderColor: d.goldFrame ? null : d.surfaceBorder,
        onPressed: () {
          client.sendAction(canCheck ? 'check' : 'call', 0);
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
            height: 58,
            fontSize: 19,
            onPressed: () {
              client.sendAction('allin', 0);
            },
          ),
        ));
      } else {
        buttons.add(Expanded(
          child: AccentButton(
            label: isFirstBet ? 'Ставка' : 'Рейз',
            height: 58,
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
          height: 40,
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
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    bool inHand = me['inHand'] == true;
    int stack = me['stack'] as int;
    String status;
    Widget? button;

    if (stack == 0 && !(betting && inHand)) {
      status = 'У вас закончились фишки';
      button = AccentButton(
        label: 'Докупить',
        height: 50,
        fontSize: 17,
        onPressed: () {
          send({'type': 'rebuy'});
        },
      );
    } else if (me['sittingOut'] == true) {
      status = 'Вы отошли — карты не раздаются';
      button = AccentButton(
        label: 'Вернуться',
        height: 50,
        fontSize: 17,
        onPressed: () {
          send({'type': 'sitout', 'value': false});
        },
      );
    } else if (stage == 'waiting') {
      status = 'Ждём игроков…';
    } else if (stage == 'handover') {
      status = s['paused'] == true ? 'Пауза' : 'Следующая раздача скоро…';
    } else if (!inHand) {
      status = 'Вы сыграете со следующей раздачи';
    } else if (s['runout'] == true) {
      status = 'Все в олл-ине — открываем карты';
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
    return SizedBox(height: 58, child: Row(children: row));
  }
}

// Рисует стол: бортик и сукно.
class TablePainter extends CustomPainter {
  final PokerDesign d;

  TablePainter(this.d);

  @override
  void paint(Canvas canvas, Size size) {
    Rect outer = Offset.zero & size;
    // Тень под столом.
    canvas.drawOval(
      outer.shift(const Offset(0, 6)),
      Paint()
        ..color = const Color(0x88000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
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
  }

  @override
  bool shouldRepaint(covariant TablePainter oldDelegate) {
    return oldDelegate.d.id != d.id;
  }
}
