// Скриншоты экранов в обоих дизайнах. Запускается на GitHub (workflow «Скриншоты»):
// flutter test test/screenshots_test.dart --update-goldens
// Картинки появляются в ветке screenshots репозитория.
// Без переменной окружения SCREENSHOTS=1 эти тесты пропускаются.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poker_engine/table.dart';
import 'package:poker_friends/net/account.dart';
import 'package:poker_friends/storage.dart';
import 'package:poker_friends/ui/admin_screen.dart';
import 'package:poker_friends/ui/create_table_screen.dart';
import 'package:poker_friends/ui/join_screen.dart';
import 'package:poker_friends/ui/design.dart';
import 'package:poker_friends/ui/home_screen.dart';
import 'package:poker_friends/ui/profile_screen.dart';
import 'package:poker_friends/ui/settings_screen.dart';
import 'package:poker_friends/ui/table_screen.dart';

Future<void> loadFont(String family, List<String> paths) async {
  FontLoader loader = FontLoader(family);
  int added = 0;
  for (String path in paths) {
    File file = File(path);
    if (file.existsSync()) {
      Uint8List bytes = file.readAsBytesSync();
      loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      added++;
    }
  }
  if (added > 0) {
    await loader.load();
  }
}

Widget app(PokerDesign design, Widget home) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(design),
    home: home,
  );
}

Future<void> setPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
}

Future<void> shot(WidgetTester tester, String name) async {
  // Даём доиграть анимациям появления.
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pump(const Duration(milliseconds: 1500));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('screens/$name.png'));
}

TableScreen preview(Map<String, dynamic> state) {
  state['code'] = 'K7M4';
  // Звания, рамки и аватарки игроков - как пришли бы с сервера.
  Map<String, List<Object>> looks = {
    'me': [23, 'rank1', 'icon:3', ''],
    'a': [61, 'halloween', 'icon:8', 'Тот самый дем'],
    'i': [5, 'newyear', 'icon:15', 'Счастливчик'],
    'm': [0, 'none', 'icon:20', 'Бот'],
  };
  for (dynamic item in state['players'] as List<dynamic>) {
    Map<String, dynamic> p = item as Map<String, dynamic>;
    List<Object> look = looks[p['id']] ?? [1, 'none', '', ''];
    p['level'] = look[0];
    p['frame'] = look[1];
    p['avatar'] = look[2];
    p['title'] = look[3];
    if (p['id'] == 'm') {
      p['name'] = 'Бот Гоша';
      p['bot'] = true;
    }
  }
  return TableScreen(enter: const {'type': 'join', 'code': 'K7M4'}, previewState: state);
}

PokerTable makeTable() {
  PokerTable t = PokerTable(smallBlind: 10, bigBlind: 20, startStack: 1500, turnSeconds: 30);
  t.addPlayer('me', 'Коля');
  t.addPlayer('a', 'Анна');
  t.addPlayer('i', 'Илья');
  t.addPlayer('m', 'Макс');
  return t;
}

// Играем до флопа, где Анна ставит, а ход - мой.
PokerTable tableOnFlop() {
  PokerTable t = makeTable();
  t.gameStarted = true;
  t.startHand();
  for (int step = 0; step < 60; step++) {
    Player p = t.playerAtSeat(t.turnSeat)!;
    if (t.stage == 'flop' && p.id == 'me' && t.currentBet > 0) {
      break;
    }
    if (t.stage == 'flop' && p.id == 'a' && t.currentBet == 0) {
      t.handleAction(p.id, 'raise', 60);
    } else if (p.bet < t.currentBet) {
      t.handleAction(p.id, 'call', 0);
    } else {
      t.handleAction(p.id, 'check', 0);
    }
  }
  return t;
}

bool skipScreens = Platform.environment['SCREENSHOTS'] != '1';

