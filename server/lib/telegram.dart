import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'room.dart';

// Данные игрока из Telegram.
class TelegramUser {
  final int id;
  final String name;
  final String photoUrl;

  TelegramUser(this.id, this.name, this.photoUrl);
}

// Проверка подписи initData, которую Telegram передаёт мини-приложению.
// Алгоритм из документации Telegram:
//   secret = HMAC_SHA256(key: "WebAppData", data: токен бота)
//   hash   = HMAC_SHA256(key: secret, data: все поля кроме hash, по алфавиту, через \n)
Map<String, String>? checkInitData(String initData, String botToken) {
  Map<String, String> fields;
  try {
    fields = Map<String, String>.of(Uri.splitQueryString(initData));
  } catch (e) {
    return null;
  }
  String? hash = fields.remove('hash');
  if (hash == null || hash.isEmpty) {
    return null;
  }
  List<String> keys = fields.keys.toList();
  keys.sort();
  List<String> lines = [];
  for (String key in keys) {
    lines.add('$key=${fields[key]}');
  }
  String dataCheckString = lines.join('\n');

  List<int> secret = Hmac(sha256, utf8.encode('WebAppData')).convert(utf8.encode(botToken)).bytes;
  String expected = Hmac(sha256, secret).convert(utf8.encode(dataCheckString)).toString();
  if (expected != hash) {
    return null;
  }
  // Подпись не старше двух суток.
  int authDate = int.tryParse(fields['auth_date'] ?? '') ?? 0;
  int ageSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000 - authDate;
  if (ageSeconds > 2 * 24 * 3600) {
    return null;
  }
  return fields;
}

// Достаём игрока из полей initData (поле user - это JSON).
TelegramUser? userFromFields(Map<String, String> fields) {
  try {
    Map<String, dynamic> user = jsonDecode(fields['user'] ?? '') as Map<String, dynamic>;
    int id = (user['id'] as num).toInt();
    String name = (user['first_name'] ?? '').toString().trim();
    if (name.isEmpty) {
      name = (user['username'] ?? 'Игрок').toString();
    }
    if (name.length > 16) {
      name = name.substring(0, 16);
    }
    String photo = (user['photo_url'] ?? '').toString();
    return TelegramUser(id, name, photo);
  } catch (e) {
    return null;
  }
}

// Без токена бота (проверка на компьютере) подпись проверить нельзя - просто читаем поля.
Map<String, String>? fieldsWithoutCheck(String initData) {
  try {
    return Uri.splitQueryString(initData);
  } catch (e) {
    return null;
  }
}

// Бот: кнопка «Играть» в чате и ответ на /start.
class TelegramBot {
  final String token;
  final String publicUrl; // https://...onrender.com
  String username = '';

  TelegramBot(this.token, this.publicUrl);

  // Секретная часть адреса, на который Telegram присылает сообщения боту.
  String get webhookSecret {
    return sha256.convert(utf8.encode('webhook:$token')).toString().substring(0, 24);
  }

  Future<Map<String, dynamic>?> call(String method, Map<String, dynamic> body) async {
    HttpClient client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      HttpClientRequest request = await client.postUrl(Uri.parse('https://api.telegram.org/bot$token/$method'));
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
      HttpClientResponse response = await request.close().timeout(const Duration(seconds: 15));
      String text = await response.transform(utf8.decoder).join();
      Map<String, dynamic> data = jsonDecode(text) as Map<String, dynamic>;
      if (data['ok'] != true) {
        print('Telegram $method: ${data['description']}');
        return null;
      }
      Object? result = data['result'];
      if (result is Map<String, dynamic>) {
        return result;
      }
      return {'result': result};
    } catch (e) {
      print('Telegram $method: ошибка $e');
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> setup() async {
    Map<String, dynamic>? me = await call('getMe', {});
    if (me != null) {
      username = (me['username'] ?? '').toString();
      print('Бот: @$username');
    }
    if (publicUrl.isEmpty) {
      print('PUBLIC_URL не задан - кнопку бота не настраиваю');
      return;
    }
    await call('setWebhook', {
      'url': '$publicUrl/tg/$webhookSecret',
      'allowed_updates': ['message'],
    });
    await call('setChatMenuButton', {
      'menu_button': {
        'type': 'web_app',
        'text': 'Играть',
        'web_app': {'url': publicUrl},
      },
    });
    await call('setMyCommands', {
      'commands': [
        {'command': 'start', 'description': 'Открыть покер'},
      ],
    });
  }

  // Сообщение боту: на любое отвечаем кнопкой, которая открывает игру.
  Future<void> handleUpdate(Map<String, dynamic> update, RoomManager rooms) async {
    Object? message = update['message'];
    if (message is! Map<String, dynamic>) {
      return;
    }
    Object? chat = message['chat'];
    if (chat is! Map<String, dynamic>) {
      return;
    }
    Object? chatId = chat['id'];
    String text = (message['text'] ?? '').toString();
    String code = '';
    if (text.startsWith('/start ')) {
      code = text.substring(7).trim().toUpperCase();
    }
    String reply;
    String buttonText;
    String url = publicUrl;
    if (code.isNotEmpty && rooms.find(code) != null) {
      reply = 'Тебя зовут за покерный стол $code 🃏\nНажми кнопку, чтобы сесть за стол.';
      buttonText = 'Сесть за стол $code';
      url = '$publicUrl/?room=$code';
    } else if (code.isNotEmpty) {
      reply = 'Стол $code уже закрыт 😕\nСоздай новый стол и позови друзей.';
      buttonText = 'Открыть покер';
    } else {
      reply = 'Покер с друзьями 🃏\nСоздай стол и позови друзей — или войди по коду стола.';
      buttonText = 'Открыть покер';
    }
    await call('sendMessage', {
      'chat_id': chatId,
      'text': reply,
      'reply_markup': {
        'inline_keyboard': [
          [
            {
              'text': buttonText,
              'web_app': {'url': url},
            },
          ],
        ],
      },
    });
  }
}
