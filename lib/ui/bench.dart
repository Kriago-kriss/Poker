import 'package:flutter/material.dart';

import 'package:poker_engine/table.dart';

import 'table_screen.dart';

// Замеры плавности: стол без сервера, всегда одинаковый. Открывается адресом
// /?bench=table&n=8&turn=me (n - игроков, turn=me - ход мой, иначе ход соперника).
// fold=k - сколько соперников сбросили карты, skin=колода. Результаты замеров - в PERF.md.

final Map<String, String> benchParams = Uri.base.queryParameters;

bool get benchMode => benchParams['bench'] == 'table';

Map<String, dynamic> benchTableState() {
  int n = int.tryParse(benchParams['n'] ?? '') ?? 6;
  bool myTurn = benchParams['turn'] == 'me';
  const List<String> names = ['Коля', 'Анна', 'Илья', 'Макс', 'Степа', 'Даша', 'Олег', 'Вика'];
  PokerTable t = PokerTable(smallBlind: 10, bigBlind: 20, startStack: 1500, turnSeconds: 600);
  for (int i = 0; i < n.clamp(2, 8); i++) {
    t.addPlayer(i == 0 ? 'me' : 'p$i', names[i]);
  }
  t.gameStarted = true;
  t.startHand();
  // До флопа все уравнивают (кроме fold=k соперников, которые сбрасывают); на флопе ход доходит до нужного игрока.
  int folds = int.tryParse(benchParams['fold'] ?? '') ?? 0;
  for (int step = 0; step < 200; step++) {
    Player p = t.playerAtSeat(t.turnSeat)!;
    if (t.stage == 'flop' && (myTurn ? p.id == 'me' : p.id != 'me')) {
      break;
    }
    bool fold = t.stage == 'preflop' && p.id != 'me' && folds > 0;
    if (fold) {
      folds--;
    }
    t.handleAction(p.id, fold ? 'fold' : (p.bet < t.currentBet ? 'call' : 'check'), 0);
  }
  Map<String, dynamic> s = t.stateFor('me', true, 'Замер', 600000);
  s['code'] = 'BNCH';
  s['skin'] = benchParams['skin'] ?? 'classic';
  return s;
}

class BenchApp extends StatelessWidget {
  const BenchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return TableScreen(enter: const {'type': 'join', 'code': 'BNCH'}, previewState: benchTableState());
  }
}
