// Игровой сервер: игроки подключаются по WebSocket, столы живут в общей базе (store.js).
// Это перенос server/lib/room.dart и game_server.dart под Vercel:
// - копий сервера может быть несколько, поэтому каждое изменение стола записывается
//   в базу с проверкой версии и рассылается всем копиям;
// - таймеры (время на ход, пауза перед раздачей) хранятся в самом столе как время срабатывания,
//   их выполняет любая копия, у которой есть игроки этого стола.
import { randomBytes, randomInt } from 'node:crypto';
import { Accounts, AVATAR_COUNT, deckOf, frameOf, levelInfo, publicAccount, tableAvatar, titleOf } from './accounts.js';
import { BOT_NAMES, botAct, botThinkMs, newBotStyle, playOutWithBots } from './bots.js';
import { MAX_SEATS, PokerTable } from './engine.js';
import { callTelegram, checkInitData, fieldsWithoutCheck, userFromFields } from './telegram.js';

// Символы кода стола: без похожих друг на друга (нет O/0, I/1).
export const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export const DEFAULT_PAUSES = {
  afterShowdown: 7000,
  afterFold: 3500,
  beforeFirstHand: 2000,
  runout: 1800,
  reveal: 20000, // столько ждём, пока игроки сами откроют карты
  botThinkMin: 600, // бот «думает» над ходом от и до
  botThinkMax: 1600,
  rebuy: 10000, // столько есть у проигравшего все фишки, чтобы докупить; потом он зритель
};

export const EMOTE_COUNT = 8; // смайлики
const EMOTE_MIN_GAP_MS = 1200; // не чаще одного смайлика за 1,2 секунды
const EMOTE_SHOW_MS = 4000;

const KICK_BLOCK_MS = 10 * 60 * 1000; // убранный игрок не может вернуться 10 минут
export const MAX_WATCHERS = 3; // зрителей у стола
const HEARTBEAT_MS = 10 * 1000; // как часто отмечаемся в базе
const STALE_MS = 35 * 1000; // игрок без отметок столько времени - не в сети
const PING_MS = 15 * 1000; // проверка, что телефон на связи

// ------------------------------------------------------------ стол в базе

export function parseRoom(text) {
  const doc = JSON.parse(text);
  doc.table = PokerTable.fromJSON(doc.table);
  doc.watchers = doc.watchers || {}; // зрители: id -> { name, conn, at }
  doc.pending = doc.pending || []; // заменили бота посреди раздачи - сядут со следующей
  doc.rebuyUntil = doc.rebuyUntil || {}; // id -> до какого времени можно докупить фишки
  return doc;
}

// Игрок без фишек и не в раздаче: ему пора докупать.
function needsRebuy(t, p) {
  return !p.bot && !p.leaving && p.stack <= 0 && !(t.handInProgress() && p.inHand);
}

// Время на докупку истекло (или игрок сам решил смотреть): он встаёт из-за стола и смотрит игру.
// Без связи со столом - просто выходит. Фишек у него нет, поэтому на счёт ничего не вернётся.
export function bustToWatcher(doc, userId, now, byChoice = false) {
  const t = doc.table;
  delete doc.rebuyUntil[userId];
  const p = t.playerById(userId);
  if (!p || !needsRebuy(t, p)) {
    return false;
  }
  t.players = t.players.filter((x) => x !== p);
  const conn = doc.live[userId];
  delete doc.live[userId];
  if (conn) {
    // Проигравший смотрит игру, даже если зрителей уже трое: он только что сидел за столом.
    doc.watchers[userId] = { name: p.name, conn, at: now, busted: true };
    t.addLog(byChoice ? `${p.name} встаёт из-за стола и смотрит игру` : `${p.name} не докупил фишки и теперь смотрит игру`);
  } else {
    t.addLog(`${p.name} не докупил фишки и выходит из-за стола`);
  }
  if (doc.hostId === userId) {
    passHost(doc);
  }
  return true;
}

// Время на ход и паузы. Записываем в стол время, когда что-то должно произойти.
export function scheduleTimers(doc, now, pauses) {
  const t = doc.table;
  // Ждущие места садятся, как только раздачи нет (и следующая сама не начнётся).
  if (doc.pending.length > 0 && (t.stage === 'waiting' || (t.stage === 'handover' && !readyForNextHand(t, doc)))) {
    seatPending(doc);
  }
  // Кончились фишки - включаем время на докупку (10 секунд), докупил - выключаем.
  const rebuyUntil = {};
  for (const p of t.players) {
    if (needsRebuy(t, p)) {
      rebuyUntil[p.id] = doc.rebuyUntil[p.id] || now + (pauses.rebuy ?? DEFAULT_PAUSES.rebuy);
    }
  }
  doc.rebuyUntil = rebuyUntil;
  // Раздачу придерживали, пока игрок решал. Все решили - начинаем почти сразу.
  if (doc.nextHandWaiting && Object.keys(rebuyUntil).length === 0) {
    doc.nextHandWaiting = false;
    if (doc.nextHandAt) {
      doc.nextHandAt = Math.min(doc.nextHandAt, now + 800);
    }
  }
  if (t.isBetting() && !t.runout && t.turnSeat >= 0) {
    const p = t.playerAtSeat(t.turnSeat);
    let seconds = t.turnSeconds;
    if (!p.connected && (seconds === 0 || seconds > 20)) {
      seconds = 20; // ждём переподключения, но не вечно
    }
    if (p.sittingOut) {
      seconds = 2;
    }
    const key = `${t.handNumber}:${t.turnCounter}:${p.connected}:${p.sittingOut}`;
    if (key !== doc.turnKey) {
      doc.turnKey = key;
      // Бот «думает» пару секунд и ходит сам (ход бота делает таймер).
      const think = botThinkMs(pauses.botThinkMin ?? DEFAULT_PAUSES.botThinkMin, pauses.botThinkMax ?? DEFAULT_PAUSES.botThinkMax);
      doc.turnDeadline = p.bot ? now + think : seconds > 0 ? now + seconds * 1000 : 0;
    }
  } else {
    doc.turnKey = '';
    doc.turnDeadline = 0;
  }

  if (t.runout && t.isBetting()) {
    if (!doc.runoutAt) {
      doc.runoutAt = now + pauses.runout;
    }
  } else {
    doc.runoutAt = 0;
  }

  if (t.stage === 'showdown') {
    if (!doc.revealAt) {
      doc.revealAt = now + pauses.reveal;
    }
    // Боты открывают карты сами, чуть погодя.
    const botsToReveal = t.players.some((p) => p.bot && t.isNotFolded(p) && !p.revealed);
    if (botsToReveal && !doc.botRevealAt) {
      doc.botRevealAt = now + Math.min(pauses.reveal / 2, 1200 + randomInt(600));
    } else if (!botsToReveal) {
      doc.botRevealAt = 0;
    }
  } else {
    doc.revealAt = 0;
    doc.botRevealAt = 0;
  }

  if (readyForNextHand(t, doc)) {
    if (!doc.nextHandAt) {
      let ms = pauses.beforeFirstHand;
      if (t.stage === 'handover') {
        ms = t.showdown ? pauses.afterShowdown : pauses.afterFold;
      }
      doc.nextHandAt = now + ms;
    }
  } else {
    doc.nextHandAt = 0;
  }
}