void main() {
  setUpAll(() async {
    String fonts = Platform.environment['MATERIAL_FONTS'] ?? '';
    // Те же шрифты, что и в игре.
    await loadFont('Roboto', ['fonts/Roboto-Regular.ttf', 'fonts/Roboto-Bold.ttf', 'fonts/Roboto-Black.ttf']);
    await loadFont('PokerSerif', ['fonts/DejaVuSerif.ttf', 'fonts/DejaVuSerif-Bold.ttf']);
    await loadFont('PokerSymbols', ['fonts/PokerSymbols.ttf']);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    SavedSettings.instance = SavedSettings()
      ..name = 'Коля'
      ..guestId = 'me';
    currentAccount.value = AccountInfo.fromJson({
      'id': 'g_me',
      'name': 'Коля',
      'balance': 48500,
      'atTables': 1500,
      'bonusAmount': 10000,
      'bonusReady': true,
      'bonusInMs': 0,
      'stats': {'hands': 412, 'wins': 97, 'won': 186400, 'lost': 141900, 'net': 44500},
      'level': {'level': 23, 'rank': 1, 'step': 2, 'xp': 112000, 'levelXp': 112000, 'nextXp': 124000},
      'avatar': 'icon:3',
      'avatarChoice': 'icon:3',
      'hasPhoto': false,
      'frame': 'rank1',
      'pid': 100007,
      'isAdmin': true,
      'frames': ['newyear', 'cosmos'],
      'title': 'vocal',
      'titleText': 'Куратор Вокала',
      'titles': ['vocal', 'dron'],
      'achievements': [
        {'id': 'novice', 'text': 'Новичок', 'desc': 'Сыграть первую раздачу', 'goal': 1, 'value': 1, 'unlocked': true},
        {'id': 'lucky', 'text': 'Счастливчик', 'desc': 'Выиграть 10 раздач', 'goal': 10, 'value': 10, 'unlocked': true},
        {'id': 'fortunate', 'text': 'Удачливый', 'desc': 'Выиграть 100 раздач', 'goal': 100, 'value': 97, 'unlocked': false},
        {'id': 'quads', 'text': 'Мастер Каре', 'desc': 'Выиграть с каре', 'goal': 1, 'value': 0, 'unlocked': false},
        {'id': 'highroller', 'text': 'Хайроллер', 'desc': 'Выиграть банк в 100 000 фишек', 'goal': 100000, 'value': 23500, 'unlocked': false},
      ],
    });
  });

  for (PokerDesign design in allDesigns) {
    String id = design.id;

    testWidgets('$id home', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const HomeScreen()));
      await shot(tester, '${id}_1_home');
    });

    testWidgets('$id create', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const CreateTableScreen()));
      await shot(tester, '${id}_2_create');
    });

    testWidgets('$id join', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const JoinScreen()));
      await tester.enterText(find.byType(TextField), 'k7m4');
      await shot(tester, '${id}_2b_join');
    });

    testWidgets('$id lobby', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = makeTable();
      await tester.pumpWidget(app(design, preview(t.stateFor('me', true, 'Стол друзей', 0))));
      await shot(tester, '${id}_3_lobby');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id table', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = tableOnFlop();
      await tester.pumpWidget(app(design, preview(t.stateFor('me', true, 'Стол друзей', 21000))));
      await shot(tester, '${id}_4_table');
      await tester.tap(find.text('Рейз'));
      await shot(tester, '${id}_5_raise');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id showdown', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = tableOnFlop();
      for (int step = 0; step < 60 && t.isBetting; step++) {
        Player p = t.playerAtSeat(t.turnSeat)!;
        if (p.bet < t.currentBet) {
          t.handleAction(p.id, 'call', 0);
        } else {
          t.handleAction(p.id, 'check', 0);
        }
      }
      await tester.pumpWidget(app(design, preview(t.stateFor('me', true, 'Стол друзей', 0))));
      await shot(tester, '${id}_6_showdown');
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (PokerDesign design in allDesigns) {
    String id = design.id;

    testWidgets('$id profile', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const ProfileScreen()));
      await shot(tester, '${id}_8_profile');
      await tester.drag(find.byType(ListView).first, const Offset(0, -900));
      await shot(tester, '${id}_8b_profile_pickers');
      await tester.drag(find.byType(ListView).first, const Offset(0, -1400));
      await shot(tester, '${id}_8c_profile_titles');
    });

    testWidgets('$id admin', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, AdminUserScreen(pid: 100007, previewUser: currentAccount.value)));
      await shot(tester, '${id}_10_admin_user');
      await tester.drag(find.byType(ListView).first, const Offset(0, -1100));
      await shot(tester, '${id}_10b_admin_user_frames');
      await tester.pumpWidget(app(design, const PromoEditScreen()));
      await shot(tester, '${id}_11_promo');
    });

    testWidgets('$id ranks', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const RanksScreen(level: 23)));
      await shot(tester, '${id}_9_ranks');
    });

    testWidgets('$id reveal and emotes', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = tableOnFlop();
      for (int step = 0; step < 60 && t.isBetting; step++) {
        Player p = t.playerAtSeat(t.turnSeat)!;
        if (p.bet < t.currentBet) {
          t.handleAction(p.id, 'call', 0);
        } else {
          t.handleAction(p.id, 'check', 0);
        }
      }
      Map<String, dynamic> s = t.stateFor('me', true, 'Стол друзей', 0);
      // Делаем из конца раздачи вскрытие: Анна уже открыла карты, остальные ещё нет.
      s['stage'] = 'showdown';
      s['revealMsLeft'] = 14000;
      s['revealSeconds'] = 20;
      s['emotes'] = [
        {'n': 1, 'id': 'i', 'e': 1},
        {'n': 2, 'id': 'm', 'e': 7},
      ];
      for (dynamic item in s['players'] as List<dynamic>) {
        Map<String, dynamic> p = item as Map<String, dynamic>;
        p['won'] = 0;
        bool open = p['id'] == 'a';
        p['revealed'] = open;
        p['mustReveal'] = !open && p['folded'] != true;
        if (!open && p['id'] != 'me') {
          p['cards'] = <dynamic>[];
          p['handName'] = '';
        }
      }
      await tester.pumpWidget(app(design, preview(s)));
      await shot(tester, '${id}_6b_reveal');
      await tester.tap(find.text('?'));
      await shot(tester, '${id}_6c_combos');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('settings', skip: skipScreens, (WidgetTester tester) async {
    await setPhone(tester);
    await tester.pumpWidget(app(neonDesign, const SettingsScreen()));
    await shot(tester, 'neon_7_settings');
  });
}
