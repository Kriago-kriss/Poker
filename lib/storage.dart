import 'dart:convert';
import 'dart:io';
import 'dart:math';

// Запоминаем имя игрока, его id и последний IP в маленьком файле на телефоне.
// Если сохранить не получилось - ничего страшного, просто спросим имя ещё раз.
class SavedSettings {
  String name = '';
  String playerId = '';
  String lastIp = '';

  static File settingsFile() {
    return File('${Directory.systemTemp.path}/poker_friends_settings.json');
  }

  static Future<SavedSettings> load() async {
    SavedSettings settings = SavedSettings();
    try {
      File file = settingsFile();
      if (await file.exists()) {
        Map<String, dynamic> data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        settings.name = (data['name'] ?? '').toString();
        settings.playerId = (data['playerId'] ?? '').toString();
        settings.lastIp = (data['lastIp'] ?? '').toString();
      }
    } catch (e) {
      // Файла нет или он испорчен.
    }
    if (settings.playerId.isEmpty) {
      settings.playerId = randomId();
    }
    return settings;
  }

  Future<void> save() async {
    try {
      await settingsFile().writeAsString(jsonEncode({
        'name': name,
        'playerId': playerId,
        'lastIp': lastIp,
      }));
    } catch (e) {
      // Не получилось сохранить - не страшно.
    }
  }
}

String randomId() {
  Random random = Random.secure();
  String result = '';
  for (int i = 0; i < 16; i++) {
    result = result + random.nextInt(16).toRadixString(16);
  }
  return result;
}