// Можно начинать следующую раздачу. Игроки, которые сейчас докупают фишки, тоже считаются:
// раздачу подождём, пока они решают (см. applyDue).
function readyForNextHand(t, doc) {
  const betweenHands = t.stage === 'waiting' || t.stage === 'handover';
  const deciding = (p) => doc && doc.rebuyUntil && doc.rebuyUntil[p.id] && !p.sittingOut && p.connected && !p.leaving;
  const could = t.players.filter((p) => t.eligibleForHand(p) || deciding(p));
  // Боты сами с собой не играют: нужен хотя бы один человек.
  const human = could.some((p) => !p.bot);
  return betweenHands && t.gameStarted && !t.paused && human && could.length >= 2;
}

// Выполнить то, чему пришло время. Возвращает true, если что-то изменилось.
export function applyDue(doc, now) {
  const t = doc.table;
  if (doc.turnDeadline && now >= doc.turnDeadline) {
    doc.turnDeadline = 0;
    const p = t.turnSeat >= 0 ? t.playerAtSeat(t.turnSeat) : null;
    if (p && p.bot && t.isBetting() && !t.runout) {
      botAct(t);
    } else {
      t.timeoutTurn();
    }
    return true;
  }
  if (doc.botRevealAt && now >= doc.botRevealAt) {
    doc.botRevealAt = 0;
    for (const p of t.players) {
      if (p.bot && t.stage === 'showdown' && t.isNotFolded(p) && !p.revealed) {
        t.reveal(p.id);
      }
    }
    return true;
  }
  if (doc.runoutAt && now >= doc.runoutAt) {
    doc.runoutAt = 0;
    t.runoutStep();
    return true;
  }
  if (doc.revealAt && now >= doc.revealAt) {
    doc.revealAt = 0;
    t.revealAll();
    return true;
  }
  // Не докупил вовремя - встаёт из-за стола и смотрит.
  const expired = Object.keys(doc.rebuyUntil).filter((id) => now >= doc.rebuyUntil[id]);
  if (expired.length > 0) {
    for (const id of expired) {
      bustToWatcher(doc, id, now);
    }
    return true;
  }
  if (doc.nextHandAt && now >= doc.nextHandAt) {
    // Кто-то ещё решает, докупать ли фишки, - ждём его.
    const waitUntil = Math.max(0, ...Object.values(doc.rebuyUntil));
    if (waitUntil > now) {
      doc.nextHandAt = waitUntil + 50;
      doc.nextHandWaiting = true;
      return true;
    }
    doc.nextHandAt = 0;
    doc.nextHandWaiting = false;
    seatPending(doc); // заменившие ботов садятся перед новой раздачей
    // Проигравшийся бот докупает фишки.
    for (const p of t.players) {
      if (p.bot && p.stack === 0 && !p.leaving) {
        p.stack = t.startStack;
        p.rebuys += 1;
        t.addLog(`${p.name} докупает ${t.startStack} фишек`);
      }
    }
    if (readyForNextHand(t, doc) && t.players.some((p) => !p.bot && t.eligibleForHand(p))) {
      t.startHand();
    }
    return true;
  }
  return false;
}

// Аватарка, рамка, звание, приписка и колода игрока - из его аккаунта.
function dressConnection(c, acc, cat) {
  if (!acc) {
    return;
  }
  c.avatar = tableAvatar(acc, cat);
  c.frame = frameOf(acc, cat);
  c.level = levelInfo(acc.xp).level;
  const title = titleOf(acc, cat);
  c.title = title.text;
  c.titleColor = title.color;
  c.skin = deckOf(acc);
}

function lookOf(c) {
  return { avatar: c.avatar, frame: c.frame, level: c.level, title: c.title || '', titleColor: c.titleColor || '', skin: c.skin || 'classic' };
}

// Заменившие ботов садятся за освободившиеся места (только между раздачами).
export function seatPending(doc) {
  const t = doc.table;
  if (doc.pending.length === 0 || t.handInProgress()) {
    return false;
  }
  t.players = t.players.filter((p) => !p.leaving);
  let changed = false;
  for (const item of doc.pending.slice()) {
    const p = t.addPlayer(item.id, item.name, item.stack);
    if (p === null) {
      break;
    }
    Object.assign(p, item.look);
    const w = doc.watchers[item.id];
    if (w) {
      doc.live[item.id] = w.conn;
      delete doc.watchers[item.id];
      p.connected = true;
    } else {
      p.connected = false;
    }
    doc.pending = doc.pending.filter((x) => x.id !== item.id);
    t.addLog(`${item.name} садится за стол`);
    changed = true;
  }
  return changed;
}

function watcherCount(doc, exceptId = '') {
  return Object.keys(doc.watchers).filter((id) => id !== exceptId).length;
}

// Публичные комнаты для вкладки «Комнаты». Полная комната (8 человек и 3 зрителя) не видна.
export async function listPublicRooms(store) {
  const keys = await store.keys('poker:room:');
  const out = [];
  for (const key of keys) {
    const code = key.substring('poker:room:'.length);
    const cur = await store.getRoom(code);
    if (!cur || !cur.text) {
      continue;
    }
    let doc;
    try {
      doc = JSON.parse(cur.text);
    } catch (e) {
      continue;
    }
    if (!doc.public) {
      continue;
    }
    const players = (doc.table.players || []).filter((p) => !p.leaving);
    const humans = players.filter((p) => !p.bot);
    const pending = (doc.pending || []).length;
    if (humans.length + pending === 0) {
      continue; // остались одни боты
    }
    const watchers = Object.keys(doc.watchers || {}).length;
    const people = humans.length + pending;
    if (people >= MAX_SEATS && watchers >= MAX_WATCHERS) {
      continue;
    }
    const host = players.find((p) => p.id === doc.hostId);
    out.push({
      code,
      name: doc.tableName,
      host: host ? host.name : '',
      smallBlind: doc.table.smallBlind,
      bigBlind: doc.table.bigBlind,
      startStack: doc.table.startStack,
      turnSeconds: doc.table.turnSeconds,
      humans: people,
      bots: players.length - humans.length,
      seats: MAX_SEATS,
      watchers,
      maxWatchers: MAX_WATCHERS,
      started: doc.table.gameStarted === true,
    });
  }
  out.sort((a, b) => b.humans - a.humans || a.name.localeCompare(b.name));
  return out;
}

