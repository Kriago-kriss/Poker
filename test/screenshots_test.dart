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
import 'package:poker_friends/storage.dart';
import 'package:poker_friends/ui/create_table_screen.dart';
import 'package:poker_friends/ui/join_screen.dart';
import 'package:poker_friends/ui/design.dart';
import 'package:poker_friends/ui/home_screen.dart';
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
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('screens/$name.png'));
}

TableScreen preview(Map<String, dynamic> state) {
  state['code'] = 'K7M4';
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

  testWidgets('settings', skip: skipScreens, (WidgetTester tester) async {
    await setPhone(tester);
    await tester.pumpWidget(app(neonDesign, const SettingsScreen()));
    await shot(tester, 'neon_7_settings');
  });
}
