import 'telegram_info.dart';

// Заглушка для тестов и скриншотов (не в браузере): ничего не делает.

class GameSocket {
  void Function()? onOpen;
  void Function(String data)? onMessage;
  void Function()? onClose;

  GameSocket(String url);

  void send(String data) {}

  void close() {}
}

Map<String, String> _memory = {};

String storageGet(String key) {
  return _memory[key] ?? '';
}

void storageSet(String key, String value) {
  _memory[key] = value;
}

TelegramInfo readTelegram() {
  return TelegramInfo.none;
}

void telegramSetup() {}

void telegramSetColors(String hexColor) {}

void telegramHaptic(String style) {}

bool telegramOpenLink(String url) {
  return false;
}

void telegramSetBackButton(bool visible) {}

void telegramOnBackButton(void Function() handler) {}

// В тестах сервера нет.
Future<String?> httpPostJson(String url, String body) async {
  return null;
}

// На компьютере в тестах выбора фото нет.
Future<String?> pickImageDataUrl(int size, {bool png = false}) async {
  return null;
}
