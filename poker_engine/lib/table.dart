import 'dart:math';

import 'cards.dart';
import 'hand_eval.dart';

// Безлимитный техасский холдем. Этот файл - вся логика игры без сети и без экрана.
// Сервер вызывает методы стола, а потом рассылает игрокам stateFor(...).

const int maxSeats = 8;

class Player {
  String id;
  String name;
  int seat;
  int stack;

  bool connected = true; // есть ли сейчас связь с телефоном игрока
  bool sittingOut = false; // игрок нажал "Отойти" (не получает карты)
  bool leaving = false; // игрок вышел, уберём его после раздачи
  int rebuys = 0;
  int timeouts = 0; // сколько раз подряд не успел походить
  String avatar = ''; // адрес картинки-аватарки (если есть)

  // Состояние в текущей раздаче.
  bool inHand = false; // получил карты в этой раздаче
  bool folded = false;
  bool allIn = false;
  int bet = 0; // ставка в текущем круге торговли
  int totalBet = 0; // всего вложено в банк за раздачу
  bool acted = false; // походил ли после последнего полного повышения
  bool raiseBlocked = false; // после неполного олл-ина можно только колл или фолд
  List<PlayingCard> cards = [];
  String lastAction = '';
  bool showCards = false; // открыть карты всем
  String handName = '';
  int handScore = -1;
  int wonLastHand = 0;

  Player(this.id, this.name, this.seat, this.stack);
}

class PokerTable {
  final Random random = Random.secure();

  int smallBlind;
  int bigBlind;
  int startStack;
  int turnSeconds; // 0 - без ограничения времени

  List<Player> players = [];

  // waiting - ждём начала, preflop/flop/turn/river - идёт торговля,
  // handover - раздача закончилась, показываем результат.
  String stage = 'waiting';
  bool gameStarted = false;
  bool paused = false;
  bool showdown = false; // в раздаче было вскрытие карт
  bool runout = false; // все в олл-ине, карты стола открываются сами

  List<PlayingCard> deck = [];
  List<PlayingCard> board = [];
  int handNumber = 0;
  int handSmallBlind = 0;
  int handBigBlind = 0;
  int dealerSeat = -1;
  int smallBlindSeat = -1;
  int bigBlindSeat = -1;
  int turnSeat = -1;
  int turnCounter = 0; // меняется при каждой смене хода (нужно серверу для таймера)
  int currentBet = 0; // самая большая ставка в текущем круге
  int minRaise = 0; // минимальный размер повышения
  List<String> log = [];
  List<String> lastResults = [];

  // Если игрок отключился, а потом пришёл кто-то с тем же именем, считать что это он.
  // Нужно, когда у игроков нет постоянных id (гости). Для Telegram выключено.
  bool nameTakeover = true;

  PokerTable({
    required this.smallBlind,
    required this.bigBlind,
    required this.startStack,
    required this.turnSeconds,
  });

  // ---------------------------------------------------------------- помощники

  bool get isBetting {
    return stage == 'preflop' || stage == 'flop' || stage == 'turn' || stage == 'river';
  }

  Player? playerById(String id) {
    for (Player p in players) {
      if (p.id == id) {
        return p;
      }
    }
    return null;
  }

  Player? playerAtSeat(int seat) {
    for (Player p in players) {
      if (p.seat == seat) {
        return p;
      }
    }
    return null;
  }

  // Может ли игрок получить карты в новой раздаче.
  bool eligibleForHand(Player p) {
    return p.stack > 0 && !p.sittingOut && p.connected && !p.leaving;
  }

  // Может ли игрок ещё делать ставки в этой раздаче.
  bool canAct(Player p) {
    return p.inHand && !p.folded && !p.allIn;
  }

  bool isInHand(Player p) {
    return p.inHand;
  }

  bool isNotFolded(Player p) {
    return p.inHand && !p.folded;
  }

