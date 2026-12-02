import 'dart:js_interop';

import 'telegram_info.dart';

// Работа с браузером и Telegram через JavaScript.

// ------------------------------------------------------------ WebSocket

@JS('WebSocket')
extension type _JSWebSocket._(JSObject _) implements JSObject {
  external factory _JSWebSocket(String url);
  external void send(String data);
  external void close();
  external set onopen(JSFunction? value);
  external set onmessage(JSFunction? value);
  external set onclose(JSFunction? value);
  external set onerror(JSFunction? value);
}

extension type _JSMessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

// Соединение с сервером игры.
class GameSocket {
  void Function()? onOpen;
  void Function(String data)? onMessage;
  void Function()? onClose;

  late _JSWebSocket _socket;
  bool _closed = false;

  GameSocket(String url) {
    _socket = _JSWebSocket(url);
    _socket.onopen = ((JSAny? event) {
      onOpen?.call();
    }).toJS;
    _socket.onmessage = ((_JSMessageEvent event) {
      JSAny? data = event.data;
      if (data != null) {
        onMessage?.call((data as JSString).toDart);
      }
    }).toJS;
    _socket.onclose = ((JSAny? event) {
      if (!_closed) {
        _closed = true;
        onClose?.call();
      }
    }).toJS;
    _socket.onerror = ((JSAny? event) {
      // После ошибки браузер сам вызовет onclose.
    }).toJS;
  }

  void send(String data) {
    try {
      _socket.send(data);
    } catch (e) {
      // Соединение ещё не открыто или уже закрыто.
    }
  }

  void close() {
    _closed = true;
    try {
      _socket.close();
    } catch (e) {
      // Уже закрыто.
    }
  }
}

// ------------------------------------------------------------ хранилище браузера

@JS('localStorage')
external _JSStorage? get _localStorage;

extension type _JSStorage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
}

String storageGet(String key) {
  try {
    return _localStorage?.getItem(key) ?? '';
  } catch (e) {
    return '';
  }
}

void storageSet(String key, String value) {
  try {
    _localStorage?.setItem(key, value);
  } catch (e) {
    // Хранилище недоступно - просто не запомним.
  }
}

// ------------------------------------------------------------ запросы к серверу (fetch)

@JS('fetch')
external JSPromise<_JSResponse> _fetch(String url, JSAny init);

extension type _JSResponse._(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<JSString> text();
}

// POST с JSON. Возвращает текст ответа или null, если сервер недоступен.
Future<String?> httpPostJson(String url, String body) async {
  try {
    JSAny init = <String, Object>{
      'method': 'POST',
      'headers': <String, String>{'Content-Type': 'application/json'},
      'body': body,
      'cache': 'no-store',
    }.jsify()!;
    _JSResponse response = await _fetch(url, init).toDart;
    if (response.status != 200) {
      return null;
    }
    JSString text = await response.text().toDart;
    return text.toDart;
  } catch (e) {
    return null;
  }
}

// ------------------------------------------------------------ фото из галереи

@JS('pokerPickImage')
external JSPromise<JSString?> _pickImage(int size, String format);

// Выбрать фото и уменьшить до size×size. null - ничего не выбрали, 'error' - не получилось.
// png: true - сохранить прозрачность (для рамок).
Future<String?> pickImageDataUrl(int size, {bool png = false}) async {
  try {
    JSString? result = await _pickImage(size, png ? 'png' : 'jpeg').toDart;
    return result?.toDart;
  } catch (e) {
    return 'error';
  }
}

// ------------------------------------------------------------ Telegram Mini App

@JS('Telegram')
external _JSTelegram? get _telegram;

extension type _JSTelegram._(JSObject _) implements JSObject {
  @JS('WebApp')
  external _JSWebApp? get webApp;
}

extension type _JSWebApp._(JSObject _) implements JSObject {
  external String get initData;
  external _JSInitData? get initDataUnsafe;
  external void ready();
  external void expand();
  external bool isVersionAtLeast(String version);
  external void disableVerticalSwipes();
  external void setHeaderColor(String color);
  external void setBackgroundColor(String color);
  external void setBottomBarColor(String color);
  external void openTelegramLink(String url);
  @JS('HapticFeedback')
  external _JSHaptic? get haptic;
  @JS('BackButton')
  external _JSBackButton? get backButton;
}

