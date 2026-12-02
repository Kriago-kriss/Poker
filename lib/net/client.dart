import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../platform/bridge.dart';
import '../storage.dart';

// Адрес игрового сервера: тот же сайт, откуда открыта игра.
String serverSocketUrl() {
  Uri page = Uri.base;
  String scheme = page.scheme == 'https' ? 'wss' : 'ws';
  String port = page.hasPort ? ':${page.port}' : '';
  return '$scheme://${page.host}$port/api/ws';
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
//
// Сервер на Vercel закрывает каждое подключение через 5 минут. Поэтому примерно
// раз в 4 минуты приложение заранее открывает новое подключение, входит за стол
// и только потом закрывает старое - игрок ничего не замечает.
class PokerClient {
  final String url;
  final Map<String, dynamic> hello;
  Map<String, dynamic> enter; // create (новый стол) или join (вход по коду)

  GameSocket? socket; // рабочее подключение
  GameSocket? nextSocket; // новое подключение, пока переходим на него
  bool connected = false;
  bool closedByUser = false;
  bool seated = false; // сервер уже прислал состояние стола
  int failures = 0; // неудачных попыток подряд
  Timer? retryTimer;
  Timer? pingTimer;
  Timer? handoffTimer;
  Timer? lostTimer; // показать «связь потеряна» не сразу, а если не вернулась быстро
  GameSocket? handoffPlannedFor; // для какого подключения уже запланирован переход
  String botUsername = '';
  final Random random = Random();

  // Что делать при событиях (задаёт экран стола).
  void Function(Map<String, dynamic> state)? onState;
  void Function(String message)? onError;
  void Function(String message)? onFatal; // стол не найден, нас убрали и т.п.
  void Function(bool connected)? onConnectionChanged;
  void Function(int attempt)? onRetrying; // подключиться не вышло, пробуем снова
  void Function(Map<String, dynamic> info)? onFull; // мест нет: заменить бота или смотреть

  PokerClient({required this.url, required this.hello, required this.enter});

  GameSocket openSocket() {
    GameSocket s = GameSocket(url);
    s.onOpen = () {
      s.send(jsonEncode(hello));
      s.send(jsonEncode(enter));
    };
    s.onMessage = (String data) {
      handleMessage(s, data);
    };
    s.onClose = () {
      handleClose(s);
    };
    return s;
  }

  void connect() {
    if (closedByUser) {
      return;
    }
    GameSocket s = openSocket();
    socket = s;
    // Сервер должен прислать стол за 12 секунд. Если нет (подключение повисло) -
    // бросаем его и подключаемся заново, а не ждём вечно.
    Timer(const Duration(seconds: 12), () {
      if (socket == s && handoffPlannedFor != s && !closedByUser) {
        s.close();
        handleClose(s);
      }
    });
    // Раз в 25 секунд напоминаем серверу, что мы на связи.
    pingTimer ??= Timer.periodic(const Duration(seconds: 25), (timer) {
      send({'type': 'ping'});
    });
  }

  // Подключение заработало: сервер прислал состояние стола.
  void markConnected(GameSocket s) {
    failures = 0;
    lostTimer?.cancel();
    lostTimer = null;
    if (!connected) {
      connected = true;
      onConnectionChanged?.call(true);
    }
    // Переход на новое подключение - через 4 минуты после начала работы этого подключения
    // (с небольшим разбросом). Для проверок интервал можно задать в адресе: ?handoff=10 (секунд).
    if (handoffPlannedFor == s) {
      return;
    }
    handoffPlannedFor = s;
    int seconds = 225 + random.nextInt(30);
    int? testSeconds = int.tryParse(Uri.base.queryParameters['handoff'] ?? '');
    if (testSeconds != null && testSeconds > 0) {
      seconds = testSeconds;
    }
    handoffTimer?.cancel();
    handoffTimer = Timer(Duration(seconds: seconds), startHandoff);
  }

  void startHandoff() {
    if (closedByUser || nextSocket != null || socket == null || !seated) {
      return;
    }
    nextSocket = openSocket();
    // Если новое подключение не заработало за 15 секунд - бросаем его и пробуем позже.
    GameSocket attempt = nextSocket!;
    Timer(const Duration(seconds: 15), () {
      if (nextSocket == attempt) {
        nextSocket = null;
        attempt.close();
        handoffTimer = Timer(const Duration(seconds: 10), startHandoff);
      }
    });
  }

  // Новое подключение уже за столом - старое больше не нужно.
  void switchToNext() {
    GameSocket? old = socket;
    socket = nextSocket;
    nextSocket = null;
    old?.close();
  }

  void handleMessage(GameSocket s, String data) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    String type = (msg['type'] ?? '').toString();

    if (s == nextSocket) {
      if (type == 'state') {
        switchToNext();
      } else if (type == 'fatal') {
        // Новое подключение не пустили (например, стол закрыт) - разберётся старое.
        nextSocket = null;
        s.close();
        return;
      } else {
        return;
      }
    } else if (s != socket) {
      return; // старое подключение
    } else if (nextSocket != null && type == 'fatal') {
      // Сервер закрыл старое подключение, потому что новое уже вошло за стол.
      switchToNext();
      return;
    }

    if (type == 'state') {
      // Стол создан - при переподключении входим в него по коду, а не создаём новый.
      Object? code = msg['code'];
      if (enter['type'] == 'create' && code is String) {
        enter = {'type': 'join', 'code': code};
      }
      seated = true;
      markConnected(s);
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
    } else if (type == 'full') {
      markConnected(s);
      onFull?.call(msg);
    }
  }

  // Войти по-другому: смотреть, заменить бота, сесть на свободное место.
  void rejoin(Map<String, dynamic> newEnter) {
    enter = newEnter;
    socket?.send(jsonEncode(newEnter));
  }

  void handleClose(GameSocket s) {
    if (s == nextSocket) {
      nextSocket = null;
      return;
    }
    if (s != socket || closedByUser) {
      return;
    }
    if (nextSocket != null) {
      switchToNext();
      return;
    }
    socket = null;
    handoffTimer?.cancel();
    // Сразу переподключаемся; если не выходит - всё реже.
    failures++;
    int delayMs = 200;
    if (failures > 1) {
      delayMs = min(5000, 1000 * (failures - 1));
    }
    retryTimer?.cancel();
    retryTimer = Timer(Duration(milliseconds: delayMs), connect);
    if (failures > 1) {
      onRetrying?.call(failures);
    }
    // Плашку «связь потеряна» показываем, только если быстро вернуться не вышло.
    if (connected && lostTimer == null) {
      lostTimer = Timer(const Duration(milliseconds: 2500), () {
        lostTimer = null;
        if (connected) {
          connected = false;
          onConnectionChanged?.call(false);
        }
      });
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
    handoffTimer?.cancel();
    lostTimer?.cancel();
    socket?.close();
    nextSocket?.close();
    socket = null;
    nextSocket = null;
    connected = false;
  }
}