  // Следующее место по часовой стрелке, где сидит подходящий игрок. -1 если нет.
  int nextSeat(int fromSeat, bool Function(Player) test) {
    for (int i = 1; i <= maxSeats; i++) {
      int seat = (fromSeat + i) % maxSeats;
      Player? p = playerAtSeat(seat);
      if (p != null && test(p)) {
        return seat;
      }
    }
    return -1;
  }

  void addLog(String text) {
    log.add(text);
    if (log.length > 60) {
      log.removeAt(0);
    }
  }

  void putChips(Player p, int amount) {
    if (amount > p.stack) {
      amount = p.stack;
    }
    p.stack = p.stack - amount;
    p.bet = p.bet + amount;
    p.totalBet = p.totalBet + amount;
    if (p.stack == 0) {
      p.allIn = true;
    }
  }

  int potTotal() {
    int sum = 0;
    for (Player p in players) {
      sum = sum + p.totalBet;
    }
    return sum;
  }

  int betsOnTable() {
    int sum = 0;
    for (Player p in players) {
      sum = sum + p.bet;
    }
    return sum;
  }

  // ------------------------------------------------------------ игроки

  // Посадить игрока за стол. Возвращает null, если мест нет.
  Player? addPlayer(String id, String name) {
    Player? existing = playerById(id);
    if (existing != null) {
      existing.name = name;
      existing.connected = true;
      existing.leaving = false;
      return existing;
    }
    // Игрок с тем же именем отключился - считаем, что это он вернулся с новым id.
    for (Player p in players) {
      if (nameTakeover && p.name == name && !p.connected) {
        p.id = id;
        p.connected = true;
        p.leaving = false;
        addLog('$name вернулся');
        return p;
      }
    }
    for (int seat = 0; seat < maxSeats; seat++) {
      if (playerAtSeat(seat) == null) {
        Player p = Player(id, name, seat, startStack);
        players.add(p);
        addLog('$name садится за стол');
        return p;
      }
    }
    return null;
  }

  void removePlayer(String id) {
    Player? p = playerById(id);
    if (p == null) {
      return;
    }
    addLog('${p.name} выходит из-за стола');
    if (isBetting && p.inHand) {
      // Фишки игрока остаются в банке, поэтому убираем его только после раздачи.
      p.leaving = true;
      if (!p.folded) {
        bool wasHisTurn = p.seat == turnSeat;
        p.folded = true;
        p.lastAction = 'Вышел';
        afterAction(wasHisTurn);
      }
    } else {
      players.remove(p);
    }
  }

  void setConnected(String id, bool connected) {
    Player? p = playerById(id);
    if (p != null) {
      p.connected = connected;
    }
  }

  void setSittingOut(String id, bool value) {
    Player? p = playerById(id);
    if (p == null) {
      return;
    }
    p.sittingOut = value;
    p.timeouts = 0;
    if (value) {
      addLog('${p.name} отошёл');
    } else {
      addLog('${p.name} вернулся в игру');
    }
  }

  String? rebuy(String id) {
    Player? p = playerById(id);
    if (p == null) {
      return 'Вы не за столом';
    }
    if (p.stack > 0) {
      return 'У вас ещё есть фишки';
    }
    if (isBetting && p.inHand) {
      return 'Дождитесь конца раздачи';
    }
    p.stack = startStack;
    p.rebuys = p.rebuys + 1;
    addLog('${p.name} докупает $startStack фишек');
    return null;
  }

  String? updateSettings(int newSmallBlind, int newBigBlind, int newStartStack, int newTurnSeconds) {
    if (newSmallBlind <= 0 || newBigBlind < newSmallBlind) {
      return 'Большой блайнд должен быть не меньше малого';
    }
    if (newStartStack < newBigBlind) {
      return 'Стартовый стек слишком маленький';
    }
    smallBlind = newSmallBlind;
    bigBlind = newBigBlind;
    startStack = newStartStack;
    turnSeconds = newTurnSeconds;
    addLog('Блайнды: $smallBlind/$bigBlind (со следующей раздачи)');
    return null;
  }

