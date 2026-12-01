// Самопроверка сервера: запускает его, подключает 5 ботов, они создают стол,
// входят по коду и играют сотни раздач. Проверяем, что фишки не теряются,
// чужие карты не видны, переподключение и выход работают.
// Запуск: dart run tool/selftest.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:poker_server/game_server.dart';
import 'package:poker_server/room.dart';

int failures = 0;

void check(bool ok, String what) {
  if (!ok) {
    failures++;
    print('ОШИБКА: $what');
  }
}

// Подпись initData так же, как это делает Telegram.
String signInitData(String token, Map<String, String> fields) {
  List<String> keys = fields.keys.toList();
  keys.sort();
  String dataCheck = keys.map((k) => '$k=${fields[k]}').join('\n');
  List<int> secret = Hmac(sha256, utf8.encode('WebAppData')).convert(utf8.encode(token)).bytes;
  String hash = Hmac(sha256, secret).convert(utf8.encode(dataCheck)).toString();
  Map<String, String> all = Map<String, String>.of(fields);
  all['hash'] = hash;
  return all.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');
}

class Bot {
  final int index;
  final String url;
  final Map<String, dynamic> hello;
  WebSocket? ws;
  Map<String, dynamic>? state;
  List<String> errors = [];
  String? fatal;
  bool left = false;
  void Function(Bot bot, Map<String, dynamic> state)? onState;

  Bot(this.index, this.url, this.hello);

  Future<void> connect() async {
    ws = await WebSocket.connect(url);
    ws!.listen((data) {
      Map<String, dynamic> msg = jsonDecode(data as String) as Map<String, dynamic>;
      if (msg['type'] == 'state') {
        state = msg;
        onState?.call(this, msg);
      } else if (msg['type'] == 'error') {
        errors.add(msg['message'].toString());
      } else if (msg['type'] == 'fatal') {
        fatal = msg['message'].toString();
      } else if (msg['type'] == 'left') {
        left = true;
      }
    });
    send(hello);
  }

  void send(Map<String, dynamic> msg) {
    try {
      ws?.add(jsonEncode(msg));
    } catch (e) {
      // Бот как раз переподключается.
    }
  }
}

