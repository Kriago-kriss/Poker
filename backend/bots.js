// Боты за столом. Играют «по-человечески»: оценивают силу руки прикидкой (случайные карты
// соперников), смотрят на шансы банка, но ошибаются, иногда блефуют и иногда платят «на удачу».
// Специально не идеальные: обыграть их можно, но и сами они выигрывают.
import { cardRank, cardSuit, evaluateBest } from './engine.js';

export const BOT_NAMES = ['Бот Вася', 'Бот Петя', 'Бот Люся', 'Бот Гоша', 'Бот Зина', 'Бот Миша', 'Бот Тоша', 'Бот Нюра',
  'Бот Сеня', 'Бот Шурик'];

const RANKS = '23456789TJQKA';
const SUITS = 'shdc';

export function isBotId(id) {
  return typeof id === 'string' && id.startsWith('bot_');
}

// Характер бота: осторожный/смелый, любит ли давить ставками, часто ли блефует.
export function newBotStyle(random = Math.random) {
  return {
    tight: (random() - 0.5) * 0.12, // + осторожнее, - чаще играет
    aggro: 0.35 + random() * 0.4, // как часто вместо колла повышает с сильной рукой
    bluff: 0.04 + random() * 0.08, // как часто блефует
  };
}

function fullDeck() {
  const deck = [];
  for (const r of RANKS) {
    for (const s of SUITS) {
      deck.push(r + s);
    }
  }
  return deck;
}

// Доля выигрыша против `opponents` случайных рук (метод Монте-Карло).
export function estimateEquity(hole, board, opponents, iterations = 220, random = Math.random) {
  const known = new Set([...hole, ...board]);
  const rest = fullDeck().filter((c) => !known.has(c));
  const need = 5 - board.length;
  let score = 0;
  for (let it = 0; it < iterations; it++) {
    // Частичная перетасовка: берём нужное число карт сверху.
    const take = need + opponents * 2;
    for (let i = 0; i < take; i++) {
      const j = i + Math.floor(random() * (rest.length - i));
      const tmp = rest[i];
      rest[i] = rest[j];
      rest[j] = tmp;
    }
    const fullBoard = board.concat(rest.slice(0, need));
    const mine = evaluateBest(hole.concat(fullBoard)).score;
    let best = true;
    let ties = 0;
    for (let o = 0; o < opponents; o++) {
      const start = need + o * 2;
      const theirs = evaluateBest([rest[start], rest[start + 1]].concat(fullBoard)).score;
      if (theirs > mine) {
        best = false;
        break;
      }
      if (theirs === mine) {
        ties++;
      }
    }
    if (best) {
      score += 1 / (ties + 1);
    }
  }
  return score / iterations;
}

// Быстрая оценка стартовой руки (0..1), чтобы бот не играл совсем мусор до флопа.
export function preflopStrength(hole) {
  const a = cardRank(hole[0]);
  const b = cardRank(hole[1]);
  const hi = Math.max(a, b);
  const lo = Math.min(a, b);
  let s;
  if (a === b) {
    s = 0.5 + (hi - 2) * 0.04; // пара: 22 - 0.5, AA - 0.98
  } else {
    s = (hi - 2) * 0.03 + (lo - 2) * 0.018;
    if (cardSuit(hole[0]) === cardSuit(hole[1])) {
      s += 0.06;
    }
    const gap = hi - lo;
    if (gap === 1) {
      s += 0.05;
    } else if (gap === 2) {
      s += 0.025;
    }
    if (hi === 14) {
      s += 0.06;
    }
  }
  return Math.max(0, Math.min(1, s));
}

function roundTo(value, step) {
  return Math.max(step, Math.round(value / step) * step);
}