// Хозяин стола сажает бота на свободное место.
export function addBot(t) {
  const used = new Set(t.players.map((p) => p.name));
  const free = BOT_NAMES.filter((n) => !used.has(n));
  if (free.length === 0) {
    return 'Больше ботов не добавить';
  }
  const name = free[randomInt(free.length)];
  const id = `bot_${randomBytes(4).toString('hex')}`;
  const p = t.addPlayer(id, name, t.startStack);
  if (p === null) {
    return 'За столом нет свободных мест';
  }
  p.bot = newBotStyle();
  p.avatar = `icon:${randomInt(AVATAR_COUNT)}`;
  p.frame = 'none';
  p.level = 0;
  p.title = 'Бот';
  return null;
}

// Хозяин ушёл - управление переходит следующему игроку.
function passHost(doc) {
  const sorted = doc.table.players.slice().sort((a, b) => a.seat - b.seat);
  for (const p of sorted) {
    if (!p.leaving && !p.bot && p.id !== doc.hostId) {
      doc.hostId = p.id;
      doc.table.addLog(`${p.name} теперь хозяин стола`);
      return;
    }
  }
}

function toInt(value, fallback) {
  return Number.isSafeInteger(value) ? value : fallback;
}

function clampInt(value, fallback, minValue, maxValue) {
  let result = toInt(value, fallback);
  if (result < minValue) {
    result = minValue;
  }
  if (result > maxValue) {
    result = maxValue;
  }
  return result;
}

// Аватарки берём только с серверов Telegram.
function isTelegramPhoto(url) {
  try {
    const u = new URL(url);
    const host = u.hostname;
    const ok = ['t.me', 'telegram.org', 'telesco.pe', 'cdn-telegram.org'].some((h) => host === h || host.endsWith(`.${h}`));
    return u.protocol === 'https:' && ok;
  } catch (e) {
    return false;
  }
}

function cut(text, length) {
  return Array.from(text).slice(0, length).join('');
}

// Кто подключается: проверенный пользователь Telegram или гость (если гости разрешены).
export function authenticate(msg, botToken, allowGuests) {
  const initData = String((msg && msg.initData) || '');
  if (initData !== '') {
    let fields = null;
    if (botToken !== '') {
      fields = checkInitData(initData, botToken);
    } else if (allowGuests) {
      fields = fieldsWithoutCheck(initData);
    }
    const user = fields ? userFromFields(fields) : null;
    if (!user) {
      return { error: 'Не удалось проверить вход через Telegram. Перезапустите игру.' };
    }
    return { userId: `tg${user.id}`, name: user.name, photoUrl: isTelegramPhoto(user.photoUrl) ? user.photoUrl : '' };
  }
  if (allowGuests) {
    const guestId = String((msg && msg.guestId) || '').replace(/[^a-zA-Z0-9]/g, '').substring(0, 32);
    const name = cut(String((msg && msg.guestName) || '').trim(), 16);
    if (guestId === '' || name === '') {
      return { error: 'Нужно указать имя' };
    }
    return { userId: `g_${guestId}`, name, photoUrl: '' };
  }
  return { error: 'Откройте игру через Telegram-бота' };
}

// Аккаунт игрока (создаётся при первом входе). Фото из Telegram запоминаем для аватарки.
export async function loadAccount(store, accounts, auth) {
  if (auth.photoUrl) {
    await store.set(`poker:avatar:${auth.userId}`, auth.photoUrl, 7 * 24 * 3600 * 1000);
  }
  return accounts.touch(auth.userId, auth.name, auth.photoUrl);
}

// Сидит ли ещё игрок за столом (для возврата фишек с закрытых столов).
export function roomHasPlayerFn(store, userId) {
  return async (code) => {
    const cur = await store.getRoom(code);
    if (!cur) {
      return false;
    }
    const p = parseRoom(cur.text).table.playerById(userId);
    return p !== null && !p.leaving;
  };
}

// ------------------------------------------------------------ сервер

export class GameHub {
  constructor({
    store,
    botToken = '',
    allowGuests = true,
    pauses = DEFAULT_PAUSES,
    maxConnectionMs = 0,
    heartbeatMs = HEARTBEAT_MS,
    staleMs = STALE_MS,
    startBalance = undefined,
  }) {
    this.store = store;
    this.accounts = new Accounts(store, { startBalance });
    this.heartbeatMs = heartbeatMs;
    this.staleMs = staleMs;
    this.botToken = botToken;
    this.allowGuests = allowGuests;
    this.pauses = { ...DEFAULT_PAUSES, ...pauses };
    this.maxConnectionMs = maxConnectionMs; // для проверок: закрывать связь как Vercel через 5 минут
    this.connections = new Set();
    this.rooms = new Map(); // код -> стол, за которым есть игроки на этой копии сервера
    this.botUsername = '';
    this.botUsernameAt = 0;
    this.pingTimer = setInterval(() => this.pingAll(), PING_MS);
    this.pingTimer.unref();
  }

  close() {
    clearInterval(this.pingTimer);
    for (const c of this.connections) {
      c.ws.terminate();
    }
    for (const room of this.rooms.values()) {
      clearTimeout(room.timer);
      clearInterval(room.heartbeat);
    }
    this.rooms.clear();
  }

  // ---------------------------------------------------------- подключения

