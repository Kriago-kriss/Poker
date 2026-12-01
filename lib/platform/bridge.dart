// Связь с браузером и Telegram. В браузере (Telegram Mini App) работает bridge_web.dart,
// а в тестах на компьютере - заглушка bridge_stub.dart.
export 'telegram_info.dart';
export 'bridge_stub.dart' if (dart.library.js_interop) 'bridge_web.dart';
