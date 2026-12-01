import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/cards.dart';
import '../game/hand_eval.dart';
import '../net/client.dart';
import '../net/discovery.dart';
import '../net/server.dart';
import 'card_widget.dart';

// Экран игры за столом. Всё, что здесь показывается, приходит от сервера в state.
class TableScreen extends StatefulWidget {
  final String host;
  final String playerId;
  final String name;
  final String hostToken;
  final PokerServer? server; // есть только у хозяина стола

  const TableScreen({
    super.key,
    required this.host,
    required this.playerId,
    required this.name,
    required this.hostToken,
    required this.server,
  });

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  late PokerClient client;
  Map<String, dynamic>? state;
  bool connected = false;
  bool leaving = false;
  List<String> myIps = [];
  Timer? ticker;

  // Таймер хода.
  int turnDeadline = 0; // время на этом телефоне, когда ход закончится
  int turnTotalMs = 0;
  String turnKey = '';

  // Панель повышения ставки.
  bool raiseOpen = false;
  double raiseValue = 0;
  String actionsKey = '';

  bool get isHost {
    return widget.server != null;
  }

  @override
  void initState() {
    super.initState();
    client = PokerClient(
      host: widget.host,
      playerId: widget.playerId,
      name: widget.name,
      hostToken: widget.hostToken,
    );
    client.onState = handleState;
    client.onError = handleError;
    client.onFatal = handleFatal;
    client.onConnectionChanged = (bool value) {
      if (mounted) {
        setState(() {
          connected = value;
        });
      }
    };
    client.connect();

    // Каждые 250 мс перерисовываем полоску таймера хода.
    ticker = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (mounted && turnDeadline > 0) {
        setState(() {});
      }
    });

    if (isHost) {
      loadIps();
    }
  }

  Future<void> loadIps() async {
    List<String> ips = await myIpAddresses();
    if (mounted) {
      setState(() {
        myIps = ips;
      });
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    client.close();
    widget.server?.stop();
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

  void handleError(String message) {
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
            FilledButton(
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
      Navigator.of(context).pop();
    }
  }

  // ------------------------------------------------------------ действия игрока

  Future<void> askLeave() async {
    bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Выйти из-за стола?'),
          content: Text(isHost
              ? 'Вы хозяин стола: игра закончится у всех игроков.'
              : 'Ваше место за столом освободится.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Остаться'),
            ),
            FilledButton(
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

  // ------------------------------------------------------------ меню хозяина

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
              TextField(
                controller: bbController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Большой блайнд'),
              ),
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
            FilledButton(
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
          if (p['id'] == widget.playerId) {
            continue;
          }
          String status = p['connected'] == true ? '' : ' (не в сети)';
          options.add(SimpleDialogOption(
            onPressed: () {
              Navigator.of(dialogContext).pop(p['id'] as String);
            },
            child: Text('${p['name']}$status', style: const TextStyle(fontSize: 16)),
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

  void showAddress() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Адрес стола'),
          content: Text(
            'Друзья нажимают «Найти стол» или вводят IP:\n\n${myIps.isEmpty ? 'нет сети' : myIps.join('\n')}',
            style: const TextStyle(fontSize: 16),
          ),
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
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: lines,
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ экран

  @override
  Widget build(BuildContext context) {
    Map<String, dynamic>? s = state;
    String title = 'Подключение…';
    String subtitle = widget.host;
    if (s != null) {
      title = s['tableName'] as String;
      subtitle = 'Блайнды ${s['smallBlind']}/${s['bigBlind']}';
      if ((s['handNumber'] as int) > 0) {
        subtitle = '$subtitle · раздача №${s['handNumber']}';
      }
    }

    List<Widget> appBarActions = [];
    if (s != null) {
      appBarActions.add(IconButton(
        onPressed: showLog,
        icon: const Icon(Icons.history),
        tooltip: 'История',
      ));
    }
    if (s != null && isHost) {
      bool paused = s['paused'] == true;
      appBarActions.add(PopupMenuButton<String>(
        onSelected: (String value) {
          if (value == 'pause') {
            send({'type': 'pause'});
          } else if (value == 'blinds') {
            showBlindsDialog();
          } else if (value == 'kick') {
            showKickDialog();
          } else if (value == 'address') {
            showAddress();
          }
        },
        itemBuilder: (menuContext) {
          return [
            PopupMenuItem(value: 'pause', child: Text(paused ? 'Продолжить игру' : 'Пауза после раздачи')),
            const PopupMenuItem(value: 'blinds', child: Text('Изменить блайнды')),
            const PopupMenuItem(value: 'kick', child: Text('Убрать игрока')),
            const PopupMenuItem(value: 'address', child: Text('Адрес стола')),
          ];
        },
      ));
    }
    appBarActions.add(IconButton(
      onPressed: askLeave,
      icon: const Icon(Icons.logout),
      tooltip: 'Выйти',
    ));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && !leaving) {
          askLeave();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF13261C),
          automaticallyImplyLeading: false,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
          actions: appBarActions,
        ),
        body: SafeArea(child: buildBody()),
      ),
    );
  }

  Widget buildBody() {
    Map<String, dynamic>? s = state;
    if (s == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Подключаемся к ${widget.host}…'),
          ],
        ),
      );
    }

    Map<String, dynamic>? me;
    for (dynamic item in s['players'] as List<dynamic>) {
      Map<String, dynamic> p = item as Map<String, dynamic>;
      if (p['id'] == s['you']) {
        me = p;
      }
    }

    List<Widget> children = [];
    if (!connected) {
      children.add(Container(
        width: double.infinity,
        color: const Color(0xFFB26A00),
        padding: const EdgeInsets.all(6),
        child: const Text('Связь потеряна, переподключаемся…', textAlign: TextAlign.center),
      ));
    }
    if (isHost && s['gameStarted'] != true) {
      children.add(buildHostBanner(s));
    }
    children.add(Expanded(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return buildTable(s, constraints);
        },
      ),
    ));
    children.add(buildMyPanel(s, me));
    return Column(children: children);
  }

  Widget buildHostBanner(Map<String, dynamic> s) {
    int count = (s['players'] as List<dynamic>).length;
    String ips = myIps.isEmpty ? '…' : myIps.join(', ');
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1F3A2B),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Друзья: «Найти стол» в приложении или ввести IP:'),
          Text(ips, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFFE8C770))),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: count >= 2
                ? () {
                    send({'type': 'start'});
                  }
                : null,
            icon: const Icon(Icons.play_arrow),
            label: Text(count >= 2 ? 'Начать игру ($count игр.)' : 'Ждём хотя бы одного друга…'),
          ),
        ],
      ),
    );
  }

  // Стол: зелёный овал, карты в центре, игроки по кругу. Вы всегда внизу.
  Widget buildTable(Map<String, dynamic> s, BoxConstraints constraints) {
    double w = constraints.maxWidth;
    double h = constraints.maxHeight;
    // На маленьких экранах места игроков уменьшаются.
    double seatW = min(96.0, w / 4.0);
    double seatH = min(96.0, h / 4.0);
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
    // Сукно стола.
    children.add(Positioned(
      left: seatW * 0.3,
      right: seatW * 0.3,
      top: seatH * 0.4,
      bottom: seatH * 0.4,
      child: ClipOval(
        child: Container(
          color: const Color(0xFF5D3A1A),
          padding: const EdgeInsets.all(7),
          child: ClipOval(
            child: Container(color: const Color(0xFF1B6B36)),
          ),
        ),
      ),
    ));
    // Центр: банк и карты стола.
    children.add(Positioned.fill(
      child: Center(child: buildCenter(s, w)),
    ));
    // Места игроков по эллипсу.
    int n = ordered.length;
    for (int k = 0; k < n; k++) {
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
    return Stack(children: children);
  }

  Widget buildCenter(Map<String, dynamic> s, double w) {
    String stage = s['stage'] as String;
    List<dynamic> board = s['board'] as List<dynamic>;
    double cardW = min(40.0, w * 0.085);
    List<Widget> column = [];

    if (stage == 'waiting') {
      String text = 'Ожидание начала игры';
      if (s['gameStarted'] == true) {
        text = 'Ждём игроков…';
      }
      column.add(Text(text, style: const TextStyle(color: Colors.white70)));
    } else {
      if (stage != 'handover') {
        column.add(Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0x66000000),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Банк: ${s['potTotal']}',
            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFE8C770)),
          ),
        ));
        column.add(const SizedBox(height: 6));
      }
      List<Widget> cards = [];
      for (int i = 0; i < 5; i++) {
        if (i > 0) {
          cards.add(const SizedBox(width: 4));
        }
        if (i < board.length) {
          cards.add(CardFace(code: board[i] as String, width: cardW));
        } else {
          cards.add(CardSlot(width: cardW));
        }
      }
      column.add(Row(mainAxisSize: MainAxisSize.min, children: cards));
      if (stage == 'handover') {
        column.add(const SizedBox(height: 6));
        for (dynamic line in s['results'] as List<dynamic>) {
          column.add(Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xAA000000),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              line.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFFFD54F)),
            ),
          ));
        }
      }
    }
    if (s['paused'] == true) {
      column.add(const SizedBox(height: 6));
      column.add(const Text('⏸ Пауза', style: TextStyle(color: Colors.white70)));
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: w * 0.62),
      child: Column(mainAxisSize: MainAxisSize.min, children: column),
    );
  }

  Widget buildSeat(Map<String, dynamic> s, Map<String, dynamic> p) {
    String stage = s['stage'] as String;
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    bool isTurn = betting && s['turnSeat'] == p['seat'];
    bool isDealer = s['dealerSeat'] == p['seat'] && (s['handNumber'] as int) > 0;
    bool isMe = p['id'] == s['you'];
    bool folded = p['folded'] == true;
    bool away = p['connected'] != true || p['sittingOut'] == true;
    List<dynamic> cards = p['cards'] as List<dynamic>;
    bool hasCards = p['hasCards'] == true;

    // Карты игрока (маленькие).
    const double cardW = 22;
    Widget cardsRow;
    if (cards.isNotEmpty && (stage != 'waiting')) {
      cardsRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CardFace(code: cards[0] as String, width: cardW, dimmed: folded),
          const SizedBox(width: 2),
          CardFace(code: cards[1] as String, width: cardW, dimmed: folded),
        ],
      );
    } else if (hasCards) {
      cardsRow = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CardBack(width: cardW),
          SizedBox(width: 2),
          CardBack(width: cardW),
        ],
      );
    } else {
      cardsRow = const SizedBox(height: cardW * 1.4);
    }

    // Подпись под игроком: последнее действие, выигрыш или статус.
    String footer = p['lastAction'] as String;
    Color footerColor = const Color(0xFF263238);
    int won = p['won'] as int;
    if (stage == 'handover' && won > 0) {
      footer = '+$won';
      footerColor = const Color(0xFF8D6E00);
    } else if (p['connected'] != true) {
      footer = 'не в сети';
    } else if (p['sittingOut'] == true) {
      footer = 'отошёл';
    } else if ((p['stack'] as int) == 0 && !(p['inHand'] == true && betting)) {
      footer = 'без фишек';
    } else if (p['allIn'] == true) {
      footerColor = const Color(0xFFB71C1C);
    }

    Color borderColor = const Color(0x55FFFFFF);
    if (isTurn) {
      borderColor = const Color(0xFFFFD54F);
    } else if (isMe) {
      borderColor = const Color(0xFF81C784);
    }

    List<Widget> column = [
      cardsRow,
      const SizedBox(height: 2),
      Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 92,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xDD0B140F),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor, width: isTurn ? 2.5 : 1),
            ),
            child: Column(
              children: [
                Text(
                  p['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Text(
                  '${p['stack']}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFFE8C770)),
                ),
              ],
            ),
          ),
          if (isDealer)
            Positioned(
              right: -6,
              top: -6,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Text(
                  'D',
                  style: TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    ];
    if (footer.isNotEmpty) {
      column.add(const SizedBox(height: 2));
      column.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: footerColor, borderRadius: BorderRadius.circular(8)),
        child: Text(footer, style: const TextStyle(fontSize: 11)),
      ));
    }
    if (isTurn && turnDeadline > 0) {
      column.add(const SizedBox(height: 2));
      column.add(SizedBox(
        width: 80,
        child: LinearProgressIndicator(
          value: turnFraction(),
          minHeight: 3,
          color: const Color(0xFFFFD54F),
          backgroundColor: const Color(0x33FFFFFF),
        ),
      ));
    }

    return Opacity(
      opacity: (folded || away) && !isTurn ? 0.55 : 1.0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: column),
      ),
    );
  }

  // Нижняя панель: мои карты, моя комбинация и кнопки.
  Widget buildMyPanel(Map<String, dynamic> s, Map<String, dynamic>? me) {
    if (me == null) {
      return const SizedBox(
        height: 60,
        child: Center(child: Text('Вы не за столом')),
      );
    }
    List<dynamic> myCards = me['cards'] as List<dynamic>;
    List<dynamic> board = s['board'] as List<dynamic>;

    // Название моей комбинации.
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

    Widget cardsWidget;
    if (myCards.length == 2) {
      bool dim = me['folded'] == true;
      cardsWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CardFace(code: myCards[0] as String, width: 50, dimmed: dim),
          const SizedBox(width: 4),
          CardFace(code: myCards[1] as String, width: 50, dimmed: dim),
        ],
      );
    } else {
      cardsWidget = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CardSlot(width: 50),
          SizedBox(width: 4),
          CardSlot(width: 50),
        ],
      );
    }

    Map<String, dynamic>? actions = s['actions'] as Map<String, dynamic>?;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: const BoxDecoration(
        color: Color(0xFF13261C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              cardsWidget,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me['name'] as String, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Фишки: ${me['stack']}', style: const TextStyle(color: Color(0xFFE8C770))),
                    if (handName.isNotEmpty)
                      Text(handName, style: const TextStyle(color: Color(0xFF81C784), fontSize: 13)),
                    if ((me['rebuys'] as int) > 0)
                      Text('Докупок: ${me['rebuys']}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (actions != null) buildActions(s, actions) else buildIdle(s, me),
        ],
      ),
    );
  }

  Widget buildActions(Map<String, dynamic> s, Map<String, dynamic> a) {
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
        minHeight: 4,
        color: const Color(0xFFFFD54F),
        backgroundColor: const Color(0x33FFFFFF),
      ));
      column.add(const SizedBox(height: 8));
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
            width: 70,
            child: Text(
              '$value',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
      column.add(const SizedBox(height: 6));
      String label;
      if (value >= maxTo) {
        label = 'Олл-ин $maxTo';
      } else if (isFirstBet) {
        label = 'Ставка $value';
      } else {
        label = 'Рейз до $value';
      }
      column.add(Row(
        children: [
          OutlinedButton(
            onPressed: () {
              setState(() {
                raiseOpen = false;
              });
            },
            child: const Text('Назад'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: () {
                  sendRaise(minTo, maxTo);
                },
                child: Text(label, style: const TextStyle(fontSize: 16)),
              ),
            ),
          ),
        ],
      ));
      return Column(mainAxisSize: MainAxisSize.min, children: column);
    }

    List<Widget> buttons = [];
    if (!canCheck) {
      buttons.add(actionButton('Фолд', const Color(0xFF8E2424), () {
        client.sendAction('fold', 0);
      }));
    }
    if (canCheck) {
      buttons.add(actionButton('Чек', const Color(0xFF2E7D32), () {
        client.sendAction('check', 0);
      }));
    } else {
      String callLabel = 'Колл $callAmount';
      if (callAmount >= myStack) {
        callLabel = 'Олл-ин $callAmount';
      }
      buttons.add(actionButton(callLabel, const Color(0xFF2E7D32), () {
        client.sendAction('call', 0);
      }));
    }
    if (canRaise) {
      if (maxTo <= minTo) {
        // Хватает только на олл-ин.
        buttons.add(actionButton('Олл-ин $maxTo', const Color(0xFFB26A00), () {
          client.sendAction('allin', 0);
        }));
      } else {
        String raiseLabel = isFirstBet ? 'Ставка' : 'Рейз';
        buttons.add(actionButton(raiseLabel, const Color(0xFFB26A00), () {
          setState(() {
            raiseOpen = true;
            raiseValue = minTo.toDouble();
          });
        }));
      }
    }
    column.add(Row(children: buttons));
    return Column(mainAxisSize: MainAxisSize.min, children: column);
  }

  Widget actionButton(String label, Color color, VoidCallback onPressed) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
            onPressed: onPressed,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
          ),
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
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 2)),
          onPressed: () {
            setState(() {
              raiseValue = value.toDouble();
            });
          },
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
        ),
      ),
    );
  }

  // Когда не мой ход: статус и кнопки "Отойти" / "Докупить".
  Widget buildIdle(Map<String, dynamic> s, Map<String, dynamic> me) {
    String stage = s['stage'] as String;
    bool betting = stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
    bool inHand = me['inHand'] == true;
    int stack = me['stack'] as int;
    String status;
    Widget button;

    if (stack == 0 && !(betting && inHand)) {
      status = 'У вас закончились фишки';
      button = FilledButton(
        onPressed: () {
          send({'type': 'rebuy'});
        },
        child: Text('Докупить ${s['startStack']}'),
      );
    } else if (me['sittingOut'] == true) {
      status = 'Вы отошли — карты не раздаются';
      button = FilledButton(
        onPressed: () {
          send({'type': 'sitout', 'value': false});
        },
        child: const Text('Вернуться'),
      );
    } else {
      if (stage == 'waiting') {
        if (s['gameStarted'] == true) {
          status = 'Ждём игроков…';
        } else if (isHost) {
          status = 'Нажмите «Начать игру», когда все сядут';
        } else {
          status = 'Ждём, когда хозяин начнёт игру';
        }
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
      button = TextButton(
        onPressed: () {
          send({'type': 'sitout', 'value': true});
        },
        child: const Text('Отойти'),
      );
    }

    return SizedBox(
      height: 52,
      child: Row(
        children: [
          Expanded(child: Text(status, style: const TextStyle(color: Colors.white70))),
          button,
        ],
      ),
    );
  }
}