  handleSocket(ws) {
    const c = {
      ws,
      id: randomBytes(9).toString('base64url'),
      userId: '',
      name: '',
      avatar: '',
      code: '', // за каким столом
      joined: false,
      leaving: false,
      alive: true,
      queue: Promise.resolve(),
    };
    this.connections.add(c);
    ws.on('message', (data, isBinary) => {
      if (isBinary) {
        return;
      }
      let msg;
      try {
        msg = JSON.parse(data.toString());
      } catch (e) {
        return;
      }
      if (!msg || typeof msg !== 'object') {
        return;
      }
      // Сообщения одного игрока выполняем строго по очереди.
      c.queue = c.queue.then(() => this.handleMessage(c, msg)).catch((e) => {
        console.log(`Ошибка (${String(msg.type)}): ${e.message || e}`);
        if (!c.joined && !c.retired) {
          // Не удалось войти (например, база не ответила) - закрываем подключение,
          // приложение само подключится заново, возможно к другой копии сервера.
          c.ws.close(1011, 'retry');
          return;
        }
        this.send(c, { type: 'error', message: 'Сервер не ответил, попробуйте ещё раз' });
      });
    });
    ws.on('pong', () => {
      c.alive = true;
    });
    ws.on('error', () => {});
    ws.on('close', () => {
      this.connections.delete(c);
      c.queue = c.queue.then(() => this.leaveRoom(c, false)).catch((e) => console.log(`Ошибка: ${e.stack || e}`));
    });
    if (this.maxConnectionMs > 0) {
      const timer = setTimeout(() => ws.close(1001, 'max duration'), this.maxConnectionMs);
      timer.unref();
    }
  }

  pingAll() {
    for (const c of this.connections) {
      if (!c.alive) {
        c.ws.terminate();
        continue;
      }
      c.alive = false;
      try {
        c.ws.ping();
      } catch (e) {
        // Сокет уже закрыт.
      }
    }
  }

  send(c, msg) {
    if (c.ws.readyState === 1) {
      c.ws.send(JSON.stringify(msg));
    }
  }

  fatal(c, message) {
    this.send(c, { type: 'fatal', message });
  }

  async handleMessage(c, msg) {
    const type = String(msg.type || '');
    if (type === 'ping') {
      return;
    }
    if (type === 'hello') {
      await this.login(c, msg);
      return;
    }
    if (c.userId === '') {
      this.fatal(c, 'Сначала нужно войти');
      return;
    }
    if (type === 'create') {
      await this.leaveRoom(c, false);
      await this.createRoom(c, msg);
      return;
    }
    if (type === 'join') {
      const code = String(msg.code || '').trim().toUpperCase().substring(0, 8);
      if (c.code !== code) {
        await this.leaveRoom(c, false);
      }
      const mode = ['auto', 'watch', 'replace', 'seat'].includes(msg.mode) ? msg.mode : 'auto';
      await this.joinRoom(c, code, mode);
      return;
    }
    if (c.code !== '' && (c.joined || c.retired)) {
      await this.roomMessage(c, type, msg);
    }
  }

  // Вход: через Telegram (initData с подписью) или гостем. Заодно создаём аккаунт.
  async login(c, msg) {
    const auth = authenticate(msg, this.botToken, this.allowGuests);
    if (auth.error) {
      this.fatal(c, auth.error);
      return;
    }
    c.userId = auth.userId;
    c.name = auth.name;
    const acc = await loadAccount(this.store, this.accounts, auth);
    const cat = await this.accounts.catalog();
    dressConnection(c, acc, cat);
    // Фишки со столов, которые закрылись без нас, возвращаем на счёт (не задерживая вход).
    this.accounts.returnFromClosedTables(c.userId, roomHasPlayerFn(this.store, c.userId)).catch((e) => {
      console.log(`Возврат фишек: ${e.message}`);
    });
    this.send(c, {
      type: 'welcome',
      userId: c.userId,
      name: c.name,
      botUsername: await this.getBotUsername(),
      account: publicAccount(acc, cat),
    });
  }

  // Имя бота нужно для ссылки-приглашения. Спрашиваем у Telegram раз в несколько часов.
  async getBotUsername() {
    if (this.botToken === '') {
      return '';
    }
    // Имя известно - держим 6 часов; Telegram не ответил - не спрашиваем 5 минут.
    const age = Date.now() - this.botUsernameAt;
    if ((this.botUsername !== '' && age < 6 * 3600 * 1000) || (this.botUsername === '' && age < 5 * 60 * 1000)) {
      return this.botUsername;
    }
    let name = await this.store.get('poker:bot:username');
    if (!name) {
      const me = await callTelegram(this.botToken, 'getMe', {});
      name = me ? String(me.username || '') : '';
      if (name !== '') {
        await this.store.set('poker:bot:username', name, 6 * 3600 * 1000);
      }
    }
    this.botUsername = name || '';
    this.botUsernameAt = Date.now();
    return this.botUsername;
  }

  // ---------------------------------------------------------- стол на этой копии сервера

  // Начать следить за столом: подписка на изменения, таймеры, отметки «на связи».
  async openRoom(code) {
    let room = this.rooms.get(code);
    if (room) {
      await room.ready;
      return room;
    }
    room = {
      code,
      v: 0,
      text: '',
      doc: null,
      conns: new Set(),
      chain: Promise.resolve(), // изменения стола с этой копии - по очереди
      timer: null,
      heartbeat: null,
      handler: null,
    };
    room.handler = (v, text) => this.applyRoom(code, v, text);
    this.rooms.set(code, room);
    room.ready = this.store.subscribe(code, room.handler);
    room.heartbeat = setInterval(() => {
      this.heartbeat(room).catch((e) => console.log(`Отметка: ${e.message}`));
    }, this.heartbeatMs);
    await room.ready;
    return room;
  }

  // Больше нет игроков этого стола на этой копии сервера.
  async closeRoomIfEmpty(code) {
    const room = this.rooms.get(code);
    if (!room || room.conns.size > 0) {
      return;
    }
    this.rooms.delete(code);
    clearTimeout(room.timer);
    clearInterval(room.heartbeat);
    await this.store.unsubscribe(code, room.handler);
  }

  // Пришла новая версия стола (своя или с другой копии сервера).
  applyRoom(code, v, text) {
    const room = this.rooms.get(code);
    if (!room || v <= room.v) {
      return;
    }
    room.v = v;
    room.text = text;
    room.doc = parseRoom(text);
    this.armTimer(room);
    this.broadcast(room);
  }

  armTimer(room) {
    clearTimeout(room.timer);
    room.timer = null;
    const doc = room.doc;
    let due = 0;
    for (const at of [doc.turnDeadline, doc.runoutAt, doc.nextHandAt, doc.revealAt, doc.botRevealAt, ...Object.values(doc.rebuyUntil)]) {
      if (at && (due === 0 || at < due)) {
        due = at;
      }
    }
    if (due === 0) {
      return;
    }
    // Небольшой разброс, чтобы копии сервера не толкались в одну миллисекунду.
    const delay = Math.max(0, due - Date.now()) + randomInt(25);
    room.timer = setTimeout(() => {
      room.timer = null;
      this.mutate(room.code, (d, now) => (applyDue(d, now) ? {} : { noWrite: true })).catch((e) => {
        console.log(`Таймер: ${e.message}`);
      });
    }, delay);
  }

