// Что мини-приложение знает о запуске из Telegram.
class TelegramInfo {
  final bool inTelegram; // открыто внутри Telegram
  final String initData; // подписанные Telegram данные - отправляем серверу для входа
  final String userName;
  final String photoUrl;
  final String startParam; // код стола из ссылки t.me/бот?startapp=КОД

  const TelegramInfo({
    required this.inTelegram,
    required this.initData,
    required this.userName,
    required this.photoUrl,
    required this.startParam,
  });

  static const TelegramInfo none = TelegramInfo(
    inTelegram: false,
    initData: '',
    userName: '',
    photoUrl: '',
    startParam: '',
  );
}
