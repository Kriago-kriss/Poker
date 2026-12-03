// Простые проверки правил игры. Запуск: flutter test
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poker_engine/cards.dart';
import 'package:poker_engine/hand_eval.dart';
import 'package:poker_engine/table.dart';
import 'package:poker_friends/ui/design.dart';
import 'package:poker_friends/ui/table_screen.dart';

List<PlayingCard> cards(String text) {
  List<PlayingCard> result = [];
  for (String code in text.split(' ')) {
    result.add(PlayingCard.fromCode(code));
  }
  return result;
}

void main() {
  test('Роял-флеш сильнее каре', () {
    HandValue royal = evaluateBest(cards('As Ks Qs Js Ts 2d 3c'));
    HandValue quads = evaluateBest(cards('Kh Kd Kc Ks 5h 5d Qc'));
    expect(royal.name, 'Роял-флеш');
    expect(quads.name, 'Каре королей');
    expect(royal.score > quads.score, true);
  });

  test('Стрит от туза до пятёрки', () {
    HandValue wheel = evaluateBest(cards('Ah 2d 3c 4s 5h Kd Qc'));
    expect(wheel.name, 'Стрит до пятёрки');
  });

  test('Раздача начинается, когда за столом двое', () {
    PokerTable table = PokerTable(smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 0);
    table.addPlayer('a', 'Аня');
    table.addPlayer('b', 'Боря');
    expect(table.startHand(), true);
    expect(table.stage, 'preflop');
    expect(table.potTotal(), 30);
  });

  testWidgets('Кнопки хода прячутся сразу после нажатия, не дожидаясь сервера', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    PokerTable t = PokerTable(smallBlind: 10, bigBlind: 20, startStack: 1500, turnSeconds: 30);
    t.addPlayer('me', 'Коля');
    t.addPlayer('a', 'Анна');
    t.addPlayer('b', 'Боря');
    t.gameStarted = true;
    t.startHand();
    for (int step = 0; step < 20 && t.playerAtSeat(t.turnSeat)!.id != 'me'; step++) {
      Player p = t.playerAtSeat(t.turnSeat)!;
      t.handleAction(p.id, p.bet < t.currentBet ? 'call' : 'check', 0);
    }
    expect(t.playerAtSeat(t.turnSeat)!.id, 'me');
    Map<String, dynamic> state = t.stateFor('me', true, 'Стол', 30000);
    state['code'] = 'TEST';
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(neonDesign),
      home: TableScreen(enter: const {'type': 'join', 'code': 'TEST'}, previewState: state),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Пас'), findsOneWidget);
    await tester.tap(find.text('Пас'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Пас'), findsNothing);
    expect(find.text('Ход отправлен…'), findsOneWidget);
    // Сервер так и не ответил - через 4 секунды кнопки возвращаются.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Пас'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
