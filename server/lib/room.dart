import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:poker_engine/table.dart';

// Одно открытое мини-приложение, подключённое к серверу.
class Connection {
  final WebSocket socket;
  String userId = ''; // tg123456 для Telegram, g_... для гостя
  String name = '';
  String avatar = ''; // адрес аватарки на нашем сервере или пусто
  Room? room;

  Connection(this.socket);

  bool get authorized {
    return userId.isNotEmpty;
  }

  void send(Map<String, dynamic> msg) {
    try {
      socket.add(jsonEncode(msg));
    } catch (e) {
      // Сокет уже закрыт.
    }
  }
}

// Символы кода стола: без похожих друг на друга (нет O/0, I/1).
const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

int nowMs() {
  return DateTime.now().millisecondsSinceEpoch;
}

// Один покерный стол со своим кодом.
class Room {
  final String code;
  final String tableName;
  String hostId; // кто управляет столом (создатель)
  final PokerTable table;

  List<Connection> connections = [];
  int lastActivityMs = nowMs();

  // Паузы (в миллисекундах). В тестах их можно уменьшить.
  int pauseAfterShowdownMs = 7000;
  int pauseAfterFoldMs = 3500;
  int pauseBeforeFirstHandMs = 2000;
  int pauseRunoutMs = 1800;

  Timer? turnTimer;
  String turnKey = '';
  int turnDeadlineMs = 0;
  Timer? runoutTimer;
  Timer? nextHandTimer;

  Room(this.code, this.tableName, this.hostId, this.table) {
    // У игроков из Telegram постоянные id, поэтому места по имени не занимаем.
    table.nameTakeover = false;
  }

  void dispose() {
    turnTimer?.cancel();
    runoutTimer?.cancel();
    nextHandTimer?.cancel();
  }

  bool hasConnectionOf(String userId) {
    for (Connection c in connections) {
      if (c.userId == userId) {
        return true;
      }
    }
    return false;
  }

  void join(Connection c) {
    lastActivityMs = nowMs();
    Player? p = table.addPlayer(c.userId, c.name);
    if (p == null) {
      c.send({'type': 'fatal', 'message': 'За столом нет свободных мест'});
      return;
    }
    p.avatar = c.avatar;
    // Если этот же игрок открыл стол ещё раз - старое окно закрываем.
    for (Connection other in List<Connection>.of(connections)) {
      if (other.userId == c.userId && other != c) {
        connections.remove(other);
        other.room = null;
        other.send({'type': 'fatal', 'message': 'Вы открыли этот стол в другом окне'});
        other.socket.close();
      }
    }
    connections.add(c);
    c.room = this;
    update();
  }

  // Связь с игроком пропала (он может вернуться).
  void disconnect(Connection c) {
    connections.remove(c);
    c.room = null;
    if (!hasConnectionOf(c.userId)) {
      table.setConnected(c.userId, false);
      Player? p = table.playerById(c.userId);
      if (p != null) {
        table.addLog('${p.name} отключился');
      }
    }
    update();
  }

  // Хозяин ушёл - управление переходит следующему игроку.
  void passHost() {
    List<Player> sorted = List<Player>.of(table.players);
    sorted.sort((a, b) => a.seat.compareTo(b.seat));
    for (Player p in sorted) {
      if (!p.leaving && p.id != hostId) {
        hostId = p.id;
        table.addLog('${p.name} теперь хозяин стола');
        return;
      }
    }
  }

  int toInt(dynamic value, int fallback) {
    if (value is int) {
      return value;
    }
    return fallback;
  }

  void handleMessage(Connection c, String type, Map<String, dynamic> msg) {
    lastActivityMs = nowMs();
    String playerId = c.userId;
    bool isHost = playerId == hostId;
    String? error;

    if (type == 'action') {
      String action = (msg['action'] ?? '').toString();
      int amount = toInt(msg['amount'], 0);
      error = table.handleAction(playerId, action, amount);
    } else if (type == 'rebuy') {
      error = table.rebuy(playerId);
    } else if (type == 'sitout') {
      table.setSittingOut(playerId, msg['value'] == true);
    } else if (type == 'leave') {
      table.removePlayer(playerId);
      connections.remove(c);
      c.room = null;
      c.send({'type': 'left'});
      if (isHost) {
        passHost();
      }
    } else if (type == 'start' && isHost) {
      if (!table.canStartHand()) {
        error = 'Нужно минимум 2 игрока с фишками';
      } else {
        table.gameStarted = true;
        table.paused = false;
        table.addLog('Игра началась!');
      }
    } else if (type == 'pause' && isHost) {
      table.paused = !table.paused;
      if (table.paused) {
        table.addLog('Пауза после этой раздачи');
      } else {
        table.addLog('Игра продолжается');
      }
    } else if (type == 'settings' && isHost) {
      error = table.updateSettings(
        toInt(msg['smallBlind'], table.smallBlind),
        toInt(msg['bigBlind'], table.bigBlind),
        toInt(msg['startStack'], table.startStack),
        toInt(msg['turnSeconds'], table.turnSeconds),
      );
    } else if (type == 'kick' && isHost) {
      String kickId = (msg['playerId'] ?? '').toString();
      if (kickId != playerId) {
        table.removePlayer(kickId);
        for (Connection other in List<Connection>.of(connections)) {
          if (other.userId == kickId) {
            other.send({'type': 'fatal', 'message': 'Хозяин убрал вас из-за стола'});
            connections.remove(other);
            other.room = null;
            other.socket.close();
          }
        }
      }
    }

    if (error != null) {
      c.send({'type': 'error', 'message': error});
    }
    update();
  }

