// Проверки правил: комбинации, побочные банки и тысячи случайных раздач.
// Запуск: node --test backend/test/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { PokerTable, evaluateBest } from '../engine.js';

function score(cards) {
  return evaluateBest(cards.split(' '));
}

test('комбинации сравниваются правильно', () => {
  assert.equal(score('Ah Kh Qh Jh Th 2c 3d').name, 'Роял-флеш');
  assert.equal(score('Ah 2d 3c 4s 5h Kc Kd').name, 'Стрит до пятёрки');
  assert.ok(score('6h 2d 3c 4s 5h').score > score('Ah 2d 3c 4s 5h').score);
  assert.ok(score('As Ad Kc Kd 2h').score > score('As Ad Qc Qd Kh').score);
  assert.equal(score('Ts Td Tc 4s 4h').name, 'Фулл-хаус: десятки и четвёрки');
  assert.equal(score('As Ad 7c 7d 2h').name, 'Две пары: тузы и семёрки');
  // Кикер решает.
  assert.ok(score('As Ad Kc 7d 2h').score > score('As Ad Qc 7d 2h').score);
  // Одинаковые руки - ничья.
  assert.equal(score('As Kd Qc Jd 9h').score, score('Ah Kc Qd Js 9c').score);
});

function newTable(stacks) {
  const t = new PokerTable({ smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 30 });
  t.nameTakeover = false;
  stacks.forEach((stack, i) => {
    const p = t.addPlayer(`p${i}`, `Игрок ${i}`);
    p.stack = stack;
  });
  return t;
}

test('побочные банки: короткий олл-ин выигрывает только основной банк', () => {
  const t = newTable([100, 1000, 1000]);
  t.gameStarted = true;
  t.startHand();
  // Подкладываем карты: у p0 лучшая рука, у p1 вторая.
  t.players[0].cards = ['As', 'Ad'];
  t.players[1].cards = ['Ks', 'Kd'];
  t.players[2].cards = ['2c', '7h'];
  t.deck = ['3h', '9c', '4d', 'Jh', '8s', 'Qc', '6d', '5s', 'Tc'].reverse().concat([]);
  // Все идут олл-ин.
  let guard = 0;
  while (t.isBetting() && !t.runout && guard++ < 20) {
    const p = t.playerAtSeat(t.turnSeat);
    assert.equal(t.handleAction(p.id, 'allin', 0), null);
  }
  while (t.runout) {
    t.runoutStep();
  }
  // Вскрытие: карты не видны, пока игрок сам их не откроет.
  assert.equal(t.stage, 'showdown');
  assert.equal(t.stateFor('p0', false, 'Т', 0).players[1].cards.length, 0);
  assert.equal(t.reveal('p1'), null);
  assert.equal(t.stateFor('p0', false, 'Т', 0).players[1].cards.length, 2);
  assert.equal(t.stage, 'showdown');
  t.revealAll();
  assert.equal(t.stage, 'handover');
  const total = t.players.reduce((s, p) => s + p.stack, 0);
  assert.equal(total, 2100);
  assert.equal(t.players[0].stack, 300); // основной банк: 100 x 3
  assert.equal(t.players[1].stack, 1800); // побочный банк: 900 x 2
  assert.equal(t.players[2].stack, 0);
});

test('тысячи случайных раздач: фишки не теряются, стол сохраняется и загружается', () => {
  let seed = 12345;
  function rnd(n) {
    seed = (seed * 1103515245 + 12345) % 2147483648;
    return seed % n;
  }
  let t = newTable([1000, 1000, 1000, 1000, 1000, 1000]);
  t.gameStarted = true;
  let rebuys = 0;
  let hands = 0;
  for (let step = 0; step < 200000 && hands < 3000; step++) {
    // Каждый шаг стол проходит через JSON, как на сервере.
    t = PokerTable.fromJSON(JSON.parse(JSON.stringify(t)));
    if (t.stage === 'waiting' || t.stage === 'handover') {
      const sum = t.players.reduce((s, p) => s + p.stack, 0);
      assert.equal(sum, (6 + rebuys) * 1000, `фишки в раздаче ${t.handNumber}`);
      for (const p of t.players) {
        if (p.stack === 0) {
          assert.equal(t.rebuy(p.id), null);
          rebuys++;
        }
      }
      if (rnd(50) === 0) {
        const p = t.players[rnd(t.players.length)];
        t.setSittingOut(p.id, !p.sittingOut);
      }
      if (!t.canStartHand()) {
        for (const p of t.players) {
          t.setSittingOut(p.id, false);
        }
      }
      assert.ok(t.startHand());
      hands++;
      continue;
    }
    if (t.runout) {
      t.runoutStep();
      continue;
    }
    if (t.stage === 'showdown') {
      const waiting = t.players.filter((q) => q.inHand && !q.folded && !q.revealed);
      assert.ok(waiting.length > 0, 'при вскрытии кто-то ещё не открыл карты');
      if (rnd(4) === 0) {
        t.revealAll();
      } else {
        assert.equal(t.reveal(waiting[rnd(waiting.length)].id), null);
      }
      continue;
    }
    const p = t.playerAtSeat(t.turnSeat);
    assert.ok(p && t.canAct(p), 'ход у игрока, который может ходить');
    const view = t.stateFor(p.id, false, 'Т', 0);
    const a = view.actions;
    assert.ok(a, 'у игрока есть кнопки');
    for (const other of view.players) {
      if (other.id !== p.id) {
        assert.equal(other.cards.length, 0, 'чужие карты скрыты');
      }
    }
    const x = rnd(100);
    let err;
    if (x < 5) {
      t.timeoutTurn();
    } else if (x < 18) {
      err = t.handleAction(p.id, 'fold', 0);
    } else if (x < 60) {
      err = t.handleAction(p.id, a.canCheck ? 'check' : 'call', 0);
    } else if (x < 92 && a.canRaise) {
      const amount = a.minRaiseTo + rnd(Math.max(1, Math.floor((a.maxRaiseTo - a.minRaiseTo) / 4) + 1));
      err = t.handleAction(p.id, 'raise', amount);
    } else {
      err = t.handleAction(p.id, 'allin', 0);
    }
    assert.equal(err ?? null, null);
    if (!t.handInProgress()) {
      continue;
    }
    const inPlay = t.players.reduce((s, q) => s + q.stack + q.totalBet, 0);
    assert.equal(inPlay, (6 + rebuys) * 1000, 'фишки во время раздачи');
  }
  assert.ok(hands >= 3000, `сыграно ${hands}`);
});

test('комбинация: какие карты подсвечивать', () => {
  const pair = evaluateBest('As Ad Kc 7d 2h 9s 3c'.split(' '));
  assert.deepEqual(pair.core.sort(), ['Ad', 'As']);
  const twoPair = evaluateBest('As Ad Kc Kd 2h'.split(' '));
  assert.equal(twoPair.core.length, 4);
  const high = evaluateBest('As Jd 8c 6d 2h'.split(' '));
  assert.deepEqual(high.core, ['As']);
  const flush = evaluateBest('2h 5h 9h Jh Kh Ac'.split(' '));
  assert.equal(flush.core.length, 5);
  assert.ok(!flush.core.includes('Ac'));
});
