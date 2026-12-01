import 'dart:async';
import 'dart:convert';

import '../platform/bridge.dart';
import '../storage.dart';

// Адрес игрового сервера: тот же сайт, откуда открыта игра.
String serverSocketUrl() {
  Uri page = Uri.base;
  String scheme = page.scheme == 'https' ? 'wss' : 'ws';
  String port = page.hasPort ? ':${page.port}' : '';
  return '$scheme://${page.host}$port/ws';
}

// Сообщение для входа: из Telegram (с подписью) или как гость.
Map<String, dynamic> helloMessage() {
  TelegramInfo telegram = readTelegram();
  if (telegram.inTelegram) {
    return {'type': 'hello', 'initData': telegram.initData};
  }
  SavedSettings settings = SavedSettings.load();
  return {'type': 'hello', 'guestId': settings.guestId, 'guestName': settings.name};
}

// Подключение к серверу. Само переподключается, если связь пропала.
class PokerClient {
  final String url;
  final Map<String, dynamic> hello;
  Map<String, dynamic> enter; // create (новый стол) или join (вход по коду)

  GameSocket? socket;
  bool connected = false;
  bool closedByUser = false;
  Timer? retryTimer;
  Timer? pingTimer;
  String botUsername = '';

  // Что делать при событиях (задаёт экран стола).
  void Function(Map<String, dynamic> state)? onState;
  void Function(String message)? onError;
  void Function(String message)? onFatal; // стол не найден, нас убрали и т.п.
  void Function(bool connected)? onConnectionChanged;

  PokerClient({required this.url, required this.hello, required this.enter});

  void connect() {
    if (closedByUser) {
      return;
    }
    GameSocket s = GameSocket(url);
    socket = s;
    s.onOpen = () {
      connected = true;
      onConnectionChanged?.call(true);
      send(hello);
      send(enter);
    };
    s.onMessage = handleMessage;
    s.onClose = () {
      if (socket != s) {
        return;
      }
      socket = null;
      if (connected) {
        connected = false;
        onConnectionChanged?.call(false);
      }
      if (!closedByUser) {
        retryTimer?.cancel();
        retryTimer = Timer(const Duration(seconds: 2), connect);
      }
    };
    // Раз в 25 секунд «пингуем» сервер, чтобы бесплатный хостинг не уснул посреди игры.
    pingTimer ??= Timer.periodic(const Duration(seconds: 25), (timer) {
      send({'type': 'ping'});
    });
  }

  void handleMessage(String data) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    String type = (msg['type'] ?? '').toString();
    if (type == 'state') {
      // Стол создан - при переподключении входим в него по коду, а не создаём новый.
      Object? code = msg['code'];
      if (enter['type'] == 'create' && code is String) {
        enter = {'type': 'join', 'code': code};
      }
      onState?.call(msg);
    } else if (type == 'welcome') {
      botUsername = (msg['botUsername'] ?? '').toString();
    } else if (type == 'error') {
      onError?.call((msg['message'] ?? '').toString());
    } else if (type == 'fatal') {
      close();
      onFatal?.call((msg['message'] ?? '').toString());
    } else if (type == 'left') {
      close();
    }
  }

  void send(Map<String, dynamic> msg) {
    socket?.send(jsonEncode(msg));
  }

  void sendAction(String action, int amount) {
    send({'type': 'action', 'action': action, 'amount': amount});
  }

  void close() {
    closedByUser = true;
    retryTimer?.cancel();
    pingTimer?.cancel();
    socket?.close();
    socket = null;
    connected = false;
  }
}
