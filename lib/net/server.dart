import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../game/table.dart';

// Порт, на котором телефон хозяина стола принимает игроков.
const int pokerPort = 45454;

// Игровой сервер. Работает прямо в приложении на телефоне того, кто создал стол.
// Остальные телефоны подключаются к нему по Wi-Fi через WebSocket.
class PokerServer {
  final String tableName;
  final String hostToken; // секрет, по которому сервер узнаёт телефон хозяина
  final PokerTable table;

  // Паузы (в миллисекундах). В тестах их можно уменьшить.
  int pauseAfterShowdownMs = 7000;
  int pauseAfterFoldMs = 3500;
  int pauseBeforeFirstHandMs = 2000;
  int pauseRunoutMs = 1800;

  HttpServer? httpServer;
  Map<WebSocket, String> socketPlayer = {}; // сокет -> id игрока
  Map<WebSocket, bool> socketIsHost = {};

  Timer? turnTimer;
  String turnKey = '';
  int turnDeadlineMs = 0;
  Timer? runoutTimer;
  Timer? nextHandTimer;

  PokerServer({required this.tableName, required this.hostToken, required this.table});

  Future<void> start() async {
    httpServer = await HttpServer.bind(InternetAddress.anyIPv4, pokerPort);
    httpServer!.listen(handleRequest);
  }

  Future<void> stop() async {
    turnTimer?.cancel();
    runoutTimer?.cancel();
    nextHandTimer?.cancel();
    List<WebSocket> sockets = socketPlayer.keys.toList();
    socketPlayer.clear();
    socketIsHost.clear();
    for (WebSocket ws in sockets) {
      sendTo(ws, {'type': 'closed', 'message': 'Хозяин закрыл стол'});
      ws.close();
    }
    await httpServer?.close(force: true);
    httpServer = null;
  }

  Future<void> handleRequest(HttpRequest request) async {
    try {
      if (request.uri.path == '/info') {
        // По этому адресу другие телефоны находят стол в сети.
        int count = 0;
        for (Player p in table.players) {
          if (!p.leaving) {
            count++;
          }
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'app': 'poker_friends',
          'version': 1,
          'tableName': tableName,
          'players': count,
          'maxPlayers': maxSeats,
          'smallBlind': table.smallBlind,
          'bigBlind': table.bigBlind,
        }));
        await request.response.close();
      } else if (request.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
        WebSocket ws = await WebSocketTransformer.upgrade(request);
        ws.pingInterval = const Duration(seconds: 5);
        ws.listen(
          (data) {
            handleMessage(ws, data);
          },
          onDone: () {
            handleClose(ws);
          },
          onError: (error) {
            handleClose(ws);
          },
          cancelOnError: true,
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    } catch (e) {
      // Обрывы связи во время запроса просто игнорируем.
    }
  }

  void handleMessage(WebSocket ws, dynamic data) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    String type = (msg['type'] ?? '').toString();

    if (type == 'join') {
      String id = (msg['id'] ?? '').toString();
      String name = (msg['name'] ?? '').toString().trim();
      if (name.length > 16) {
        name = name.substring(0, 16);
      }
      if (id.isEmpty || name.isEmpty) {
        sendTo(ws, {'type': 'error', 'message': 'Нужно указать имя'});
        return;
      }
      Player? p = table.addPlayer(id, name);
      if (p == null) {
        sendTo(ws, {'type': 'fatal', 'message': 'За столом нет свободных мест'});
        ws.close();
        return;
      }
      // Старое подключение того же игрока закрываем.
      List<WebSocket> old = [];
      socketPlayer.forEach((socket, playerId) {
        if (playerId == p.id && socket != ws) {
          old.add(socket);
        }
      });
      for (WebSocket socket in old) {
        socketPlayer.remove(socket);
        socketIsHost.remove(socket);
        socket.close();
      }
      socketPlayer[ws] = p.id;
      socketIsHost[ws] = msg['token'] == hostToken;
      update();
      return;
    }

    String? playerId = socketPlayer[ws];
    if (playerId == null) {
      return;
    }
    bool isHost = socketIsHost[ws] == true;
    String? error;

    if (type == 'action') {
      String action = (msg['action'] ?? '').toString();
      int amount = 0;
      if (msg['amount'] is int) {
        amount = msg['amount'] as int;
      }
      error = table.handleAction(playerId, action, amount);
    } else if (type == 'rebuy') {
      error = table.rebuy(playerId);
    } else if (type == 'sitout') {
      table.setSittingOut(playerId, msg['value'] == true);
    } else if (type == 'leave') {
      table.removePlayer(playerId);
      socketPlayer.remove(ws);
      socketIsHost.remove(ws);
      ws.close();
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
        List<WebSocket> kicked = [];
        socketPlayer.forEach((socket, id) {
          if (id == kickId) {
            kicked.add(socket);
          }
        });
        for (WebSocket socket in kicked) {
          sendTo(socket, {'type': 'fatal', 'message': 'Хозяин убрал вас из-за стола'});
          socketPlayer.remove(socket);
          socketIsHost.remove(socket);
          socket.close();
        }
      }
    }

    if (error != null) {
      sendTo(ws, {'type': 'error', 'message': error});
    }
    update();
  }

  void handleClose(WebSocket ws) {
    String? playerId = socketPlayer.remove(ws);
    socketIsHost.remove(ws);
    if (playerId == null) {
      return;
    }
    bool hasOtherSocket = socketPlayer.containsValue(playerId);
    if (!hasOtherSocket) {
      table.setConnected(playerId, false);
      Player? p = table.playerById(playerId);
      if (p != null) {
        table.addLog('${p.name} отключился');
      }
    }
    update();
  }

  int toInt(dynamic value, int fallback) {
    if (value is int) {
      return value;
    }
    return fallback;
  }

  void sendTo(WebSocket ws, Map<String, dynamic> msg) {
    try {
      ws.add(jsonEncode(msg));
    } catch (e) {
      // Сокет уже закрыт.
    }
  }

  // После любого изменения: перезапускаем таймеры и рассылаем всем состояние стола.
  void update() {
    scheduleTimers();
    int msLeft = 0;
    if (turnDeadlineMs > 0) {
      msLeft = turnDeadlineMs - DateTime.now().millisecondsSinceEpoch;
      if (msLeft < 0) {
        msLeft = 0;
      }
    }
    socketPlayer.forEach((ws, playerId) {
      bool isHost = socketIsHost[ws] == true;
      sendTo(ws, table.stateFor(playerId, isHost, tableName, msLeft));
    });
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
          turnDeadlineMs = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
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
