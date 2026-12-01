import 'dart:math';

import 'platform/bridge.dart';

// Что приложение запоминает в браузере: имя гостя, его id и выбранный дизайн.
class SavedSettings {
  String name = '';
  String guestId = '';
  String design = 'neon';

  // Один общий экземпляр на всё приложение.
  static SavedSettings? instance;

  static SavedSettings load() {
    if (instance != null) {
      return instance!;
    }
    SavedSettings settings = SavedSettings();
    settings.name = storageGet('poker_name');
    settings.guestId = storageGet('poker_guest_id');
    String design = storageGet('poker_design');
    if (design.isNotEmpty) {
      settings.design = design;
    }
    if (settings.guestId.isEmpty) {
      settings.guestId = randomId();
      storageSet('poker_guest_id', settings.guestId);
    }
    instance = settings;
    return settings;
  }

  void save() {
    storageSet('poker_name', name);
    storageSet('poker_guest_id', guestId);
    storageSet('poker_design', design);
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
