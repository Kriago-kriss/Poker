// Боты: ходят по правилам, раздачи доигрываются, и они не проигрывают всегда.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { PokerTable, evaluateBest } from '../engine.js';
import { botAct, botDecide, newBotStyle } from '../bots.js';

// Простой «человек»: играет пары и картинки, повышает с сильной рукой.
function simplePlayer(t, p) {
  const toCall = t.currentBet - p.bet;
  const cards = p.cards.concat(t.board);
  const value = evaluateBest(cards.length >= 5 ? cards : cards.concat([])).score;
  const ranks = p.cards.map((c) => 'TJQKA'.includes(c[0]));
  const strong = t.board.length === 0 ? p.cards[0][0] === p.cards[1][0] || (ranks[0] && ranks[1]) : value >= 2 * 1e10;
  if (strong && !p.raiseBlocked && p.stack > toCall) {
    return t.handleAction(p.id, 'raise', t.currentBet + t.minRaise * 2);
  }
  if (toCall === 0) {
    return t.handleAction(p.id, 'check', 0);
  }
  if (toCall <= t.bigBlind * 3 || strong) {
    return t.handleAction(p.id, 'call', 0);
  }
  return t.handleAction(p.id, 'fold', 0);
}

function playHand(t) {
  for (let guard = 0; guard < 500 && t.isBetting(); guard++) {
    if (t.runout) {
      t.runoutStep();
      continue;
    }
    const p = t.playerAtSeat(t.turnSeat);
    if (p.bot) {
      botAct(t);
    } else {
      const err = simplePlayer(t, p);
      if (err) {
        t.handleAction(p.id, 'fold', 0);
      }
    }
  }
  if (t.stage === 'showdown') {
    t.revealAll();
  }
  assert.equal(t.stage, 'handover');
}

test('боты доигрывают раздачи и выигрывают у простого игрока хотя бы иногда', () => {
  const t = new PokerTable({ smallBlind: 10, bigBlind: 20, startStack: 2000, turnSeconds: 30 });
  t.nameTakeover = false;
  t.addPlayer('h1', 'Человек');
  for (let i = 0; i < 3; i++) {
    const p = t.addPlayer(`bot_${i}`, `Бот ${i}`);
    p.bot = newBotStyle();
  }
  let botWins = 0;
  let humanWins = 0;
  let total = 0;
  for (let hand = 0; hand < 300; hand++) {
    for (const p of t.players) {
      if (p.stack === 0) {
        p.stack = 2000; // докупка
      }
    }
    const before = t.players.reduce((s, p) => s + p.stack, 0);
    assert.ok(t.startHand());
    playHand(t);
    const after = t.players.reduce((s, p) => s + p.stack, 0);
    assert.equal(after, before, 'фишки не появляются и не пропадают');
    for (const p of t.players) {
      if (p.wonLastHand > 0) {
        if (p.bot) {
          botWins++;
        } else {
          humanWins++;
        }
      }
    }
    total++;
  }
  assert.equal(total, 300);
  assert.ok(botWins > 30, `боты выиграли ${botWins} раздач`);
  assert.ok(humanWins > 10, `человек выиграл ${humanWins} раздач`);
});

test('решение бота всегда допустимое', () => {
  for (let i = 0; i < 200; i++) {
    const t = new PokerTable({ smallBlind: 5, bigBlind: 10, startStack: 300, turnSeconds: 30 });
    t.addPlayer('a', 'A').bot = newBotStyle();
    t.addPlayer('b', 'B').bot = newBotStyle();
    t.startHand();
    const p = t.playerAtSeat(t.turnSeat);
    const d = botDecide(t, p);
    assert.ok(['fold', 'check', 'call', 'raise', 'allin'].includes(d.action));
    if (d.action === 'raise') {
      assert.ok(d.amount >= t.currentBet + t.minRaise || d.amount === p.bet + p.stack);
    }
  }
});