  broadcast(room) {
    const doc = room.doc;
    let msLeft = 0;
    if (doc.turnDeadline) {
      msLeft = Math.max(0, doc.turnDeadline - Date.now());
    }
    for (const c of Array.from(room.conns)) {
      if (!c.joined || c.leaving) {
        continue;
      }
      if (c.watching) {
        if (doc.live[c.userId] === c.id) {
          c.watching = false; // зрителя посадили за стол
        } else {
          const w = doc.watchers[c.userId];
          if (!w) {
            this.dropConnection(c, 'Вы больше не смотрите этот стол');
            continue;
          }
          if (w.conn !== c.id) {
            this.retireConnection(c);
            continue;
          }
          this.sendState(room, c, msLeft);
          continue;
        }
      }
      const live = doc.live[c.userId];
      const player = doc.table.playerById(c.userId);
      const seen = doc.watchers[c.userId];
      if (live !== c.id && !player && seen && seen.conn === c.id) {
        c.watching = true; // не докупил фишки - теперь смотрит
        this.sendState(room, c, msLeft);
        continue;
      }
      if (live !== c.id) {
        const kickedAt = doc.kicked[c.userId];
        if (kickedAt && (!player || player.leaving)) {
          this.dropConnection(c, 'Хозяин убрал вас из-за стола');
          continue;
        }
        if (live) {
          this.retireConnection(c);
          continue;
        }
        if (!player || player.leaving) {
          this.dropConnection(c, 'Вы больше не за этим столом');
          continue;
        }
        // Нас посчитали отключившимися, хотя связь есть - отмечаемся снова.
        this.reclaimSeat(c);
      }
      this.sendState(room, c, msLeft);
    }
  }

  sendState(room, c, msLeft) {
    const doc = room.doc;
    const now = Date.now();
    const state = doc.table.stateFor(c.userId, c.userId === doc.hostId, doc.tableName, msLeft);
    state.code = room.code;
    state.revealMsLeft = doc.revealAt ? Math.max(0, doc.revealAt - now) : 0;
    state.revealSeconds = Math.round(this.pauses.reveal / 1000);
    state.emotes = (doc.emotes || [])
      .filter((x) => now - x.at < EMOTE_SHOW_MS)
      .map((x) => ({ n: x.n, id: x.id, e: x.e }));
    const t = doc.table;
    state.public = doc.public === true;
    state.watching = c.watching === true;
    state.pending = doc.pending.some((x) => x.id === c.userId);
    state.watchers = Object.values(doc.watchers).map((w) => w.name);
    state.maxWatchers = MAX_WATCHERS;
    state.seatsFree = Math.max(0, MAX_SEATS - t.players.length - doc.pending.length);
    state.botsCount = t.players.filter((p) => p.bot && !p.leaving).length;
    // Время на докупку: своё и у других (видно на их местах).
    state.rebuySeconds = Math.round(this.pauses.rebuy / 1000);
    state.rebuyMsLeft = doc.rebuyUntil[c.userId] ? Math.max(0, doc.rebuyUntil[c.userId] - now) : 0;
    state.rebuying = {};
    for (const [id, at] of Object.entries(doc.rebuyUntil)) {
      state.rebuying[id] = Math.max(0, at - now);
    }
    const w = doc.watchers[c.userId];
    state.bustedOut = c.watching === true && w !== undefined && w.busted === true;
    this.send(c, state);
  }

  // Отключить окно от стола без изменения самого стола.
  dropConnection(c, message) {
    const room = this.rooms.get(c.code);
    if (room) {
      room.conns.delete(c);
    }
    const code = c.code;
    c.code = '';
    c.joined = false;
    this.fatal(c, message);
    c.ws.close();
    this.closeRoomIfEmpty(code).catch(() => {});
  }

  // Игрок вошёл за стол с другого подключения: из второго окна или через новое подключение,
  // которое приложение открывает заранее раз в несколько минут. Старое подключение больше
  // не получает стол, но его ходы ещё принимаем: приложение могло отправить ход за мгновение
  // до перехода на новое подключение.
  retireConnection(c) {
    const room = this.rooms.get(c.code);
    if (room) {
      room.conns.delete(c);
    }
    c.joined = false;
    c.retired = true;
    this.fatal(c, 'Вы открыли этот стол в другом окне');
    // Приложение само закроет старое подключение; если нет - закроем через 10 секунд.
    setTimeout(() => c.ws.close(), 10000).unref();
    this.closeRoomIfEmpty(c.code).catch(() => {});
  }

  reclaimSeat(c) {
    if (c.reclaiming) {
      return;
    }
    c.reclaiming = true;
    const code = c.code;
    this.mutate(code, (doc) => {
      const p = doc.table.playerById(c.userId);
      if (doc.live[c.userId] || !p || p.leaving || c.code !== code) {
        return { noWrite: true };
      }
      doc.live[c.userId] = c.id;
      p.connected = true;
      return {};
    })
      .catch(() => {})
      .finally(() => {
        c.reclaiming = false;
      });
  }

  // Изменить стол: прочитать, применить fn, записать с проверкой версии.
  // Если кто-то успел изменить стол раньше - повторяем с новой версией.
  // fn(doc, now) может вернуть { noWrite: true } - тогда ничего не записываем.
  async mutate(code, fn) {
    const room = this.rooms.get(code);
    const run = async () => {
      let cur = room && room.text ? { v: room.v, text: room.text } : await this.store.getRoom(code);
      for (let attempt = 0; attempt < 12; attempt++) {
        if (!cur || !cur.text) {
          return { missing: true };
        }
        const doc = parseRoom(cur.text);
        const now = Date.now();
        const result = fn(doc, now) || {};
        if (result.noWrite) {
          return result;
        }
        scheduleTimers(doc, now, this.pauses);
        const text = JSON.stringify(doc);
        const r = await this.store.casRoom(code, cur.v, text);
        if (r.ok) {
          this.applyRoom(code, r.v, text);
          this.afterCommit(code, cur.text, doc);
          return result;
        }
        if (r.text) {
          this.applyRoom(code, r.v, r.text);
        }
        cur = r.text ? { v: r.v, text: r.text } : null;
      }
      throw new Error('стол занят');
    };
    if (!room) {
      return run();
    }
    const result = room.chain.then(run);
    room.chain = result.catch(() => {});
    return result;
  }