  // ------------------------------------------------------------ раздача

  bool canStartHand() {
    int count = 0;
    for (Player p in players) {
      if (eligibleForHand(p)) {
        count++;
      }
    }
    return count >= 2;
  }

  bool startHand() {
    if (!canStartHand()) {
      return false;
    }
    // Ушедших игроков убираем перед новой раздачей.
    players.removeWhere((p) => p.leaving);

    handNumber++;
    stage = 'preflop';
    showdown = false;
    runout = false;
    board = [];
    deck = newShuffledDeck(random);
    handSmallBlind = smallBlind;
    handBigBlind = bigBlind;
    lastResults = [];

    int count = 0;
    for (Player p in players) {
      p.inHand = eligibleForHand(p);
      p.folded = false;
      p.allIn = false;
      p.bet = 0;
      p.totalBet = 0;
      p.acted = false;
      p.raiseBlocked = false;
      p.cards = [];
      p.lastAction = '';
      p.showCards = false;
      p.handName = '';
      p.handScore = -1;
      p.wonLastHand = 0;
      if (p.inHand) {
        count++;
      }
    }

    // Дилер переходит к следующему игроку.
    dealerSeat = nextSeat(dealerSeat, isInHand);
    if (count == 2) {
      // Один на один: дилер ставит малый блайнд.
      smallBlindSeat = dealerSeat;
      bigBlindSeat = nextSeat(dealerSeat, isInHand);
    } else {
      smallBlindSeat = nextSeat(dealerSeat, isInHand);
      bigBlindSeat = nextSeat(smallBlindSeat, isInHand);
    }

    addLog('— Раздача №$handNumber —');

    Player sb = playerAtSeat(smallBlindSeat)!;
    putChips(sb, handSmallBlind);
    sb.lastAction = 'МБ ${sb.bet}';
    Player bb = playerAtSeat(bigBlindSeat)!;
    putChips(bb, handBigBlind);
    bb.lastAction = 'ББ ${bb.bet}';
    currentBet = handBigBlind;
    minRaise = handBigBlind;

    // Раздаём по две карты, начиная с малого блайнда.
    for (int round = 0; round < 2; round++) {
      int seat = smallBlindSeat;
      for (int i = 0; i < count; i++) {
        Player p = playerAtSeat(seat)!;
        p.cards.add(deck.removeLast());
        seat = nextSeat(seat, isInHand);
      }
    }

    turnSeat = nextSeat(bigBlindSeat, canAct);
    turnCounter++;
    if (turnSeat == -1 || bettingRoundComplete()) {
      nextStreet();
    }
    return true;
  }

