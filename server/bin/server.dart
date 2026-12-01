import 'dart:io';

import 'package:poker_server/game_server.dart';
import 'package:poker_server/telegram.dart';

// Запуск сервера покера.
// Настройки берутся из переменных окружения:
//   PORT         - порт (Render задаёт сам)
//   BOT_TOKEN    - токен бота от @BotFather
//   PUBLIC_URL   - адрес сервера в интернете (на Render берётся из RENDER_EXTERNAL_URL)
//   WEB_DIR      - папка с собранной игрой (по умолчанию ./web)
//   ALLOW_GUESTS - 0, чтобы пускать только через Telegram (по умолчанию гости разрешены)
Future<void> main() async {
  Map<String, String> env = Platform.environment;
  int port = int.tryParse(env['PORT'] ?? '') ?? 8080;
  String webDir = env['WEB_DIR'] ?? 'web';
  String botToken = (env['BOT_TOKEN'] ?? '').trim();
  String publicUrl = (env['PUBLIC_URL'] ?? env['RENDER_EXTERNAL_URL'] ?? '').trim();
  while (publicUrl.endsWith('/')) {
    publicUrl = publicUrl.substring(0, publicUrl.length - 1);
  }
  bool allowGuests = (env['ALLOW_GUESTS'] ?? '1') != '0';

  TelegramBot? bot;
  if (botToken.isNotEmpty) {
    bot = TelegramBot(botToken, publicUrl);
  } else {
    print('BOT_TOKEN не задан: вход через Telegram без проверки подписи');
  }

  GameServer server = GameServer(
    webDir: webDir,
    botToken: botToken,
    allowGuests: allowGuests,
    bot: bot,
  );
  await server.start(port);
  print('Покер-сервер запущен на порту $port (игра из папки $webDir)');

  if (bot != null) {
    await bot.setup();
  }
}