  // Изменение стола записано. Если раздача закончилась - статистика и звания игроков;
  // если кто-то ушёл из-за стола - его фишки возвращаются на счёт.
  // Это делает только та копия сервера, которая записала изменение, поэтому ровно один раз.
  afterCommit(code, beforeText, after) {
    const beforeDoc = parseRoom(beforeText);
    const before = beforeDoc.table;
    const t = after.table;
    const jobs = [];
    // Ждал места, но ушёл - фишки обратно на счёт.
    for (const item of beforeDoc.pending) {
      if (!after.pending.some((x) => x.id === item.id) && !t.playerById(item.id)) {
        jobs.push(() => this.accounts.cashOut(item.id, code, item.stack));
      }
    }
    if (t.stage === 'handover' && (before.stage !== 'handover' || before.handNumber !== t.handNumber)) {
      const withBots = t.players.some((p) => p.bot && p.inHand);
      for (const p of t.players) {
        // handStack > 0 у каждого, кто сел в раздачу (0 - стол из старой версии сервера).
        if (!p.inHand || !(p.handStack > 0) || p.bot) {
          continue;
        }
        const info = {
          delta: p.stack - p.handStack,
          win: p.wonLastHand > 0,
          category: p.handCategory,
          royal: p.handName === 'Роял-флеш',
          allIn: p.allIn,
          foldWin: p.wonLastHand > 0 && !t.showdown,
          potWon: p.wonLastHand,
          withBots,
        };
        jobs.push(async () => {
          const r = await this.accounts.handResult(p.id, code, info);
          if (r.levelAfter && r.levelAfter !== r.levelBefore) {
            await this.setPlayerLevel(code, p.id, r.levelAfter);
          }
        });
      }
    }
    const stillHere = new Set(t.players.map((p) => p.id));
    for (const p of before.players) {
      if (!stillHere.has(p.id) && !p.bot) {
        const stack = p.stack;
        jobs.push(() => this.accounts.cashOut(p.id, code, stack));
      }
    }
    if (jobs.length === 0) {
      return;
    }
    // По очереди: сначала итог раздачи, потом возврат фишек.
    this.accountChain = (this.accountChain || Promise.resolve()).then(async () => {
      for (const job of jobs) {
        try {
          await job();
        } catch (e) {
          console.log(`Аккаунт: ${e.message}`);
        }
      }
    });
  }

  // Новое звание видно за столом сразу.
  async setPlayerLevel(code, userId, level) {
    for (const c of this.connections) {
      if (c.userId === userId) {
        c.level = level;
      }
    }
    await this.mutate(code, (doc) => {
      const p = doc.table.playerById(userId);
      if (!p || p.level === level) {
        return { noWrite: true };
      }
      p.level = level;
      return {};
    }).catch(() => {});
  }

  // Раз в 10 секунд: «мы на связи», продление жизни стола и поиск пропавших игроков.
  async heartbeat(room) {
    const ids = [];
    for (const c of room.conns) {
      if (!c.joined || !room.doc) {
        continue;
      }
      const w = room.doc.watchers[c.userId];
      if (room.doc.live[c.userId] === c.id || (w && w.conn === c.id)) {
        ids.push(c.userId);
      }
    }
    const now = Date.now();
    const result = await this.store.heartbeat(room.code, ids, now);
    if (result.room) {
      this.applyRoom(room.code, result.room.v, result.room.text);
    }
    if (!room.doc) {
      return;
    }
    // Игроки, чья копия сервера пропала, не успев сообщить об отключении.
    for (const [userId, connId] of Object.entries(room.doc.live)) {
      const seenAt = result.seen[userId] || 0;
      if (now - seenAt > this.staleMs) {
        await this.markDisconnected(room.code, userId, connId);
      }
    }
    for (const [userId, w] of Object.entries(room.doc.watchers)) {
      const seenAt = Math.max(result.seen[userId] || 0, w.at || 0);
      if (now - seenAt > this.staleMs) {
        await this.removeWatcher(room.code, userId, w.conn);
      }
    }
  }

  // Зритель ушёл (или пропала связь): убираем его, и место в очереди тоже.
  async removeWatcher(code, userId, connId) {
    await this.mutate(code, (doc) => {
      const w = doc.watchers[userId];
      if (!w || (connId && w.conn !== connId)) {
        return { noWrite: true };
      }
      delete doc.watchers[userId];
      doc.pending = doc.pending.filter((x) => x.id !== userId);
      return {};
    }).catch((e) => console.log(`Зритель: ${e.message}`));
  }

  async markDisconnected(code, userId, connId) {
    await this.mutate(code, (doc) => {
      if (doc.live[userId] !== connId) {
        return { noWrite: true };
      }
      delete doc.live[userId];
      const p = doc.table.playerById(userId);
      if (p && !p.leaving) {
        p.connected = false;
        doc.table.addLog(`${p.name} отключился`);
      }
      return {};
    });
  }

  // ---------------------------------------------------------- вход за стол

  newCode() {
    let code = '';
    for (let i = 0; i < 4; i++) {
      code += CODE_ALPHABET[randomInt(CODE_ALPHABET.length)];
    }
    return code;
  }

  async createRoom(c, msg) {
    let tableName = cut(String(msg.tableName || '').trim(), 24);
    if (tableName === '') {
      tableName = 'Стол друзей';
    }
    const smallBlind = clampInt(msg.smallBlind, 10, 1, 1000000);
    const bigBlind = clampInt(msg.bigBlind, 20, 1, 1000000);
    const startStack = clampInt(msg.startStack, 1000, 1, 100000000);
    const turnSeconds = clampInt(msg.turnSeconds, 30, 0, 600);
    if (bigBlind < smallBlind) {
      this.fatal(c, 'Большой блайнд должен быть не меньше малого');
      return;
    }
    if (startStack < bigBlind * 2) {
      this.fatal(c, 'Стартовый стек должен быть хотя бы в 2 раза больше большого блайнда');
      return;
    }

    for (let attempt = 0; attempt < 20; attempt++) {
      const code = this.newCode();
      // Фишки для игры снимаем со счёта создателя стола.
      const buy = await this.accounts.buyIn(c.userId, code, startStack, bigBlind * 2);
      if (buy.error) {
        this.fatal(c, buy.error);
        return;
      }
      const table = new PokerTable({ smallBlind, bigBlind, startStack, turnSeconds });
      // У игроков постоянные id, поэтому места по имени не занимаем.
      table.nameTakeover = false;
      dressConnection(c, buy.account, await this.accounts.catalog());
      const p = table.addPlayer(c.userId, c.name, buy.amount);
      this.dressPlayer(p, c);
      const now = Date.now();
      const doc = {
        code,
        tableName,
        hostId: c.userId,
        table,
        live: { [c.userId]: c.id },
        kicked: {},
        public: msg.public === true, // публичная комната видна во вкладке «Комнаты»
        watchers: {},
        pending: [],
        turnKey: '',
        turnDeadline: 0,
        runoutAt: 0,
        nextHandAt: 0,
        revealAt: 0,
        emotes: [],
      };
      scheduleTimers(doc, now, this.pauses);
      const room = await this.openRoom(code);
      c.code = code;
      room.conns.add(c);
      await this.store.touchSeen(code, c.userId, now);
      const text = JSON.stringify(doc);
      const r = await this.store.casRoom(code, 0, text);
      if (r.ok) {
        c.joined = true;
        this.applyRoom(code, r.v, text);
        return;
      }
      // Такой код уже занят - возвращаем фишки и пробуем другой.
      room.conns.delete(c);
      c.code = '';
      await this.accounts.refundBuyIn(c.userId, code, buy.amount);
      await this.closeRoomIfEmpty(code);
    }
    this.fatal(c, 'Не удалось создать стол, попробуйте ещё раз');
  }