  // Ход игрока. Возвращает текст ошибки или null, если всё хорошо.
  // amount для raise - до какой суммы повысить ставку в этом круге.
  String? handleAction(String playerId, String action, int amount) {
    if (!isBetting || runout) {
      return 'Сейчас нельзя ходить';
    }
    Player? p = playerById(playerId);
    if (p == null) {
      return 'Вы не за столом';
    }
    if (p.seat != turnSeat) {
      return 'Сейчас не ваш ход';
    }
    p.timeouts = 0;

    if (action == 'fold') {
      p.folded = true;
      p.acted = true;
      p.lastAction = 'Фолд';
      addLog('${p.name}: фолд');
    } else if (action == 'check') {
      if (p.bet < currentBet) {
        return 'Чек нельзя — нужно уравнять ставку';
      }
      p.acted = true;
      p.lastAction = 'Чек';
      addLog('${p.name}: чек');
    } else if (action == 'call') {
      int toCall = currentBet - p.bet;
      if (toCall <= 0) {
        return handleAction(playerId, 'check', 0);
      }
      putChips(p, toCall);
      p.acted = true;
      if (p.allIn) {
        p.lastAction = 'Олл-ин ${p.bet}';
        addLog('${p.name}: олл-ин ${p.bet}');
      } else {
        p.lastAction = 'Колл ${p.bet}';
        addLog('${p.name}: колл ${p.bet}');
      }
    } else if (action == 'raise' || action == 'allin') {
      int maxTo = p.bet + p.stack;
      if (action == 'allin') {
        amount = maxTo;
      }
      if (maxTo <= currentBet) {
        // Фишек хватает только на колл.
        return handleAction(playerId, 'call', 0);
      }
      if (p.raiseBlocked) {
        if (action == 'allin') {
          return handleAction(playerId, 'call', 0);
        }
        return 'Повышать нельзя — только колл или фолд';
      }
      int minTo = currentBet + minRaise;
      if (amount > maxTo) {
        amount = maxTo;
      }
      if (amount < minTo && amount < maxTo) {
        return 'Минимальное повышение — до $minTo';
      }
      int raiseSize = amount - currentBet;
      bool isFirstBet = currentBet == 0;
      putChips(p, amount - p.bet);
      if (raiseSize >= minRaise) {
        // Полное повышение: все остальные снова должны ответить и могут повышать.
        minRaise = raiseSize;
        for (Player other in players) {
          if (other != p && canAct(other)) {
            other.acted = false;
            other.raiseBlocked = false;
          }
        }
      } else {
        // Олл-ин меньше минимального повышения: торговля не открывается заново.
        for (Player other in players) {
          if (other != p && canAct(other) && other.acted) {
            other.acted = false;
            other.raiseBlocked = true;
          }
        }
      }
      currentBet = amount;
      p.acted = true;
      p.raiseBlocked = false;
      if (p.allIn) {
        p.lastAction = 'Олл-ин ${p.bet}';
        addLog('${p.name}: олл-ин ${p.bet}');
      } else if (isFirstBet) {
        p.lastAction = 'Ставка ${p.bet}';
        addLog('${p.name}: ставка ${p.bet}');
      } else {
        p.lastAction = 'Рейз до ${p.bet}';
        addLog('${p.name}: рейз до ${p.bet}');
      }
    } else {
      return 'Неизвестное действие';
    }

    afterAction(true);
    return null;
  }

  // Игрок не успел походить: чек, если можно, иначе фолд.
  void timeoutTurn() {
    if (!isBetting || turnSeat == -1) {
      return;
    }
    Player p = playerAtSeat(turnSeat)!;
    int timeouts = p.timeouts + 1;
    if (p.bet >= currentBet) {
      handleAction(p.id, 'check', 0);
    } else {
      handleAction(p.id, 'fold', 0);
    }
    p.timeouts = timeouts;
    if (p.timeouts >= 2 && !p.sittingOut) {
      p.sittingOut = true;
      addLog('${p.name} не отвечает и пропускает раздачи');
    }
  }

  bool bettingRoundComplete() {
    List<Player> active = [];
    for (Player p in players) {
      if (canAct(p)) {
        active.add(p);
      }
    }
    if (active.isEmpty) {
      return true;
    }
    if (active.length == 1) {
      // Остальные в олл-ине: этому игроку нужно только уравнять.
      return active[0].bet >= currentBet;
    }
    for (Player p in active) {
      if (!p.acted || p.bet != currentBet) {
        return false;
      }
    }
    return true;
  }

  void afterAction(bool moveTurn) {
    int notFolded = 0;
    for (Player p in players) {
      if (isNotFolded(p)) {
        notFolded++;
      }
    }
    if (notFolded == 1) {
      finishHand(false);
      return;
    }
    if (bettingRoundComplete()) {
      nextStreet();
      return;
    }
    if (moveTurn) {
      turnSeat = nextSeat(turnSeat, needsToAct);
      turnCounter++;
    }
  }

  bool needsToAct(Player p) {
    return canAct(p) && (!p.acted || p.bet < currentBet);
  }

