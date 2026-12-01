import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'server.dart';

// Подключение телефона к столу. Само переподключается, если связь пропала.
class PokerClient {
  final String host; // IP телефона хозяина стола
  final String playerId;
  final String name;
  final String hostToken; // пустая строка, если это не хозяин

  WebSocket? socket;
  bool connected = false;
  bool closedByUser = false;
  Timer? retryTimer;

  // Что делать при событиях (задаёт экран стола).
  void Function(Map<String, dynamic> state)? onState;
  void Function(String message)? onError;
  void Function(String message)? onFatal; // стол закрыт или нас убрали
  void Function(bool connected)? onConnectionChanged;

  PokerClient({
    required this.host,
    required this.playerId,
    required this.name,
    required this.hostToken,
  });

  Future<void> connect() async {
    if (closedByUser) {
      return;
    }
    WebSocket ws;
    try {
      ws = await WebSocket.connect('ws://$host:$pokerPort/ws').timeout(const Duration(seconds: 5));
    } catch (e) {
      connectionLost();
      return;
    }
    if (closedByUser) {
      ws.close();
      return;
    }
    socket = ws;
    ws.pingInterval = const Duration(seconds: 5);
    connected = true;
    onConnectionChanged?.call(true);
    send({'type': 'join', 'id': playerId, 'name': name, 'token': hostToken});

    bool finished = false;
    ws.listen(
      (data) {
        handleMessage(data);
      },
      onDone: () {
        if (!finished) {
          finished = true;
          connectionLost();
        }
      },
      onError: (error) {
        if (!finished) {
          finished = true;
          connectionLost();
        }
      },
      cancelOnError: true,
    );
  }

  void handleMessage(dynamic data) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    String type = (msg['type'] ?? '').toString();
    if (type == 'state') {
      onState?.call(msg);
    } else if (type == 'error') {
      onError?.call((msg['message'] ?? '').toString());
    } else if (type == 'fatal' || type == 'closed') {
      close();
      onFatal?.call((msg['message'] ?? '').toString());
    }
  }

  void connectionLost() {
    socket = null;
    if (connected) {
      connected = false;
      onConnectionChanged?.call(false);
    }
    if (!closedByUser) {
      retryTimer?.cancel();
      retryTimer = Timer(const Duration(seconds: 2), () {
        connect();
      });
    }
  }

  void send(Map<String, dynamic> msg) {
    try {
      socket?.add(jsonEncode(msg));
    } catch (e) {
      // Связи нет - сообщение потеряется, после переподключения придёт свежее состояние.
    }
  }

  void sendAction(String action, int amount) {
    send({'type': 'action', 'action': action, 'amount': amount});
  }

  void close() {
    closedByUser = true;
    retryTimer?.cancel();
    socket?.close();
    socket = null;
    connected = false;
  }
}