// Решение бота: { action: 'fold'|'check'|'call'|'raise'|'allin', amount }.
export function botDecide(table, p, random = Math.random) {
  const style = p.bot || newBotStyle(random);
  const opponents = table.players.filter((q) => q !== p && table.isNotFolded(q)).length;
  const toCall = Math.max(0, Math.min(table.currentBet - p.bet, p.stack));
  const pot = table.potTotal();
  const bb = table.handBigBlind || table.bigBlind;
  const preflop = table.board.length === 0;

  let equity = estimateEquity(p.cards, table.board, Math.max(1, opponents), preflop ? 160 : 240, random);
  if (preflop) {
    // До флопа добавляем «чутьё» на руку: пары и масть ценятся чуть выше.
    equity += (preflopStrength(p.cards) - 0.5) * 0.1;
  }
  // Немного удачи и характера: люди тоже оценивают руку на глаз.
  equity += (random() - 0.5) * 0.16 - style.tight;
  // Против нескольких соперников «нормальная» доля меньше.
  const fair = 1 / (opponents + 1);
  const strong = fair + (1 - fair) * 0.45;
  const good = fair + (1 - fair) * 0.15;

  const canRaise = !p.raiseBlocked && p.stack > toCall;
  const minTo = table.currentBet + table.minRaise;
  const raiseTo = (fraction) => {
    // Ставка в долях банка, но не меньше минимального повышения.
    let to = table.currentBet + roundTo(Math.max(table.minRaise, (pot + toCall) * fraction), Math.max(1, Math.floor(bb / 2)));
    to = Math.max(to, minTo);
    const maxTo = p.bet + p.stack;
    if (to >= maxTo * 0.85) {
      return { action: 'allin', amount: maxTo };
    }
    return { action: 'raise', amount: to };
  };

  if (toCall === 0) {
    if (canRaise && equity > strong && random() < 0.55 + style.aggro * 0.5) {
      return raiseTo(0.5 + random() * 0.4);
    }
    if (canRaise && equity > good && random() < style.aggro * 0.5) {
      return raiseTo(0.4 + random() * 0.25);
    }
    // Блеф: чаще на поздних улицах и против одного соперника.
    const bluffChance = style.bluff * (opponents === 1 ? 1.6 : 0.7) * (preflop ? 0.5 : 1);
    if (canRaise && random() < bluffChance) {
      return raiseTo(0.45 + random() * 0.3);
    }
    return { action: 'check', amount: 0 };
  }

  const potOdds = toCall / (pot + toCall);
  const allInCall = toCall >= p.stack;
  // На олл-ин отвечаем осторожнее: проигрыш стоит всего стека.
  const margin = allInCall ? 0.08 : 0.02;

  if (canRaise && equity > strong && random() < style.aggro) {
    return raiseTo(0.6 + random() * 0.5);
  }
  if (equity >= potOdds + margin) {
    return { action: 'call', amount: 0 };
  }
  // Маленькая ставка - иногда платим «посмотреть», как это делают люди.
  if (!allInCall && toCall <= bb * 2 && random() < 0.35) {
    return { action: 'call', amount: 0 };
  }
  if (!allInCall && canRaise && random() < style.bluff * 0.4 && opponents === 1 && !preflop) {
    return raiseTo(0.8 + random() * 0.4);
  }
  return { action: 'fold', amount: 0 };
}

// Ход бота за столом: если решение почему-то не подошло - чек или фолд.
export function botAct(table, random = Math.random) {
  const p = table.playerAtSeat(table.turnSeat);
  if (!p || !p.bot) {
    return false;
  }
  let decision;
  try {
    decision = botDecide(table, p, random);
  } catch (e) {
    decision = { action: 'fold', amount: 0 };
  }
  let error = table.handleAction(p.id, decision.action, decision.amount);
  if (error) {
    error = table.handleAction(p.id, p.bet >= table.currentBet ? 'check' : 'call', 0);
  }
  if (error) {
    table.handleAction(p.id, 'fold', 0);
  }
  return true;
}

// Последний человек ушёл из-за стола посреди раздачи: боты доигрывают её сразу,
// чтобы фишки ушедшего вернулись на его счёт.
export function playOutWithBots(table) {
  for (let i = 0; i < 500 && table.handInProgress(); i++) {
    if (table.stage === 'showdown') {
      table.revealAll();
    } else if (table.runout) {
      table.runoutStep();
    } else {
      const p = table.playerAtSeat(table.turnSeat);
      if (p && p.bot) {
        botAct(table);
      } else {
        table.timeoutTurn();
      }
    }
  }
}

// Сколько «думает» бот перед ходом.
export function botThinkMs(minMs = 600, maxMs = 1600, random = Math.random) {
  return minMs + Math.floor(random() * Math.max(0, maxMs - minMs));
}