  void nextStreet() {
    for (Player p in players) {
      p.bet = 0;
      p.acted = false;
      p.raiseBlocked = false;
      if (canAct(p)) {
        p.lastAction = '';
      }
    }
    currentBet = 0;
    minRaise = handBigBlind;

    if (stage == 'preflop') {
      stage = 'flop';
      deck.removeLast(); // сжигаем карту
      board.add(deck.removeLast());
      board.add(deck.removeLast());
      board.add(deck.removeLast());
      addLog('Флоп: ${boardText()}');
    } else if (stage == 'flop') {
      stage = 'turn';
      deck.removeLast();
      board.add(deck.removeLast());
      addLog('Тёрн: ${boardText()}');
    } else if (stage == 'turn') {
      stage = 'river';
      deck.removeLast();
      board.add(deck.removeLast());
      addLog('Ривер: ${boardText()}');
    } else {
      finishHand(true);
      return;
    }

    int activeCount = 0;
    for (Player p in players) {
      if (canAct(p)) {
        activeCount++;
      }
    }
    if (activeCount <= 1) {
      // Больше никто не может ставить: открываем карты и докладываем стол.
      runout = true;
      turnSeat = -1;
      for (Player p in players) {
        if (isNotFolded(p)) {
          p.showCards = true;
        }
      }
    } else {
      turnSeat = nextSeat(dealerSeat, canAct);
    }
    turnCounter++;
  }

  // Сервер вызывает это с паузой, когда все в олл-ине.
  void runoutStep() {
    if (runout && isBetting) {
      nextStreet();
    }
  }

  String boardText() {
    List<String> parts = [];
    for (PlayingCard c in board) {
      parts.add(rankLabels[c.rank] + suitSymbols[c.suit]);
    }
    return parts.join(' ');
  }

  // Конец раздачи: делим банк (с побочными банками) между победителями.
  void finishHand(bool withShowdown) {
    stage = 'handover';
    showdown = withShowdown;
    runout = false;
    turnSeat = -1;
    turnCounter++;

    if (withShowdown) {
      for (Player p in players) {
        if (isNotFolded(p)) {
          List<PlayingCard> seven = [];
          seven.addAll(p.cards);
          seven.addAll(board);
          HandValue value = evaluateBest(seven);
          p.handScore = value.score;
          p.handName = value.name;
          p.showCards = true;
        }
      }
    }

    // Уровни вложений: каждый уровень - отдельный банк (основной и побочные).
    List<int> levels = [];
    for (Player p in players) {
      if (p.totalBet > 0 && !levels.contains(p.totalBet)) {
        levels.add(p.totalBet);
      }
    }
    levels.sort();

    int previous = 0;
    for (int level in levels) {
      int amount = 0;
      int contributors = 0;
      for (Player p in players) {
        int upToLevel = min(p.totalBet, level);
        int upToPrevious = min(p.totalBet, previous);
        amount = amount + upToLevel - upToPrevious;
        if (p.totalBet > previous) {
          contributors++;
        }
      }
      List<Player> eligible = [];
      for (Player p in players) {
        if (isNotFolded(p) && p.totalBet >= level) {
          eligible.add(p);
        }
      }
      if (eligible.isEmpty) {
        for (Player p in players) {
          if (isNotFolded(p)) {
            eligible.add(p);
          }
        }
      }
      previous = level;
      if (amount == 0 || eligible.isEmpty) {
        continue;
      }

      // Победители этого банка.
      List<Player> winners = [];
      if (withShowdown && eligible.length > 1) {
        int best = -1;
        for (Player p in eligible) {
          if (p.handScore > best) {
            best = p.handScore;
          }
        }
        for (Player p in eligible) {
          if (p.handScore == best) {
            winners.add(p);
          }
        }
      } else {
        winners.addAll(eligible);
      }

      // Лишние фишки при делёжке получает первый победитель слева от дилера.
      winners.sort((a, b) {
        int da = (a.seat - dealerSeat - 1 + maxSeats) % maxSeats;
        int db = (b.seat - dealerSeat - 1 + maxSeats) % maxSeats;
        return da.compareTo(db);
      });
      int share = amount ~/ winners.length;
      int rest = amount % winners.length;
      for (int i = 0; i < winners.length; i++) {
        int win = share;
        if (i < rest) {
          win = win + 1;
        }
        winners[i].stack = winners[i].stack + win;
        // Если в этот уровень вложился только сам игрок - это возврат лишней ставки.
        if (contributors > 1) {
          winners[i].wonLastHand = winners[i].wonLastHand + win;
        }
      }
    }

    for (Player p in players) {
      p.bet = 0;
    }

    lastResults = [];
    for (Player p in players) {
      if (p.wonLastHand > 0) {
        String line = '${p.name} забирает ${p.wonLastHand}';
        if (withShowdown && p.handName.isNotEmpty) {
          line = '$line — ${p.handName}';
        }
        lastResults.add(line);
        addLog(line);
      }
    }
    for (Player p in players) {
      if (p.inHand && p.stack == 0 && !p.leaving) {
        addLog('${p.name} остался без фишек');
      }
    }
  }

