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
import 'package:poker_friends/ui/decks_screen.dart';
import 'package:poker_friends/ui/shop_screen.dart';
import 'package:poker_friends/ui/shell.dart';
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

// Стол на n игроков на флопе (все уравнивают).
PokerTable tableWith(int n) {
  const List<String> names = ['Коля', 'Анна', 'Илья', 'Макс', 'Степа', 'Даша', 'Олег', 'Вика'];
  PokerTable t = PokerTable(smallBlind: 10, bigBlind: 20, startStack: 1500, turnSeconds: 30);
  for (int i = 0; i < n; i++) {
    t.addPlayer(i == 0 ? 'me' : 'p$i', names[i]);
  }
  t.gameStarted = true;
  t.startHand();
  for (int step = 0; step < 80 && t.stage == 'preflop'; step++) {
    Player p = t.playerAtSeat(t.turnSeat)!;
    t.handleAction(p.id, p.bet < t.currentBet ? 'call' : 'check', 0);
  }
  return t;
}

// Телефон в Telegram: сверху шапка Telegram, поэтому столу достаётся меньше высоты.
Future<void> setTelegram(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1179, 2058);
  tester.view.devicePixelRatio = 3;
}

Future<void> setLandscape(WidgetTester tester) async {
  tester.view.physicalSize = const Size(2340, 1080);
  tester.view.devicePixelRatio = 2.75;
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
      'titleColor': 'gold',
      'usd': 123456,
      'savings': 250000,
      'savingsPerDay': 252.0,
      'savingsFrac': 0.42,
      'savingsRate': 0.000042,
      'savingsNextGain': 10.5,
      'savingsNextAt': 1800000 + 39 * 60000,
      'serverTime': 1800000,
      'daily': {'rewards': [1000, 2000, 1000, 1500, 5000, 1000, 7000], 'day': 3, 'claimed': true},
      'deck': 'foxmoon',
      'designs': ['newyear'],
      'decks': [
        {'id': 'classic', 'name': 'Классика', 'free': true, 'count': 52, 'built': true, 'cards': ''},
        {'id': 'foxmoon', 'name': 'Лисья луна', 'free': false, 'count': 52, 'built': true, 'cards': '1' * 52},
        {'id': 'neon', 'name': 'Неоновая ночь', 'free': false, 'count': 37, 'built': false, 'cards': '${'1' * 37}${'0' * 15}'},
        {'id': 'imperial', 'name': 'Имперское золото', 'free': false, 'count': 52, 'built': false, 'cards': '1' * 52},
      ],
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

  // Кейс для магазина.
  Map<String, dynamic> foxCase = {
    'id': 'c1', 'name': 'Лисий кейс', 'color': '#2FBF71', 'price': 500, 'mode': 'count', 'limit': 100, 'opened': 37,
    'cashback': 50, 'status': 'active', 'pity': 3,
    'drops': [
      {'kind': 'card', 'deck': 'foxmoon', 'name': 'Карта «Лисья луна»', 'weight': 70, 'chance': 0.7},
      {'kind': 'frame', 'id': 'newyear', 'name': 'Рамка «Новый год»', 'weight': 10, 'chance': 0.1},
      {'kind': 'title', 'id': 'dron', 'name': 'Дрон', 'color': 'gold', 'weight': 5, 'chance': 0.05},
      {'kind': 'chips', 'amount': 25000, 'name': '25000 фишек', 'weight': 15, 'chance': 0.15},
    ],
  };

  for (PokerDesign design in allDesigns) {
    String id = design.id;

    testWidgets('$id tabs', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const MainShell()));
      await shot(tester, '${id}_12_home_tabs');
      shellTab.value = tabBank;
      await shot(tester, '${id}_13_bank');
      shellTab.value = tabDecks;
      await shot(tester, '${id}_14_decks');
      shellTab.value = tabHome;
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id shop', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, Scaffold(body: Padding(
        padding: const EdgeInsets.fromLTRB(18, 60, 18, 0),
        child: Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(width: 175, child: CaseTile(info: foxCase, onTap: () {})),
          SizedBox(width: 175, child: CaseTile(info: {...foxCase, 'name': 'Неон', 'color': '#7C4DFF', 'status': 'soldout'}, onTap: () {})),
        ]),
      ))));
      await shot(tester, '${id}_15_shop');
      await tester.pumpWidget(app(design, CaseScreen(info: foxCase)));
      await shot(tester, '${id}_16_case');
      await tester.pumpWidget(app(design, Scaffold(body: RouletteDialog(info: foxCase, drop: {
        'kind': 'card', 'deck': 'foxmoon', 'card': 'Qh', 'cardName': 'Дама червей', 'name': 'Карта «Лисья луна»', 'isNew': true,
      }))));
      await tester.pump(const Duration(milliseconds: 6000));
      await shot(tester, '${id}_17_roulette');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id deck viewer', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      await tester.pumpWidget(app(design, const DeckDetailScreen(deckId: 'neon')));
      await shot(tester, '${id}_18_deck_neon');
      await tester.pumpWidget(app(design, CardViewer(skin: id == 'release' ? 'stairs' : (id == 'classic' ? 'viim' : 'foxmoon'), codes: const ['Ah', 'Kd', 'Qs'], start: 'Ah')));
      await shot(tester, '${id}_19_card_viewer');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id skins at table', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = tableOnFlop();
      Map<String, dynamic> s = t.stateFor('me', true, 'Стол друзей', 21000);
      s['skin'] = id == 'neon' ? 'neon' : (id == 'classic' ? 'imperial' : (id == 'release' ? 'stairs' : 'foxmoon'));
      await tester.pumpWidget(app(design, preview(s)));
      await shot(tester, '${id}_20_table_skin');
      // Зритель (новый экран: иначе стол оставил бы прежнее состояние).
      await tester.pumpWidget(const SizedBox());
      Map<String, dynamic> w = t.stateFor('watcher', false, 'Стол друзей', 21000);
      w['watching'] = true;
      w['watchers'] = ['Зритель'];
      w['maxWatchers'] = 3;
      w['seatsFree'] = 0;
      w['botsCount'] = 1;
      await tester.pumpWidget(app(design, preview(w)));
      await shot(tester, '${id}_21_watcher');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id table sizes', skip: skipScreens, (WidgetTester tester) async {
      // Вдвоём - карты стола крупные; боком - места сверху и по бокам.
      for ((String, int, String) v in [
        ('25_headsup', 2, 'phone'), ('29_portrait8', 8, 'phone'), ('30_portrait5', 5, 'phone'),
        ('26_landscape', 4, 'side'), ('27_landscape_hu', 2, 'side'), ('28_landscape8', 8, 'side'),
        ('34_tg_hu', 2, 'tg'), ('35_tg4', 4, 'tg'), ('36_tg6', 6, 'tg'), ('37_tg8', 8, 'tg'),
      ]) {
        if (v.$3 == 'side') {
          await setLandscape(tester);
        } else if (v.$3 == 'tg') {
          await setTelegram(tester);
        } else {
          await setPhone(tester);
        }
        PokerTable t = tableWith(v.$2);
        Map<String, dynamic> s = t.stateFor('me', true, 'Стол друзей', 21000);
        s['skin'] = 'stairs';
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(app(design, preview(s)));
        // Картинки колоды грузятся по-настоящему - даём им время.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await shot(tester, '${id}_${v.$1}');
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id showdown at full table', skip: skipScreens, (WidgetTester tester) async {
      // Вскрытие за полным столом: открытые карты соперников крупнее рубашек и читаются.
      await setPhone(tester);
      PokerTable t = tableWith(8);
      for (int step = 0; step < 200 && t.isBetting; step++) {
        Player p = t.playerAtSeat(t.turnSeat)!;
        t.handleAction(p.id, p.bet < t.currentBet ? 'call' : 'check', 0);
      }
      Map<String, dynamic> s = t.stateFor('me', true, 'Стол друзей', 0);
      s['skin'] = id == 'neon' ? 'foxmoon' : (id == 'classic' ? 'viim' : 'stairs');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(design, preview(s)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await shot(tester, '${id}_31_showdown8');
      // Боком, мой ход и открыт рейз.
      await setLandscape(tester);
      PokerTable f = tableOnFlop();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(design, preview(f.stateFor('me', true, 'Стол друзей', 21000))));
      await shot(tester, '${id}_32_landscape_turn');
      await tester.tap(find.text('Рейз'));
      await shot(tester, '${id}_33_landscape_raise');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$id rebuy timer', skip: skipScreens, (WidgetTester tester) async {
      await setPhone(tester);
      PokerTable t = tableOnFlop();
      Map<String, dynamic> s = t.stateFor('me', true, 'Стол друзей', 0);
      // Раздача кончилась, у меня 0 фишек: 7 секунд на докупку.
      s['stage'] = 'handover';
      s['actions'] = null;
      for (dynamic item in s['players'] as List<dynamic>) {
        Map<String, dynamic> p = item as Map<String, dynamic>;
        p['inHand'] = false;
        p['hasCards'] = false;
        if (p['id'] == 'me') {
          p['stack'] = 0;
        }
      }
      s['rebuyMsLeft'] = 7000;
      s['rebuySeconds'] = 10;
      s['rebuying'] = {'me': 7000};
      await tester.pumpWidget(app(design, preview(s)));
      await shot(tester, '${id}_22_rebuy');
      // Не успел - смотрит игру.
      await tester.pumpWidget(const SizedBox());
      Map<String, dynamic> w = t.stateFor('me_out', false, 'Стол друзей', 21000);
      w['watching'] = true;
      w['bustedOut'] = true;
      w['watchers'] = ['Коля'];
      w['maxWatchers'] = 3;
      w['seatsFree'] = 1;
      w['botsCount'] = 1;
      await tester.pumpWidget(app(design, preview(w)));
      await shot(tester, '${id}_23_busted');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('promo with secret design', skip: skipScreens, (WidgetTester tester) async {
    await setPhone(tester);
    await tester.pumpWidget(app(neonDesign, const PromoEditScreen(promo: {'code': 'SNOW2027', 'mode': 'forever', 'designs': ['newyear'], 'decks': ['stairs'], 'chips': 2027})));
    await shot(tester, 'neon_24_promo_design');
  });

  testWidgets('settings', skip: skipScreens, (WidgetTester tester) async {
    await setPhone(tester);
    await tester.pumpWidget(app(neonDesign, const SettingsScreen()));
    await shot(tester, 'neon_7_settings');
    await tester.pumpWidget(app(newYearDesign, const SettingsScreen()));
    await shot(tester, 'newyear_7_settings');
  });
}