extension type _JSInitData._(JSObject _) implements JSObject {
  external _JSUser? get user;
  @JS('start_param')
  external String? get startParam;
}

extension type _JSUser._(JSObject _) implements JSObject {
  @JS('first_name')
  external String? get firstName;
  @JS('photo_url')
  external String? get photoUrl;
}

extension type _JSHaptic._(JSObject _) implements JSObject {
  external void impactOccurred(String style);
}

extension type _JSBackButton._(JSObject _) implements JSObject {
  external void show();
  external void hide();
  external void onClick(JSFunction callback);
}

_JSWebApp? _app() {
  try {
    _JSWebApp? app = _telegram?.webApp;
    if (app == null || app.initData.isEmpty) {
      return null; // страница открыта не в Telegram
    }
    return app;
  } catch (e) {
    return null;
  }
}

bool _versionAtLeast(_JSWebApp app, String version) {
  try {
    return app.isVersionAtLeast(version);
  } catch (e) {
    return false;
  }
}

TelegramInfo readTelegram() {
  _JSWebApp? app = _app();
  if (app == null) {
    return TelegramInfo.none;
  }
  String name = '';
  String photo = '';
  String startParam = '';
  try {
    _JSInitData? data = app.initDataUnsafe;
    name = data?.user?.firstName ?? '';
    photo = data?.user?.photoUrl ?? '';
    startParam = data?.startParam ?? '';
  } catch (e) {
    // Нет данных - не страшно.
  }
  return TelegramInfo(
    inTelegram: true,
    initData: app.initData,
    userName: name,
    photoUrl: photo,
    startParam: startParam,
  );
}

// Приложение готово: разворачиваем на весь экран и запрещаем закрывать свайпом вниз.
void telegramSetup() {
  _JSWebApp? app = _app();
  if (app == null) {
    return;
  }
  try {
    app.ready();
    app.expand();
    if (_versionAtLeast(app, '7.7')) {
      app.disableVerticalSwipes();
    }
  } catch (e) {
    // Старая версия Telegram.
  }
}

void telegramSetColors(String hexColor) {
  _JSWebApp? app = _app();
  if (app == null) {
    return;
  }
  try {
    if (_versionAtLeast(app, '6.1')) {
      app.setHeaderColor(hexColor);
      app.setBackgroundColor(hexColor);
    }
    if (_versionAtLeast(app, '7.10')) {
      app.setBottomBarColor(hexColor);
    }
  } catch (e) {
    // Старая версия Telegram.
  }
}

void telegramHaptic(String style) {
  _JSWebApp? app = _app();
  if (app == null || !_versionAtLeast(app, '6.1')) {
    return;
  }
  try {
    app.haptic?.impactOccurred(style);
  } catch (e) {
    // Нет вибрации.
  }
}

// Открыть ссылку t.me внутри Telegram. Возвращает false, если мы не в Telegram.
bool telegramOpenLink(String url) {
  _JSWebApp? app = _app();
  if (app == null) {
    return false;
  }
  try {
    app.openTelegramLink(url);
    return true;
  } catch (e) {
    return false;
  }
}

void telegramSetBackButton(bool visible) {
  _JSWebApp? app = _app();
  if (app == null || !_versionAtLeast(app, '6.1')) {
    return;
  }
  try {
    if (visible) {
      app.backButton?.show();
    } else {
      app.backButton?.hide();
    }
  } catch (e) {
    // Нет кнопки «Назад».
  }
}

void telegramOnBackButton(void Function() handler) {
  _JSWebApp? app = _app();
  if (app == null || !_versionAtLeast(app, '6.1')) {
    return;
  }
  try {
    app.backButton?.onClick((() {
      handler();
    }).toJS);
  } catch (e) {
    // Нет кнопки «Назад».
  }
}
