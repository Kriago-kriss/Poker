// Правила безлимитного техасского холдема: колода, комбинации, ставки, банки.
// Это перенос poker_engine/lib/*.dart на JavaScript один в один, плюс сохранение стола в JSON
// (на Vercel стол хранится в базе Redis между запросами).
import { randomInt } from 'node:crypto';

export const MAX_SEATS = 8;

// ------------------------------------------------------------ карты

// Карта - строка из двух символов: ранг и масть, например "Ah" или "Td".
const RANK_CODES = ['', '', '2', '3', '4', '5', '6', '7', '8', '9', 'T', 'J', 'Q', 'K', 'A'];
const RANK_LABELS = ['', '', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'];
const SUIT_CODES = ['s', 'h', 'd', 'c'];
const SUIT_SYMBOLS = ['♠', '♥', '♦', '♣'];

export function cardRank(code) {
  return RANK_CODES.indexOf(code[0]);
}

export function cardSuit(code) {
  return SUIT_CODES.indexOf(code[1]);
}

function cardLabel(code) {
  return RANK_LABELS[cardRank(code)] + SUIT_SYMBOLS[cardSuit(code)];
}

export function newShuffledDeck() {
  const deck = [];
  for (let suit = 0; suit < 4; suit++) {
    for (let rank = 2; rank <= 14; rank++) {
      deck.push(RANK_CODES[rank] + SUIT_CODES[suit]);
    }
  }
  // Перемешивание Фишера-Йетса с криптостойким случайным числом.
  for (let i = deck.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    const tmp = deck[i];
    deck[i] = deck[j];
    deck[j] = tmp;
  }
  return deck;
}

// ------------------------------------------------------------ комбинации

const RANK_NAME_SINGLE = ['', '', 'двойка', 'тройка', 'четвёрка', 'пятёрка', 'шестёрка', 'семёрка',
  'восьмёрка', 'девятка', 'десятка', 'валет', 'дама', 'король', 'туз'];
const RANK_NAME_OF = ['', '', 'двойки', 'тройки', 'четвёрки', 'пятёрки', 'шестёрки', 'семёрки',
  'восьмёрки', 'девятки', 'десятки', 'валета', 'дамы', 'короля', 'туза'];
const RANK_NAME_PLURAL = ['', '', 'двойки', 'тройки', 'четвёрки', 'пятёрки', 'шестёрки', 'семёрки',
  'восьмёрки', 'девятки', 'десятки', 'вальты', 'дамы', 'короли', 'тузы'];
const RANK_NAME_PLURAL_OF = ['', '', 'двоек', 'троек', 'четвёрок', 'пятёрок', 'шестёрок', 'семёрок',
  'восьмёрок', 'девяток', 'десяток', 'вальтов', 'дам', 'королей', 'тузов'];

// Лучшая комбинация из 5 карт среди 5-7 карт: { score, name }. Больше score - сильнее.
export function evaluateBest(cards) {
  let best = { score: -1, name: '' };
  const n = cards.length;
  for (let a = 0; a < n; a++) {
    for (let b = a + 1; b < n; b++) {
      for (let c = b + 1; c < n; c++) {
        for (let d = c + 1; d < n; d++) {
          for (let e = d + 1; e < n; e++) {
            const value = evaluateFive([cards[a], cards[b], cards[c], cards[d], cards[e]]);
            if (value.score > best.score) {
              best = value;
            }
          }
        }
      }
    }
  }
  return best;
}

// Категории: 0 старшая карта, 1 пара, 2 две пары, 3 тройка, 4 стрит,
// 5 флеш, 6 фулл-хаус, 7 каре, 8 стрит-флеш.
export function evaluateFive(five) {
  const ranks = five.map(cardRank);
  ranks.sort((x, y) => y - x);

  let isFlush = true;
  for (const card of five) {
    if (cardSuit(card) !== cardSuit(five[0])) {
      isFlush = false;
    }
  }

  const allDifferent = new Set(ranks).size === 5;
  let isStraight = false;
  let straightHigh = 0;
  if (allDifferent && ranks[0] - ranks[4] === 4) {
    isStraight = true;
    straightHigh = ranks[0];
  }
  if (allDifferent && ranks[0] === 14 && ranks[1] === 5 && ranks[2] === 4 && ranks[3] === 3 && ranks[4] === 2) {
    isStraight = true;
    straightHigh = 5;
  }

  const counts = new Map();
  for (const rank of ranks) {
    counts.set(rank, (counts.get(rank) || 0) + 1);
  }
  const groups = Array.from(counts.keys());
  groups.sort((x, y) => {
    const byCount = counts.get(y) - counts.get(x);
    if (byCount !== 0) {
      return byCount;
    }
    return y - x;
  });

  let category;
  let kickers;
  let name;
  if (isStraight && isFlush) {
    category = 8;
    kickers = [straightHigh];
    name = straightHigh === 14 ? 'Роял-флеш' : `Стрит-флеш до ${RANK_NAME_OF[straightHigh]}`;
  } else if (counts.get(groups[0]) === 4) {
    category = 7;
    kickers = [groups[0], groups[1]];
    name = `Каре ${RANK_NAME_PLURAL_OF[groups[0]]}`;
  } else if (counts.get(groups[0]) === 3 && counts.get(groups[1]) === 2) {
    category = 6;
    kickers = [groups[0], groups[1]];
    name = `Фулл-хаус: ${RANK_NAME_PLURAL[groups[0]]} и ${RANK_NAME_PLURAL[groups[1]]}`;
  } else if (isFlush) {
    category = 5;
    kickers = ranks;
    name = `Флеш до ${RANK_NAME_OF[ranks[0]]}`;
  } else if (isStraight) {
    category = 4;
    kickers = [straightHigh];
    name = `Стрит до ${RANK_NAME_OF[straightHigh]}`;
  } else if (counts.get(groups[0]) === 3) {
    category = 3;
    kickers = [groups[0], groups[1], groups[2]];
    name = `Тройка ${RANK_NAME_PLURAL_OF[groups[0]]}`;
  } else if (counts.get(groups[0]) === 2 && counts.get(groups[1]) === 2) {
    category = 2;
    kickers = [groups[0], groups[1], groups[2]];
    name = `Две пары: ${RANK_NAME_PLURAL[groups[0]]} и ${RANK_NAME_PLURAL[groups[1]]}`;
  } else if (counts.get(groups[0]) === 2) {
    category = 1;
    kickers = [groups[0], groups[1], groups[2], groups[3]];
    name = `Пара ${RANK_NAME_PLURAL_OF[groups[0]]}`;
  } else {
    category = 0;
    kickers = ranks;
    name = `Старшая карта: ${RANK_NAME_SINGLE[ranks[0]]}`;
  }

  let score = category;
  for (let i = 0; i < 5; i++) {
    score = score * 16 + (i < kickers.length ? kickers[i] : 0);
  }

  // Карты, из которых состоит сама комбинация (их подсвечиваем на столе).
  let core;
  if (category === 8 || category === 6 || category === 5 || category === 4) {
    core = five.slice();
  } else if (category === 7 || category === 3 || category === 1) {
    core = five.filter((card) => cardRank(card) === groups[0]);
  } else if (category === 2) {
    core = five.filter((card) => cardRank(card) === groups[0] || cardRank(card) === groups[1]);
  } else {
    core = five.filter((card) => cardRank(card) === ranks[0]).slice(0, 1);
  }
  return { score, name, category, cards: five.slice(), core };
}

// ------------------------------------------------------------ игрок и стол

const PLAYER_FIELDS = ['id', 'name', 'seat', 'stack', 'connected', 'sittingOut', 'leaving', 'rebuys',
  'timeouts', 'avatar', 'inHand', 'folded', 'allIn', 'bet', 'totalBet', 'acted', 'raiseBlocked',
  'cards', 'lastAction', 'showCards', 'handName', 'handScore', 'wonLastHand', 'handStack', 'revealed',
  'bestCards', 'coreCards', 'frame', 'level', 'title', 'titleColor', 'bot', 'handCategory', 'skin'];

export function newPlayer(id, name, seat, stack) {
  return {
    id,
    name,
    seat,
    stack,
    connected: true, // есть связь с телефоном игрока
    sittingOut: false, // нажал «Отойти»
    leaving: false, // вышел, уберём после раздачи
    rebuys: 0,
    timeouts: 0, // сколько раз подряд не успел походить
    avatar: '',
    inHand: false,
    folded: false,
    allIn: false,
    bet: 0, // ставка в текущем круге
    totalBet: 0, // всего вложено в банк за раздачу
    acted: false,
    raiseBlocked: false, // после неполного олл-ина можно только колл или фолд
    cards: [],
    lastAction: '',
    showCards: false,
    handName: '',
    handScore: -1,
    wonLastHand: 0,
    handStack: 0, // фишки в начале раздачи (для статистики)
    revealed: false, // открыл карты при вскрытии
    bestCards: [], // лучшие 5 карт
    coreCards: [], // карты самой комбинации
    frame: '', // рамка аватарки
    level: 0, // уровень звания
    title: '', // приписка под именем
    titleColor: '', // цвет приписки
    skin: 'classic', // колода игрока (как выглядят карты)
    bot: null, // у бота - его характер { tight, aggro, bluff }
    handCategory: -1, // 0..8 - старшая карта .. стрит-флеш
  };
}

const TABLE_FIELDS = ['smallBlind', 'bigBlind', 'startStack', 'turnSeconds', 'stage', 'gameStarted',
  'paused', 'showdown', 'runout', 'deck', 'board', 'handNumber', 'handSmallBlind', 'handBigBlind',
  'dealerSeat', 'smallBlindSeat', 'bigBlindSeat', 'turnSeat', 'turnCounter', 'currentBet', 'minRaise',
  'log', 'lastResults', 'nameTakeover', 'skin', 'skinChosen'];

export class PokerTable {
  constructor({ smallBlind, bigBlind, startStack, turnSeconds }) {
    this.smallBlind = smallBlind;
    this.bigBlind = bigBlind;
    this.startStack = startStack;
    this.turnSeconds = turnSeconds; // 0 - без ограничения
    this.players = [];
    // waiting, preflop, flop, turn, river, handover
    this.stage = 'waiting';
    this.gameStarted = false;
    this.paused = false;
    this.showdown = false;
    this.runout = false; // все в олл-ине, карты стола открываются сами
    this.deck = [];
    this.board = [];
    this.handNumber = 0;
    this.handSmallBlind = 0;
    this.handBigBlind = 0;
    this.dealerSeat = -1;
    this.smallBlindSeat = -1;
    this.bigBlindSeat = -1;
    this.turnSeat = -1;
    this.turnCounter = 0;
    this.currentBet = 0;
    this.minRaise = 0;
    this.log = [];
    this.lastResults = [];
    this.nameTakeover = true;
    this.skin = 'classic'; // колода, которой играют за столом
    this.skinChosen = false;
  }

  toJSON() {
    const data = {};
    for (const key of TABLE_FIELDS) {
      data[key] = this[key];
    }
    data.players = this.players.map((p) => {
      const copy = {};
      for (const key of PLAYER_FIELDS) {
        copy[key] = p[key];
      }
      return copy;
    });
    return data;
  }

  static fromJSON(data) {
    const table = new PokerTable(data);
    for (const key of TABLE_FIELDS) {
      if (data[key] !== undefined) {
        table[key] = data[key];
      }
    }
    table.players = (data.players || []).map((p) => Object.assign(newPlayer(p.id, p.name, p.seat, p.stack), p));
    return table;
  }

  // ---------------------------------------------------------- помощники

  isBetting() {
    return this.stage === 'preflop' || this.stage === 'flop' || this.stage === 'turn' || this.stage === 'river';
  }

  // Раздача идёт: торговля или вскрытие карт.
  handInProgress() {
    return this.isBetting() || this.stage === 'showdown';
  }

  playerById(id) {
    return this.players.find((p) => p.id === id) || null;
  }

  playerAtSeat(seat) {
    return this.players.find((p) => p.seat === seat) || null;
  }

  eligibleForHand(p) {
    return p.stack > 0 && !p.sittingOut && p.connected && !p.leaving;
  }

  canAct(p) {
    return p.inHand && !p.folded && !p.allIn;
  }

  isNotFolded(p) {
    return p.inHand && !p.folded;
  }

  // Следующее место по часовой стрелке, где сидит подходящий игрок. -1 если нет.
  nextSeat(fromSeat, test) {
    for (let i = 1; i <= MAX_SEATS; i++) {
      const seat = (fromSeat + i) % MAX_SEATS;
      const p = this.playerAtSeat(seat);
      if (p !== null && test(p)) {
        return seat;
      }
    }
    return -1;
  }

  addLog(text) {
    this.log.push(text);
    if (this.log.length > 60) {
      this.log.shift();
    }
  }

  putChips(p, amount) {
    if (amount > p.stack) {
      amount = p.stack;
    }
    p.stack -= amount;
    p.bet += amount;
    p.totalBet += amount;
    if (p.stack === 0) {
      p.allIn = true;
    }
  }

  potTotal() {
    let sum = 0;
    for (const p of this.players) {
      sum += p.totalBet;
    }
    return sum;
  }

  betsOnTable() {
    let sum = 0;
    for (const p of this.players) {
      sum += p.bet;
    }
    return sum;
  }

  // ---------------------------------------------------------- игроки

  addPlayer(id, name, stack = this.startStack) {
    const existing = this.playerById(id);
    if (existing !== null) {
      existing.name = name;
      existing.connected = true;
      existing.leaving = false;
      return existing;
    }
    for (const p of this.players) {
      if (this.nameTakeover && p.name === name && !p.connected) {
        p.id = id;
        p.connected = true;
        p.leaving = false;
        this.addLog(`${name} вернулся`);
        return p;
      }
    }
    for (let seat = 0; seat < MAX_SEATS; seat++) {
      if (this.playerAtSeat(seat) === null) {
        const p = newPlayer(id, name, seat, stack);
        this.players.push(p);
        this.addLog(`${name} садится за стол`);
        return p;
      }
    }
    return null;
  }

  removePlayer(id) {
    const p = this.playerById(id);
    if (p === null) {
      return;
    }
    this.addLog(`${p.name} выходит из-за стола`);
    if (this.stage === 'showdown' && p.inHand) {
      // Вскрытие: карты ушедшего открываются сами, он ещё может выиграть банк.
      p.leaving = true;
      if (this.isNotFolded(p) && !p.revealed) {
        this.reveal(p.id);
      }
    } else if (this.isBetting() && p.inHand) {
      // Фишки игрока остаются в банке, поэтому убираем его только после раздачи.
      p.leaving = true;
      if (!p.folded) {
        const wasHisTurn = p.seat === this.turnSeat;
        p.folded = true;
        p.lastAction = 'Вышел';
        this.afterAction(wasHisTurn);
      }
    } else {
      this.players = this.players.filter((x) => x !== p);
    }
  }

  setConnected(id, connected) {
    const p = this.playerById(id);
    if (p !== null) {
      p.connected = connected;
    }
  }

  setSittingOut(id, value) {
    const p = this.playerById(id);
    if (p === null) {
      return;
    }
    p.sittingOut = value;
    p.timeouts = 0;
    this.addLog(value ? `${p.name} отошёл` : `${p.name} вернулся в игру`);
  }

  // Можно ли сейчас докупить фишки (без самой покупки).
  rebuyError(id) {
    const p = this.playerById(id);
    if (p === null) {
      return 'Вы не за столом';
    }
    if (p.stack > 0) {
      return 'У вас ещё есть фишки';
    }
    if (this.handInProgress() && p.inHand) {
      return 'Дождитесь конца раздачи';
    }
    return null;
  }

  rebuy(id, amount = this.startStack) {
    const error = this.rebuyError(id);
    if (error) {
      return error;
    }
    const p = this.playerById(id);
    p.stack = amount;
    p.rebuys += 1;
    this.addLog(`${p.name} докупает ${amount} фишек`);
    return null;
  }

  updateSettings(newSmallBlind, newBigBlind, newStartStack, newTurnSeconds) {
    if (newSmallBlind <= 0 || newBigBlind < newSmallBlind) {
      return 'Большой блайнд должен быть не меньше малого';
    }
    if (newStartStack < newBigBlind) {
      return 'Стартовый стек слишком маленький';
    }
    this.smallBlind = newSmallBlind;
    this.bigBlind = newBigBlind;
    this.startStack = newStartStack;
    this.turnSeconds = newTurnSeconds;
    this.addLog(`Блайнды: ${this.smallBlind}/${this.bigBlind} (со следующей раздачи)`);
    return null;
  }

  // ---------------------------------------------------------- раздача

  canStartHand() {
    let count = 0;
    for (const p of this.players) {
      if (this.eligibleForHand(p)) {
        count++;
      }
    }
    return count >= 2;
  }

  startHand() {
    if (!this.canStartHand()) {
      return false;
    }
    this.players = this.players.filter((p) => !p.leaving);

    this.handNumber++;
    this.stage = 'preflop';
    this.showdown = false;
    this.runout = false;
    this.board = [];
    this.deck = newShuffledDeck();
    this.handSmallBlind = this.smallBlind;
    this.handBigBlind = this.bigBlind;
    this.lastResults = [];

    let count = 0;
    for (const p of this.players) {
      p.inHand = this.eligibleForHand(p);
      p.folded = false;
      p.allIn = false;
      p.bet = 0;
      p.totalBet = 0;
      p.acted = false;
      p.raiseBlocked = false;
      p.cards = [];
      p.lastAction = '';
      p.showCards = false;
      p.handName = '';
      p.handScore = -1;
      p.handCategory = -1;
      p.wonLastHand = 0;
      p.handStack = p.stack;
      p.revealed = false;
      p.bestCards = [];
      p.coreCards = [];
      if (p.inHand) {
        count++;
      }
    }

    // Первая раздача: колода стола - случайная из колод игроков.
    if (!this.skinChosen) {
      const skins = this.players.filter((p) => p.inHand && !p.bot).map((p) => p.skin || 'classic');
      this.skin = skins.length ? skins[Math.floor(Math.random() * skins.length)] : 'classic';
      this.skinChosen = true;
    }

    const inHand = (p) => p.inHand;
    this.dealerSeat = this.nextSeat(this.dealerSeat, inHand);
    if (count === 2) {
      this.smallBlindSeat = this.dealerSeat;
      this.bigBlindSeat = this.nextSeat(this.dealerSeat, inHand);
    } else {
      this.smallBlindSeat = this.nextSeat(this.dealerSeat, inHand);
      this.bigBlindSeat = this.nextSeat(this.smallBlindSeat, inHand);
    }

    this.addLog(`— Раздача №${this.handNumber} —`);

    const sb = this.playerAtSeat(this.smallBlindSeat);
    this.putChips(sb, this.handSmallBlind);
    sb.lastAction = `МБ ${sb.bet}`;
    const bb = this.playerAtSeat(this.bigBlindSeat);
    this.putChips(bb, this.handBigBlind);
    bb.lastAction = `ББ ${bb.bet}`;
    this.currentBet = this.handBigBlind;
    this.minRaise = this.handBigBlind;

    for (let round = 0; round < 2; round++) {
      let seat = this.smallBlindSeat;
      for (let i = 0; i < count; i++) {
        const p = this.playerAtSeat(seat);
        p.cards.push(this.deck.pop());
        seat = this.nextSeat(seat, inHand);
      }
    }

    this.turnSeat = this.nextSeat(this.bigBlindSeat, (p) => this.canAct(p));
    this.turnCounter++;
    if (this.turnSeat === -1 || this.bettingRoundComplete()) {
      this.nextStreet();
    }
    return true;
  }

  // Ход игрока. Возвращает текст ошибки или null.
  // amount для raise - до какой суммы повысить ставку в этом круге.
  handleAction(playerId, action, amount) {
    if (!this.isBetting() || this.runout) {
      return 'Сейчас нельзя ходить';
    }
    const p = this.playerById(playerId);
    if (p === null) {
      return 'Вы не за столом';
    }
    if (p.seat !== this.turnSeat) {
      return 'Сейчас не ваш ход';
    }
    p.timeouts = 0;
    if (typeof amount !== 'number' || !Number.isFinite(amount)) {
      amount = 0;
    }
    amount = Math.floor(amount);

    if (action === 'fold') {
      p.folded = true;
      p.acted = true;
      p.lastAction = 'Фолд';
      this.addLog(`${p.name}: фолд`);
    } else if (action === 'check') {
      if (p.bet < this.currentBet) {
        return 'Чек нельзя — нужно уравнять ставку';
      }
      p.acted = true;
      p.lastAction = 'Чек';
      this.addLog(`${p.name}: чек`);
    } else if (action === 'call') {
      const toCall = this.currentBet - p.bet;
      if (toCall <= 0) {
        return this.handleAction(playerId, 'check', 0);
      }
      this.putChips(p, toCall);
      p.acted = true;
      if (p.allIn) {
        p.lastAction = `Олл-ин ${p.bet}`;
        this.addLog(`${p.name}: олл-ин ${p.bet}`);
      } else {
        p.lastAction = `Колл ${p.bet}`;
        this.addLog(`${p.name}: колл ${p.bet}`);
      }
    } else if (action === 'raise' || action === 'allin') {
      const maxTo = p.bet + p.stack;
      if (action === 'allin') {
        amount = maxTo;
      }
      if (maxTo <= this.currentBet) {
        return this.handleAction(playerId, 'call', 0);
      }
      if (p.raiseBlocked) {
        if (action === 'allin') {
          return this.handleAction(playerId, 'call', 0);
        }
        return 'Повышать нельзя — только колл или фолд';
      }
      const minTo = this.currentBet + this.minRaise;
      if (amount > maxTo) {
        amount = maxTo;
      }
      if (amount < minTo && amount < maxTo) {
        return `Минимальное повышение — до ${minTo}`;
      }
      const raiseSize = amount - this.currentBet;
      const isFirstBet = this.currentBet === 0;
      this.putChips(p, amount - p.bet);
      if (raiseSize >= this.minRaise) {
        this.minRaise = raiseSize;
        for (const other of this.players) {
          if (other !== p && this.canAct(other)) {
            other.acted = false;
            other.raiseBlocked = false;
          }
        }
      } else {
        for (const other of this.players) {
          if (other !== p && this.canAct(other) && other.acted) {
            other.acted = false;
            other.raiseBlocked = true;
          }
        }
      }
      this.currentBet = amount;
      p.acted = true;
      p.raiseBlocked = false;
      if (p.allIn) {
        p.lastAction = `Олл-ин ${p.bet}`;
        this.addLog(`${p.name}: олл-ин ${p.bet}`);
      } else if (isFirstBet) {
        p.lastAction = `Ставка ${p.bet}`;
        this.addLog(`${p.name}: ставка ${p.bet}`);
      } else {
        p.lastAction = `Рейз до ${p.bet}`;
        this.addLog(`${p.name}: рейз до ${p.bet}`);
      }
    } else {
      return 'Неизвестное действие';
    }

    this.afterAction(true);
    return null;
  }

  // Игрок не успел походить: чек, если можно, иначе фолд.
  timeoutTurn() {
    if (!this.isBetting() || this.turnSeat === -1) {
      return;
    }
    const p = this.playerAtSeat(this.turnSeat);
    const timeouts = p.timeouts + 1;
    if (p.bet >= this.currentBet) {
      this.handleAction(p.id, 'check', 0);
    } else {
      this.handleAction(p.id, 'fold', 0);
    }
    p.timeouts = timeouts;
    if (p.timeouts >= 2 && !p.sittingOut) {
      p.sittingOut = true;
      this.addLog(`${p.name} не отвечает и пропускает раздачи`);
    }
  }

  bettingRoundComplete() {
    const active = this.players.filter((p) => this.canAct(p));
    if (active.length === 0) {
      return true;
    }
    if (active.length === 1) {
      return active[0].bet >= this.currentBet;
    }
    for (const p of active) {
      if (!p.acted || p.bet !== this.currentBet) {
        return false;
      }
    }
    return true;
  }

  needsToAct(p) {
    return this.canAct(p) && (!p.acted || p.bet < this.currentBet);
  }

  afterAction(moveTurn) {
    const notFolded = this.players.filter((p) => this.isNotFolded(p)).length;
    if (notFolded === 1) {
      this.finishHand(false);
      return;
    }
    if (this.bettingRoundComplete()) {
      this.nextStreet();
      return;
    }
    if (moveTurn) {
      this.turnSeat = this.nextSeat(this.turnSeat, (p) => this.needsToAct(p));
      this.turnCounter++;
    }
  }

  nextStreet() {
    for (const p of this.players) {
      p.bet = 0;
      p.acted = false;
      p.raiseBlocked = false;
      if (this.canAct(p)) {
        p.lastAction = '';
      }
    }
    this.currentBet = 0;
    this.minRaise = this.handBigBlind;

    if (this.stage === 'preflop') {
      this.stage = 'flop';
      this.deck.pop();
      this.board.push(this.deck.pop());
      this.board.push(this.deck.pop());
      this.board.push(this.deck.pop());
      this.addLog(`Флоп: ${this.boardText()}`);
    } else if (this.stage === 'flop') {
      this.stage = 'turn';
      this.deck.pop();
      this.board.push(this.deck.pop());
      this.addLog(`Тёрн: ${this.boardText()}`);
    } else if (this.stage === 'turn') {
      this.stage = 'river';
      this.deck.pop();
      this.board.push(this.deck.pop());
      this.addLog(`Ривер: ${this.boardText()}`);
    } else {
      this.finishHand(true);
      return;
    }

    const activeCount = this.players.filter((p) => this.canAct(p)).length;
    if (activeCount <= 1) {
      // Все (или все кроме одного) в олл-ине: карты стола открываются сами,
      // а карты игроков - при вскрытии.
      this.runout = true;
      this.turnSeat = -1;
    } else {
      this.turnSeat = this.nextSeat(this.dealerSeat, (p) => this.canAct(p));
    }
    this.turnCounter++;
  }

  runoutStep() {
    if (this.runout && this.isBetting()) {
      this.nextStreet();
    }
  }

  boardText() {
    return this.board.map(cardLabel).join(' ');
  }

  // Конец раздачи. Если дошли до вскрытия - сначала каждый сам открывает карты
  // (кнопкой или автоматически через 20 секунд), и только потом делим банк.
  finishHand(withShowdown) {
    this.runout = false;
    this.turnSeat = -1;
    this.turnCounter++;
    if (!withShowdown) {
      this.settle(false);
      return;
    }
    this.stage = 'showdown';
    this.showdown = true;
    for (const p of this.players) {
      p.bet = 0;
      if (this.isNotFolded(p)) {
        const value = evaluateBest(p.cards.concat(this.board));
        p.handScore = value.score;
        p.handName = value.name;
        p.handCategory = value.category;
        p.bestCards = value.cards;
        p.coreCards = value.core;
        p.revealed = false;
      }
    }
    this.addLog('Вскрытие карт');
  }

  // Игрок открывает карты при вскрытии.
  reveal(id) {
    const p = this.playerById(id);
    if (this.stage !== 'showdown' || p === null || !this.isNotFolded(p)) {
      return 'Сейчас нечего открывать';
    }
    if (p.revealed) {
      return null;
    }
    p.revealed = true;
    p.showCards = true;
    this.addLog(`${p.name} открывает карты: ${p.handName}`);
    if (this.players.every((q) => !this.isNotFolded(q) || q.revealed)) {
      this.settle(true);
    }
    return null;
  }

  // Время на вскрытие вышло - открываем всех, кто ещё не открыл.
  revealAll() {
    if (this.stage !== 'showdown') {
      return;
    }
    for (const p of this.players) {
      if (this.isNotFolded(p) && !p.revealed) {
        p.revealed = true;
        p.showCards = true;
        this.addLog(`${p.name}: карты открылись сами — ${p.handName}`);
      }
    }
    this.settle(true);
  }

  // Делим банк (основной и побочные) между победителями.
  settle(withShowdown) {
    this.stage = 'handover';
    this.showdown = withShowdown;

    // Уровни вложений: каждый уровень - отдельный банк (основной и побочные).
    const levels = [];
    for (const p of this.players) {
      if (p.totalBet > 0 && !levels.includes(p.totalBet)) {
        levels.push(p.totalBet);
      }
    }
    levels.sort((a, b) => a - b);

    let previous = 0;
    for (const level of levels) {
      let amount = 0;
      let contributors = 0;
      for (const p of this.players) {
        amount += Math.min(p.totalBet, level) - Math.min(p.totalBet, previous);
        if (p.totalBet > previous) {
          contributors++;
        }
      }
      let eligible = this.players.filter((p) => this.isNotFolded(p) && p.totalBet >= level);
      if (eligible.length === 0) {
        eligible = this.players.filter((p) => this.isNotFolded(p));
      }
      previous = level;
      if (amount === 0 || eligible.length === 0) {
        continue;
      }

      let winners = [];
      if (withShowdown && eligible.length > 1) {
        let best = -1;
        for (const p of eligible) {
          if (p.handScore > best) {
            best = p.handScore;
          }
        }
        winners = eligible.filter((p) => p.handScore === best);
      } else {
        winners = eligible.slice();
      }

      winners.sort((a, b) => {
        const da = (a.seat - this.dealerSeat - 1 + MAX_SEATS) % MAX_SEATS;
        const db = (b.seat - this.dealerSeat - 1 + MAX_SEATS) % MAX_SEATS;
        return da - db;
      });
      const share = Math.floor(amount / winners.length);
      const rest = amount % winners.length;
      for (let i = 0; i < winners.length; i++) {
        const win = share + (i < rest ? 1 : 0);
        winners[i].stack += win;
        if (contributors > 1) {
          winners[i].wonLastHand += win;
        }
      }
    }

    for (const p of this.players) {
      p.bet = 0;
    }

    // Дальше играем колодой победителя; при ничьей колода остаётся прежней.
    const winnersOfHand = this.players.filter((p) => p.wonLastHand > 0);
    if (winnersOfHand.length === 1) {
      this.skin = winnersOfHand[0].skin || 'classic';
    }

    this.lastResults = [];
    for (const p of this.players) {
      if (p.wonLastHand > 0) {
        let line = `${p.name} забирает ${p.wonLastHand}`;
        if (withShowdown && p.handName !== '') {
          line = `${line} — ${p.handName}`;
        }
        this.lastResults.push(line);
        this.addLog(line);
      }
    }
    for (const p of this.players) {
      if (p.inHand && p.stack === 0 && !p.leaving) {
        this.addLog(`${p.name} остался без фишек`);
      }
    }
  }

  // ---------------------------------------------------------- состояние для телефона

  stateFor(viewerId, isHost, tableName, turnMsLeft) {
    const me = this.playerById(viewerId);
    const playerList = [];
    const showdownOrAfter = this.stage === 'showdown' || this.stage === 'handover';
    for (const p of this.players) {
      // Ушедших не показываем, но если они участвуют во вскрытии - пусть видно их карты.
      if (p.leaving && !(p.inHand && showdownOrAfter)) {
        continue;
      }
      const cardCodes = p.id === viewerId || p.showCards ? p.cards.slice() : [];
      playerList.push({
        id: p.id,
        name: p.name,
        seat: p.seat,
        stack: p.stack,
        bet: p.bet,
        inHand: p.inHand,
        folded: p.folded,
        allIn: p.allIn,
        connected: p.connected,
        sittingOut: p.sittingOut,
        lastAction: p.lastAction,
        rebuys: p.rebuys,
        won: p.wonLastHand,
        handName: p.showCards ? p.handName : '',
        avatar: p.avatar,
        frame: p.frame,
        level: p.level,
        title: p.title || '',
        titleColor: p.titleColor || '',
        bot: p.bot !== null && p.bot !== undefined,
        hasCards: p.inHand && !p.folded && p.cards.length > 0,
        cards: cardCodes,
        revealed: p.revealed,
        // Ждём, пока игрок откроет карты.
        mustReveal: this.stage === 'showdown' && this.isNotFolded(p) && !p.revealed,
        bestCards: p.showCards ? p.bestCards : [],
        coreCards: p.showCards ? p.coreCards : [],
      });
    }

    let actions = null;
    if (me !== null && this.isBetting() && !this.runout && this.turnSeat === me.seat) {
      const maxTo = me.bet + me.stack;
      let minTo = this.currentBet + this.minRaise;
      if (minTo > maxTo) {
        minTo = maxTo;
      }
      let toCall = this.currentBet - me.bet;
      if (toCall > me.stack) {
        toCall = me.stack;
      }
      actions = {
        canCheck: me.bet >= this.currentBet,
        callAmount: toCall,
        canRaise: !me.raiseBlocked && maxTo > this.currentBet,
        minRaiseTo: minTo,
        maxRaiseTo: maxTo,
        myBet: me.bet,
        isFirstBet: this.currentBet === 0,
      };
    }

    const total = this.potTotal();
    return {
      type: 'state',
      you: viewerId,
      isHost,
      tableName,
      stage: this.stage,
      handNumber: this.handNumber,
      gameStarted: this.gameStarted,
      paused: this.paused,
      showdown: this.showdown,
      runout: this.runout,
      board: this.board.slice(),
      skin: this.skin || 'classic',
      pot: total - this.betsOnTable(),
      potTotal: total,
      currentBet: this.currentBet,
      dealerSeat: this.dealerSeat,
      smallBlindSeat: this.smallBlindSeat,
      bigBlindSeat: this.bigBlindSeat,
      turnSeat: this.turnSeat,
      turnMsLeft,
      turnSeconds: this.turnSeconds,
      smallBlind: this.smallBlind,
      bigBlind: this.bigBlind,
      startStack: this.startStack,
      players: playerList,
      actions,
      results: this.lastResults,
      log: this.log,
    };
  }
}