  // Войти за стол. mode: auto - сесть, если есть место (иначе спросить, что делать);
  // watch - смотреть (до 3 зрителей); replace - заменить бота; seat - сесть на свободное место.
  async joinRoom(c, code, mode = 'auto') {
    if (code === '' || !/^[A-Z0-9]+$/.test(code)) {
      this.fatal(c, 'Неверный код стола');
      return;
    }
    const room = await this.openRoom(code);
    c.code = code;
    c.joined = false;
    c.watching = false;
    room.conns.add(c);
    await this.store.touchSeen(code, c.userId, Date.now());
    // Новый игрок покупает фишки со своего счёта; вернувшийся садится со своими фишками.
    let bought = 0;
    let result = {};
    for (let attempt = 0; attempt < 3; attempt++) {
      result = await this.mutate(code, (doc, now) => {
        const kickedAt = doc.kicked[c.userId];
        if (kickedAt && now - kickedAt < KICK_BLOCK_MS) {
          return { noWrite: true, fatal: 'Хозяин убрал вас из-за стола' };
        }
        const t = doc.table;
        const existing = t.playerById(c.userId);
        if (existing) {
          // Вернулся за свой стол (или открыл его заново).
          const p = t.addPlayer(c.userId, c.name, existing.stack);
          this.dressPlayer(p, c);
          doc.live[c.userId] = c.id;
          delete doc.watchers[c.userId];
          return {};
        }
        // Уже ждёт места после замены бота - снова смотрит, пока не посадят.
        if (doc.pending.some((x) => x.id === c.userId)) {
          doc.watchers[c.userId] = { name: c.name, conn: c.id, at: now };
          return { watching: true };
        }
        const watch = () => {
          if (!doc.watchers[c.userId] && watcherCount(doc) >= MAX_WATCHERS) {
            return { noWrite: true, fatal: `У стола уже ${MAX_WATCHERS} зрителя` };
          }
          doc.watchers[c.userId] = { name: c.name, conn: c.id, at: now };
          return { watching: true };
        };
        if (mode === 'watch') {
          return watch();
        }
        const seatTaken = t.players.length + doc.pending.length;
        const bots = t.players.filter((p) => p.bot && !p.leaving);
        if (seatTaken >= MAX_SEATS) {
          if (mode !== 'replace' || bots.length === 0) {
            return {
              noWrite: true,
              full: { bots: bots.length, watchers: watcherCount(doc, c.userId), maxWatchers: MAX_WATCHERS },
            };
          }
          if (bought === 0) {
            return { noWrite: true, needBuyIn: { startStack: t.startStack, bigBlind: t.bigBlind } };
          }
          // Заменяем бота: между раздачами - сразу, иначе бот доигрывает и уходит,
          // а игрок смотрит и садится со следующей раздачи.
          const bot = bots[randomInt(bots.length)];
          t.removePlayer(bot.id);
          t.addLog(`${c.name} заменяет бота ${bot.name}`);
          delete doc.kicked[c.userId];
          if (t.handInProgress()) {
            doc.pending.push({ id: c.userId, name: c.name, stack: bought, look: lookOf(c) });
            doc.watchers[c.userId] = { name: c.name, conn: c.id, at: now };
            return { usedBuyIn: true, watching: true };
          }
          t.players = t.players.filter((p) => !p.leaving);
        }
        if (bought === 0) {
          return { noWrite: true, needBuyIn: { startStack: t.startStack, bigBlind: t.bigBlind } };
        }
        delete doc.kicked[c.userId];
        const p = t.addPlayer(c.userId, c.name, bought);
        if (p === null) {
          return { noWrite: true, fatal: 'За столом нет свободных мест' };
        }
        this.dressPlayer(p, c);
        doc.live[c.userId] = c.id;
        delete doc.watchers[c.userId];
        return { usedBuyIn: true };
      });
      if (result.needBuyIn) {
        const buy = await this.accounts.buyIn(c.userId, code, result.needBuyIn.startStack, result.needBuyIn.bigBlind * 2);
        if (buy.error) {
          result = { fatal: buy.error };
          break;
        }
        bought = buy.amount;
        dressConnection(c, buy.account, await this.accounts.catalog());
        continue;
      }
      break;
    }
    if (bought > 0 && !result.usedBuyIn) {
      // Сесть не получилось (или игрок уже был за столом) - фишки обратно на счёт.
      await this.accounts.refundBuyIn(c.userId, code, bought);
    }
    if (result.full) {
      // Мест нет: приложение спросит, заменить бота или смотреть.
      room.conns.delete(c);
      c.code = '';
      this.send(c, { type: 'full', code, ...result.full });
      await this.closeRoomIfEmpty(code);
      return;
    }
    if (result.missing || result.fatal || result.needBuyIn) {
      room.conns.delete(c);
      c.code = '';
      if (result.missing) {
        this.fatal(c, `Стол ${code} не найден. Возможно, он уже закрыт.`);
      } else {
        this.fatal(c, result.fatal);
      }
      await this.closeRoomIfEmpty(code);
      return;
    }
    c.joined = true;
    c.watching = result.watching === true;
    // Отправляем состояние сразу: рассылка прошла, пока окно ещё входило.
    const doc = room.doc;
    if (doc && (doc.live[c.userId] === c.id || (doc.watchers[c.userId] && doc.watchers[c.userId].conn === c.id))) {
      const msLeft = doc.turnDeadline ? Math.max(0, doc.turnDeadline - Date.now()) : 0;
      this.sendState(room, c, msLeft);
    }
  }