  // ------------------------------------------------------------ состояние для телефона

  Map<String, dynamic> stateFor(String viewerId, bool isHost, String tableName, int turnMsLeft) {
    Player? me = playerById(viewerId);

    List<Map<String, dynamic>> playerList = [];
    for (Player p in players) {
      if (p.leaving) {
        continue;
      }
      List<String> cardCodes = [];
      if (p.id == viewerId || p.showCards) {
        for (PlayingCard c in p.cards) {
          cardCodes.add(c.code);
        }
      }
      String shownHandName = '';
      if (p.showCards) {
        shownHandName = p.handName;
      }
      playerList.add({
        'id': p.id,
        'name': p.name,
        'seat': p.seat,
        'stack': p.stack,
        'bet': p.bet,
        'inHand': p.inHand,
        'folded': p.folded,
        'allIn': p.allIn,
        'connected': p.connected,
        'sittingOut': p.sittingOut,
        'lastAction': p.lastAction,
        'rebuys': p.rebuys,
        'won': p.wonLastHand,
        'handName': shownHandName,
        'avatar': p.avatar,
        'hasCards': p.inHand && !p.folded && p.cards.isNotEmpty,
        'cards': cardCodes,
      });
    }

    Map<String, dynamic>? actions;
    if (me != null && isBetting && !runout && turnSeat == me.seat) {
      int maxTo = me.bet + me.stack;
      int minTo = currentBet + minRaise;
      if (minTo > maxTo) {
        minTo = maxTo;
      }
      int toCall = currentBet - me.bet;
      if (toCall > me.stack) {
        toCall = me.stack;
      }
      actions = {
        'canCheck': me.bet >= currentBet,
        'callAmount': toCall,
        'canRaise': !me.raiseBlocked && maxTo > currentBet,
        'minRaiseTo': minTo,
        'maxRaiseTo': maxTo,
        'myBet': me.bet,
        'isFirstBet': currentBet == 0,
      };
    }

    List<String> boardCodes = [];
    for (PlayingCard c in board) {
      boardCodes.add(c.code);
    }

    int total = potTotal();
    return {
      'type': 'state',
      'you': viewerId,
      'isHost': isHost,
      'tableName': tableName,
      'stage': stage,
      'handNumber': handNumber,
      'gameStarted': gameStarted,
      'paused': paused,
      'showdown': showdown,
      'runout': runout,
      'board': boardCodes,
      'pot': total - betsOnTable(),
      'potTotal': total,
      'currentBet': currentBet,
      'dealerSeat': dealerSeat,
      'smallBlindSeat': smallBlindSeat,
      'bigBlindSeat': bigBlindSeat,
      'turnSeat': turnSeat,
      'turnMsLeft': turnMsLeft,
      'turnSeconds': turnSeconds,
      'smallBlind': smallBlind,
      'bigBlind': bigBlind,
      'startStack': startStack,
      'players': playerList,
      'actions': actions,
      'results': lastResults,
      'log': log,
    };
  }
}
