import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'room.dart';
import 'telegram.dart';
import 'web_files.dart';

// HTTP-сервер: отдаёт саму игру (Flutter web), принимает игроков по WebSocket,
// получает сообщения для бота и показывает аватарки из Telegram.
class GameServer {
  final String webDir;
  final String botToken;
  final bool allowGuests;
  final TelegramBot? bot;
  final RoomManager rooms = RoomManager();

  HttpServer? httpServer;
  List<Connection> connections = [];

  // Аватарки: id игрока -> адрес фото в Telegram, и уже скачанные картинки.
  Map<String, String> photoUrls = {};
  Map<String, List<int>> photoBytes = {};
  Map<String, String> photoTypes = {};

  GameServer({
    required this.webDir,
    required this.botToken,
    required this.allowGuests,
    required this.bot,
  });

  Future<void> start(int port) async {
    httpServer = await HttpServer.bind(InternetAddress.anyIPv4, port);
    httpServer!.listen(handleRequest);
  }

  Future<void> stop() async {
    rooms.dispose();
    for (Connection c in List<Connection>.of(connections)) {
      await c.socket.close();
    }
    await httpServer?.close(force: true);
  }

  Future<void> handleRequest(HttpRequest request) async {
    String path = request.uri.path;
    try {
      if (path == '/healthz') {
        request.response.write('ok');
        await request.response.close();
      } else if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
        WebSocket socket = await WebSocketTransformer.upgrade(request);
        handleSocket(socket);
      } else if (path.startsWith('/avatar/')) {
        await serveAvatar(request, path.substring('/avatar/'.length));
      } else if (bot != null && path == '/tg/${bot!.webhookSecret}' && request.method == 'POST') {
        String body = await utf8.decoder.bind(request).join();
        request.response.write('ok');
        await request.response.close();
        Map<String, dynamic> update = jsonDecode(body) as Map<String, dynamic>;
        await bot!.handleUpdate(update, rooms);
      } else {
        await serveWebFile(request, webDir);
      }
    } catch (e) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (e2) {
        // Ответ уже отправлен.
      }
    }
  }

  // ------------------------------------------------------------ игроки

  void handleSocket(WebSocket socket) {
    socket.pingInterval = const Duration(seconds: 15);
    Connection c = Connection(socket);
    connections.add(c);
    socket.listen(
      (data) {
        if (data is String) {
          handleMessage(c, data);
        }
      },
      onDone: () {
        closeConnection(c);
      },
      onError: (error) {
        closeConnection(c);
      },
      cancelOnError: true,
    );
  }

  void closeConnection(Connection c) {
    if (!connections.contains(c)) {
      return;
    }
    connections.remove(c);
    c.room?.disconnect(c);
  }

  void handleMessage(Connection c, String data) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    String type = (msg['type'] ?? '').toString();

    if (type == 'ping') {
      c.room?.lastActivityMs = nowMs();
      return;
    }
    if (type == 'hello') {
      login(c, msg);
      return;
    }
    if (!c.authorized) {
      c.send({'type': 'fatal', 'message': 'Сначала нужно войти'});
      return;
    }
    if (type == 'create') {
      if (c.room != null) {
        c.room!.disconnect(c);
      }
      String? error = rooms.create(c, msg);
      if (error != null) {
        c.send({'type': 'fatal', 'message': error});
      }
      return;
    }
    if (type == 'join') {
      String code = (msg['code'] ?? '').toString();
      Room? room = rooms.find(code);
      if (room == null) {
        c.send({
          'type': 'fatal',
          'message': 'Стол ${code.toUpperCase()} не найден. Возможно, он уже закрыт.',
        });
        return;
      }
      if (c.room != null && c.room != room) {
        c.room!.disconnect(c);
      }
      room.join(c);
      return;
    }
    c.room?.handleMessage(c, type, msg);
  }

  // Вход: через Telegram (initData с подписью) или гостем.
  void login(Connection c, Map<String, dynamic> msg) {
    String initData = (msg['initData'] ?? '').toString();
    if (initData.isNotEmpty) {
      Map<String, String>? fields;
      if (botToken.isNotEmpty) {
        fields = checkInitData(initData, botToken);
      } else if (allowGuests) {
        fields = fieldsWithoutCheck(initData);
      }
      TelegramUser? user;
      if (fields != null) {
        user = userFromFields(fields);
      }
      if (user == null) {
        c.send({'type': 'fatal', 'message': 'Не удалось проверить вход через Telegram. Перезапустите игру.'});
        return;
      }
      c.userId = 'tg${user.id}';
      c.name = user.name;
      if (user.photoUrl.isNotEmpty) {
        photoUrls[c.userId] = user.photoUrl;
        c.avatar = 'avatar/${c.userId}';
      }
    } else if (allowGuests) {
      String guestId = (msg['guestId'] ?? '').toString().replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      String name = (msg['guestName'] ?? '').toString().trim();
      if (guestId.isEmpty || name.isEmpty) {
        c.send({'type': 'fatal', 'message': 'Нужно указать имя'});
        return;
      }
      if (guestId.length > 32) {
        guestId = guestId.substring(0, 32);
      }
      if (name.length > 16) {
        name = name.substring(0, 16);
      }
      c.userId = 'g_$guestId';
      c.name = name;
    } else {
      c.send({'type': 'fatal', 'message': 'Откройте игру через Telegram-бота'});
      return;
    }
    String botUsername = '';
    if (bot != null) {
      botUsername = bot!.username;
    }
    c.send({
      'type': 'welcome',
      'userId': c.userId,
      'name': c.name,
      'botUsername': botUsername,
    });
  }

  // ------------------------------------------------------------ аватарки

  Future<void> serveAvatar(HttpRequest request, String userId) async {
    List<int>? bytes = photoBytes[userId];
    if (bytes == null) {
      String? url = photoUrls[userId];
      if (url != null) {
        await downloadPhoto(userId, url);
        bytes = photoBytes[userId];
      }
    }
    if (bytes == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    request.response.headers.set('Content-Type', photoTypes[userId] ?? 'image/jpeg');
    request.response.headers.set('Cache-Control', 'max-age=3600');
    request.response.add(bytes);
    await request.response.close();
  }

  Future<void> downloadPhoto(String userId, String url) async {
    HttpClient client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);
    try {
      HttpClientRequest req = await client.getUrl(Uri.parse(url));
      HttpClientResponse resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        return;
      }
      List<int> bytes = [];
      await for (List<int> chunk in resp) {
        bytes.addAll(chunk);
        if (bytes.length > 512 * 1024) {
          return; // слишком большая картинка
        }
      }
      if (photoBytes.length > 300) {
        photoBytes.clear();
        photoTypes.clear();
      }
      photoBytes[userId] = bytes;
      photoTypes[userId] = resp.headers.contentType?.toString() ?? 'image/jpeg';
    } catch (e) {
      // Не скачалось - покажем букву вместо фото.
    } finally {
      client.close();
    }
  }
}