  // Окно закрылось или игрок перешёл к другому столу.
  async leaveRoom(c, explicit) {
    const code = c.code;
    if (code === '') {
      return;
    }
    const room = this.rooms.get(code);
    const wasJoined = c.joined;
    c.joined = false;
    if (wasJoined && c.watching) {
      c.watching = false;
      await this.removeWatcher(code, c.userId, c.id);
    } else if (wasJoined && !explicit) {
      await this.mutate(code, (doc) => {
        if (doc.live[c.userId] !== c.id) {
          return { noWrite: true };
        }
        delete doc.live[c.userId];
        const p = doc.table.playerById(c.userId);
        if (p && !p.leaving) {
          p.connected = false;
          doc.table.addLog(`${p.name} отключился`);
        }
        return {};
      }).catch((e) => console.log(`Отключение: ${e.message}`));
    }
    if (room) {
      room.conns.delete(c);
    }
    c.code = '';
    await this.closeRoomIfEmpty(code);
  }

  // ---------------------------------------------------------- действия за столом

  // Аватарка, рамка и звание игрока за столом.
  dressPlayer(p, c) {
    Object.assign(p, lookOf(c));
  }

  // Докупить фишки: снимаем со счёта, если не вышло сесть с ними - возвращаем.
  async rebuy(c, code) {
    const room = this.rooms.get(code);
    const doc = room && room.doc;
    if (!doc) {
      return;
    }
    const t = doc.table;
    const error = t.rebuyError(c.userId);
    if (error) {
      this.send(c, { type: 'error', message: error });
      return;
    }
    const buy = await this.accounts.buyIn(c.userId, code, t.startStack, t.bigBlind * 2);
    if (buy.error) {
      this.send(c, { type: 'error', message: `${buy.error}. Заберите бонус в профиле.` });
      return;
    }
    const result = await this.mutate(code, (d) => {
      const e = d.table.rebuy(c.userId, buy.amount);
      return e ? { noWrite: true, error: e } : { done: true };
    });
    if (!result.done) {
      await this.accounts.refundBuyIn(c.userId, code, buy.amount);
      if (result.error) {
        this.send(c, { type: 'error', message: result.error });
      }
    }
  }

  async roomMessage(c, type, msg) {
    const code = c.code;
    if (type === 'rebuy') {
      await this.rebuy(c, code);
      return;
    }
    if (type === 'leave') {
      c.leaving = true;
    }
    const result = await this.mutate(code, (doc, now) => {
      // Ходить можно с любого подключения этого игрока (см. retireConnection).
      if (!doc.table.playerById(c.userId)) {
        // Зритель (или ждущий места) уходит.
        if (type === 'leave' && (doc.watchers[c.userId] || doc.pending.some((x) => x.id === c.userId))) {
          delete doc.watchers[c.userId];
          doc.pending = doc.pending.filter((x) => x.id !== c.userId);
          return { left: true };
        }
        return { noWrite: true };
      }
      const t = doc.table;
      const playerId = c.userId;
      const isHost = playerId === doc.hostId;
      let error = null;

      if (type === 'action') {
        error = t.handleAction(playerId, String(msg.action || ''), toInt(msg.amount, 0));
      } else if (type === 'reveal') {
        error = t.reveal(playerId);
      } else if (type === 'emote') {
        const e = toInt(msg.e, -1);
        if (e < 0 || e >= EMOTE_COUNT) {
          return { noWrite: true };
        }
        doc.emotes = (doc.emotes || []).filter((x) => now - x.at < EMOTE_SHOW_MS);
        const last = doc.emotes.filter((x) => x.id === playerId).pop();
        if (last && now - last.at < EMOTE_MIN_GAP_MS) {
          return { noWrite: true };
        }
        doc.emoteSeq = (doc.emoteSeq || 0) + 1;
        doc.emotes.push({ n: doc.emoteSeq, id: playerId, e, at: now });
      } else if (type === 'sitout') {
        t.setSittingOut(playerId, msg.value === true);
      } else if (type === 'spectate') {
        // Фишки кончились, докупать не хочется - сразу в зрители.
        if (!bustToWatcher(doc, playerId, now, true)) {
          error = 'Встать из-за стола и смотреть можно, когда кончились фишки';
        }
      } else if (type === 'leave') {
        t.removePlayer(playerId);
        delete doc.live[playerId];
        if (isHost) {
          passHost(doc);
        }
        if (!t.players.some((p) => !p.bot && !p.leaving)) {
          playOutWithBots(t); // остались одни боты - доигрываем раздачу сразу
        }
        return { left: true };
      } else if (type === 'start' && isHost) {
        if (!t.canStartHand()) {
          error = 'Нужно минимум 2 игрока с фишками';
        } else {
          t.gameStarted = true;
          t.paused = false;
          t.addLog('Игра началась!');
        }
      } else if (type === 'pause' && isHost) {
        t.paused = !t.paused;
        t.addLog(t.paused ? 'Пауза после этой раздачи' : 'Игра продолжается');
      } else if (type === 'settings' && isHost) {
        error = t.updateSettings(
          toInt(msg.smallBlind, t.smallBlind),
          toInt(msg.bigBlind, t.bigBlind),
          toInt(msg.startStack, t.startStack),
          clampInt(msg.turnSeconds, t.turnSeconds, 0, 600),
        );
      } else if (type === 'kick' && isHost) {
        const kickId = String(msg.playerId || '');
        const kicked = t.playerById(kickId);
        if (kickId === playerId || !kicked) {
          return { noWrite: true };
        }
        t.removePlayer(kickId);
        delete doc.live[kickId];
        if (!kicked.bot) {
          doc.kicked[kickId] = now;
        }
      } else if (type === 'addBot' && isHost) {
        error = addBot(t);
      } else {
        return { noWrite: true };
      }
      // Ошибка - значит стол не менялся.
      if (error) {
        return { noWrite: true, error };
      }
      return {};
    });

    if (result.error) {
      this.send(c, { type: 'error', message: result.error });
    }
    if (type === 'leave') {
      c.leaving = false;
      c.watching = false;
      if (result.left) {
        const room = this.rooms.get(code);
        if (room) {
          room.conns.delete(c);
        }
        c.code = '';
        c.joined = false;
        this.send(c, { type: 'left' });
        // Раздача уже закончилась (например, её доиграли боты) - убираем ушедших,
        // их фишки возвращаются на счёт.
        await this.mutate(code, (doc) => {
          const t = doc.table;
          if (t.handInProgress() || !t.players.some((p) => p.leaving)) {
            return { noWrite: true };
          }
          t.players = t.players.filter((p) => !p.leaving);
          return {};
        }).catch(() => {});
        await this.closeRoomIfEmpty(code);
      }
    }
  }
}