  // После любого изменения: таймеры и рассылка состояния всем за столом.
  void update() {
    scheduleTimers();
    int msLeft = 0;
    if (turnDeadlineMs > 0) {
      msLeft = turnDeadlineMs - nowMs();
      if (msLeft < 0) {
        msLeft = 0;
      }
    }
    for (Connection c in connections) {
      Map<String, dynamic> state = table.stateFor(c.userId, c.userId == hostId, tableName, msLeft);
      state['code'] = code;
      c.send(state);
    }
  }

  void scheduleTimers() {
    // 1. Время на ход.
    if (table.isBetting && !table.runout && table.turnSeat >= 0) {
      Player p = table.playerAtSeat(table.turnSeat)!;
      int seconds = table.turnSeconds;
      if (!p.connected && (seconds == 0 || seconds > 20)) {
        seconds = 20; // ждём переподключения, но не вечно
      }
      if (p.sittingOut) {
        seconds = 2;
      }
      String key = '${table.handNumber}:${table.turnCounter}:${p.connected}:${p.sittingOut}';
      if (key != turnKey) {
        turnKey = key;
        turnTimer?.cancel();
        turnTimer = null;
        turnDeadlineMs = 0;
        if (seconds > 0) {
          turnDeadlineMs = nowMs() + seconds * 1000;
          turnTimer = Timer(Duration(seconds: seconds), () {
            turnTimer = null;
            if (turnKey == key) {
              table.timeoutTurn();
              update();
            }
          });
        }
      }
    } else {
      turnTimer?.cancel();
      turnTimer = null;
      turnKey = '';
      turnDeadlineMs = 0;
    }

    // 2. Все в олл-ине: открываем карты стола по одной с паузой.
    if (table.runout && table.isBetting) {
      runoutTimer ??= Timer(Duration(milliseconds: pauseRunoutMs), () {
        runoutTimer = null;
        table.runoutStep();
        update();
      });
    } else {
      runoutTimer?.cancel();
      runoutTimer = null;
    }

    // 3. Следующая раздача.
    if (readyForNextHand()) {
      if (nextHandTimer == null) {
        int ms = pauseBeforeFirstHandMs;
        if (table.stage == 'handover') {
          if (table.showdown) {
            ms = pauseAfterShowdownMs;
          } else {
            ms = pauseAfterFoldMs;
          }
        }
        nextHandTimer = Timer(Duration(milliseconds: ms), () {
          nextHandTimer = null;
          if (readyForNextHand()) {
            table.startHand();
          }
          update();
        });
      }
    } else {
      nextHandTimer?.cancel();
      nextHandTimer = null;
    }
  }

  bool readyForNextHand() {
    bool betweenHands = table.stage == 'waiting' || table.stage == 'handover';
    return betweenHands && table.gameStarted && !table.paused && table.canStartHand();
  }
}

// Все столы на сервере.
class RoomManager {
  Map<String, Room> rooms = {};
  Random random = Random.secure();
  Timer? cleanupTimer;

  // Стол без игроков на связи удаляется через это время.
  int emptyRoomLifetimeMs = 30 * 60 * 1000;

  RoomManager() {
    cleanupTimer = Timer.periodic(const Duration(minutes: 5), (timer) {
      cleanup();
    });
  }

  void dispose() {
    cleanupTimer?.cancel();
    for (Room room in rooms.values) {
      room.dispose();
    }
    rooms.clear();
  }

  String newCode() {
    while (true) {
      String code = '';
      for (int i = 0; i < 4; i++) {
        code = code + codeAlphabet[random.nextInt(codeAlphabet.length)];
      }
      if (!rooms.containsKey(code)) {
        return code;
      }
    }
  }

  int clampInt(dynamic value, int fallback, int minValue, int maxValue) {
    int result = fallback;
    if (value is int) {
      result = value;
    }
    if (result < minValue) {
      result = minValue;
    }
    if (result > maxValue) {
      result = maxValue;
    }
    return result;
  }

  // Новый стол. Возвращает текст ошибки или null.
  String? create(Connection c, Map<String, dynamic> msg) {
    String tableName = (msg['tableName'] ?? '').toString().trim();
    if (tableName.isEmpty) {
      tableName = 'Стол друзей';
    }
    if (tableName.length > 24) {
      tableName = tableName.substring(0, 24);
    }
    int smallBlind = clampInt(msg['smallBlind'], 10, 1, 1000000);
    int bigBlind = clampInt(msg['bigBlind'], 20, 1, 1000000);
    int startStack = clampInt(msg['startStack'], 1000, 1, 100000000);
    int turnSeconds = clampInt(msg['turnSeconds'], 30, 0, 600);
    if (bigBlind < smallBlind) {
      return 'Большой блайнд должен быть не меньше малого';
    }
    if (startStack < bigBlind * 2) {
      return 'Стартовый стек должен быть хотя бы в 2 раза больше большого блайнда';
    }
    PokerTable table = PokerTable(
      smallBlind: smallBlind,
      bigBlind: bigBlind,
      startStack: startStack,
      turnSeconds: turnSeconds,
    );
    Room room = Room(newCode(), tableName, c.userId, table);
    rooms[room.code] = room;
    room.join(c);
    return null;
  }

  Room? find(String code) {
    return rooms[code.trim().toUpperCase()];
  }

  void cleanup() {
    int now = nowMs();
    List<String> toRemove = [];
    rooms.forEach((code, room) {
      if (room.connections.isEmpty && now - room.lastActivityMs > emptyRoomLifetimeMs) {
        toRemove.add(code);
      }
    });
    for (String code in toRemove) {
      rooms[code]!.dispose();
      rooms.remove(code);
    }
  }
}
