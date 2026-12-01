// Простые проверки правил игры. Запуск: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:poker_friends/game/cards.dart';
import 'package:poker_friends/game/hand_eval.dart';
import 'package:poker_friends/game/table.dart';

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
}