Future<void> waitFor(bool Function() condition, String what, {int seconds = 10}) async {
  Stopwatch sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsed.inSeconds > seconds) {
      check(false, 'не дождались: $what');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main() async {
  const String token = '123456:SELFTEST';
  Directory web = await Directory.systemTemp.createTemp('poker_web');
  await File('${web.path}/index.html').writeAsString('<html>покер</html>');
  await File('${web.path}/main.dart.js').writeAsString('console.log(1);' * 200);
  await File('${web.path}/main.dart.js.gz').writeAsBytes(gzip.encode(utf8.encode('console.log(1);' * 200)));

  GameServer server = GameServer(webDir: web.path, botToken: token, allowGuests: true, bot: null);
  await server.start(0);
  int port = server.httpServer!.port;
  String wsUrl = 'ws://127.0.0.1:$port/ws';

  // --- Статические файлы.
  HttpClient http = HttpClient();
  HttpClientRequest r1 = await http.getUrl(Uri.parse('http://127.0.0.1:$port/'));
  HttpClientResponse resp1 = await r1.close();
  String body1 = await resp1.transform(utf8.decoder).join();
  check(resp1.statusCode == 200 && body1.contains('покер'), 'index.html');
  HttpClientRequest r2 = await http.getUrl(Uri.parse('http://127.0.0.1:$port/main.dart.js'));
  r2.headers.set('Accept-Encoding', 'gzip');
  HttpClientResponse resp2 = await r2.close();
  check(resp2.headers.value('content-encoding') == 'gzip', 'отдаётся сжатый файл');
  await resp2.drain<void>();
  HttpClientRequest r3 = await http.getUrl(Uri.parse('http://127.0.0.1:$port/main.dart.js'));
  r3.headers.ifModifiedSince = DateTime.now().add(const Duration(minutes: 1));
  HttpClientResponse resp3 = await r3.close();
  check(resp3.statusCode == 304, '304 Not Modified (получили ${resp3.statusCode})');
  await resp3.drain<void>();
  HttpClientRequest r4 = await http.getUrl(Uri.parse('http://127.0.0.1:$port/../etc/passwd'));
  HttpClientResponse resp4 = await r4.close();
  check(resp4.statusCode != 200 || !(await resp4.transform(utf8.decoder).join()).contains('root:'), 'нельзя выйти из папки');
  http.close();

  // --- Вход через Telegram с подписью и с поддельной подписью.
  String authDate = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
  String goodInit = signInitData(token, {
    'user': jsonEncode({'id': 42, 'first_name': 'Аня', 'photo_url': 'https://example.invalid/a.jpg'}),
    'auth_date': authDate,
  });
  Bot tgBot = Bot(0, wsUrl, {'type': 'hello', 'initData': goodInit});
  Bot fakeBot = Bot(9, wsUrl, {'type': 'hello', 'initData': goodInit.replaceFirst('42', '43')});
  await tgBot.connect();
  await fakeBot.connect();
  await waitFor(() => fakeBot.fatal != null, 'отказ поддельной подписи');

  // --- Стол: Аня (Telegram) создаёт, 4 гостя входят по коду.
  tgBot.send({'type': 'create', 'tableName': 'Тест', 'smallBlind': 10, 'bigBlind': 20, 'startStack': 500, 'turnSeconds': 2});
  await waitFor(() => tgBot.state != null, 'стол создан');
  String code = tgBot.state!['code'] as String;
  check(code.length == 4, 'код стола из 4 символов');
  check(tgBot.state!['isHost'] == true, 'создатель - хозяин');
  Room room = server.rooms.find(code)!;
  room.pauseAfterShowdownMs = 20;
  room.pauseAfterFoldMs = 10;
  room.pauseBeforeFirstHandMs = 30;
  room.pauseRunoutMs = 10;

  List<Bot> bots = [tgBot];
  for (int i = 1; i <= 4; i++) {
    Bot b = Bot(i, wsUrl, {'type': 'hello', 'guestId': 'guest$i', 'guestName': 'Гость $i'});
    await b.connect();
    b.send({'type': 'join', 'code': code.toLowerCase()});
    bots.add(b);
  }
  await waitFor(() => (tgBot.state!['players'] as List).length == 5, '5 игроков за столом');

  Bot lost = Bot(8, wsUrl, {'type': 'hello', 'guestId': 'lost', 'guestName': 'Потерянный'});
  await lost.connect();
  lost.send({'type': 'join', 'code': 'ZZZZ'});
  await waitFor(() => lost.fatal != null, 'стол ZZZZ не найден');

  // --- Игра.
  Random rnd = Random(3);
  int maxHand = 0;
  int lastChecked = -1;
  for (Bot b in bots) {
    b.onState = (Bot bot, Map<String, dynamic> s) {
      int hand = s['handNumber'] as int;
      maxHand = max(maxHand, hand);
      List<dynamic> players = s['players'] as List<dynamic>;
      if (bot.index == 0 && s['stage'] == 'handover' && hand != lastChecked && players.length == 5) {
        lastChecked = hand;
        int sum = 0;
        int rebuys = 0;
        for (dynamic p in players) {
          sum += (p['stack'] as int);
          rebuys += (p['rebuys'] as int);
        }
        check(sum == (5 + rebuys) * 500, 'фишки сходятся в раздаче $hand: $sum');
      }
      for (dynamic item in players) {
        Map<String, dynamic> p = item as Map<String, dynamic>;
        bool open = s['stage'] == 'handover' || s['runout'] == true;
        if (p['id'] != s['you'] && (p['cards'] as List).isNotEmpty && !open) {
          check(false, 'игрок видит чужие карты');
        }
        if (p['id'] == s['you'] && p['stack'] == 0 && !(p['inHand'] == true && s['stage'] != 'handover')) {
          bot.send({'type': 'rebuy'});
        }
      }
      Object? a = s['actions'];
      if (a is Map<String, dynamic>) {
        Timer(Duration(milliseconds: rnd.nextInt(4)), () {
          int x = rnd.nextInt(100);
          if (x < 15) {
            bot.send({'type': 'action', 'action': 'fold'});
          } else if (x < 60) {
            bot.send({'type': 'action', 'action': a['canCheck'] == true ? 'check' : 'call'});
          } else if (x < 92 && a['canRaise'] == true) {
            int minTo = a['minRaiseTo'] as int;
            int maxTo = a['maxRaiseTo'] as int;
            bot.send({'type': 'action', 'action': 'raise', 'amount': minTo + rnd.nextInt(max(1, (maxTo - minTo) ~/ 4 + 1))});
          } else {
            bot.send({'type': 'action', 'action': 'allin'});
          }
        });
      }
    };
  }
  tgBot.send({'type': 'start'});

  // Гость 3 иногда теряет связь и возвращается с тем же id.
  Timer reconnectTimer = Timer.periodic(const Duration(milliseconds: 1500), (t) async {
    Bot b = bots[3];
    await b.ws?.close();
    await b.connect();
    b.send({'type': 'join', 'code': code});
  });

  Stopwatch sw = Stopwatch()..start();
  while (maxHand < 300 && sw.elapsed.inSeconds < 90) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  reconnectTimer.cancel();
  check(maxHand >= 300, 'сыграно раздач: $maxHand');
  print('Сыграно раздач: $maxHand');

  // --- Хозяин уходит - хозяином становится другой.
  tgBot.send({'type': 'leave'});
  await waitFor(() => tgBot.left, 'хозяин вышел');
  await waitFor(() => room.hostId != 'tg42', 'хозяин сменился');
  check(!room.table.players.any((p) => p.id == 'tg42' && !p.leaving), 'Аня убрана со стола');

  for (Bot b in bots) {
    await b.ws?.close();
  }
  await lost.ws?.close();
  await fakeBot.ws?.close();
  await server.stop();
  await web.delete(recursive: true);

  if (failures == 0) {
    print('САМОПРОВЕРКА ПРОЙДЕНА');
    exit(0);
  }
  print('Ошибок: $failures');
  exit(1);
}
