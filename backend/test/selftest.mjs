// Самопроверка сервера, как на Vercel: ДВЕ копии сервера и общая база.
// Боты садятся за стол через разные копии, постоянно переподключаются (в том числе
// заранее, как приложение раз в несколько минут), открывают второе окно, вылетают.
// Проверяем, что фишки не теряются, чужие карты не видны и игра не зависает.
//
// Запуск:  node backend/test/selftest.mjs            - две копии в одном процессе, база в памяти
//          node backend/test/selftest.mjs --redis    - две копии-процесса и настоящий redis-server
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket, { WebSocketServer } from 'ws';
import { GameHub } from '../hub.js';
import { MemoryStore } from '../store.js';
import { signInitData } from '../telegram.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const TOKEN = '123456:SELFTEST';
const useRedis = process.argv.includes('--redis');
const HANDS = Number.parseInt(process.env.HANDS || '300', 10);
const START = 1000000; // фишек на счёту у каждого бота
const ADMIN_CODE = 'selftest-admin-code-0000'; // в проверке свой код администратора

let failures = 0;
function check(ok, what) {
  if (!ok) {
    failures++;
    console.log(`ОШИБКА: ${what}`);
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// Уйти из-за стола. Если в этот момент подключение переходило на другую копию сервера,
// сообщение могло потеряться - повторяем, как повторил бы игрок.
async function leaveTable(bot, what) {
  const started = Date.now();
  let sentAt = 0;
  while (!bot.left) {
    if (Date.now() - started > 20000) {
      check(false, `не дождались: ${what}`);
      return false;
    }
    if (Date.now() - sentAt > 2000) {
      bot.send({ type: 'leave' });
      sentAt = Date.now();
    }
    await sleep(20);
  }
  return true;
}

async function waitFor(condition, what, ms = 10000) {
  const started = Date.now();
  while (!condition()) {
    if (Date.now() - started > ms) {
      check(false, `не дождались: ${what}`);
      return false;
    }
    await sleep(20);
  }
  return true;
}

// ------------------------------------------------------------ копии сервера

const children = [];
const hubs = [];
let urls = [];
let memoryStore = null;
let redisPort = 0;

async function startInProcess() {
  const store = new MemoryStore();
  memoryStore = store;
  for (let i = 0; i < 2; i++) {
    const hub = new GameHub({
      store,
      botToken: TOKEN,
      allowGuests: true,
      pauses: { afterShowdown: 20, afterFold: 10, beforeFirstHand: 30, runout: 10, reveal: 400, botThinkMin: 20, botThinkMax: 80 },
      maxConnectionMs: 4000,
      heartbeatMs: 500,
      staleMs: 2500,
      startBalance: START,
    });
    const server = http.createServer();
    const wss = new WebSocketServer({ server });
    wss.on('connection', (ws) => hub.handleSocket(ws));
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    hubs.push({ hub, server });
    urls.push(`ws://127.0.0.1:${server.address().port}/api/ws`);
  }
}

function spawnLogged(cmd, args, env, name) {
  const child = spawn(cmd, args, { env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
  const log = (data) => {
    for (const line of data.toString().split('\n')) {
      if (line.trim() !== '' && !line.includes('Ready to accept') && process.env.VERBOSE) {
        console.log(`[${name}] ${line}`);
      }
    }
  };
  child.stdout.on('data', log);
  child.stderr.on('data', (data) => console.log(`[${name}] ${data}`));
  children.push(child);
  return child;
}

async function startWithRedis() {
  redisPort = 6390 + Math.floor(Math.random() * 100);
  spawnLogged('redis-server', ['--port', String(redisPort), '--save', '', '--appendonly', 'no'], {}, 'redis');
  await sleep(400);
  const base = 8300 + Math.floor(Math.random() * 300);
  for (let i = 0; i < 2; i++) {
    spawnLogged('node', [path.join(here, '..', 'local_server.js')], {
      PORT: String(base + i),
      REDIS_URL: `redis://127.0.0.1:${redisPort}`,
      BOT_TOKEN: TOKEN,
      TEST_FAST: '1',
      TEST_START_BALANCE: String(START),
      MAX_CONNECTION_MS: '4000',
      ADMIN_CODE_SHA256: createHash('sha256').update(ADMIN_CODE).digest('hex'),
    }, `server${i}`);
    urls.push(`ws://127.0.0.1:${base + i}/api/ws`);
  }
  // Ждём, пока копии сервера запустятся.
  for (let i = 0; i < 2; i++) {
    const healthUrl = urls[i].replace('ws://', 'http://').replace('/api/ws', '/api/health');
    for (let tries = 0; tries < 100; tries++) {
      try {
        const r = await fetch(healthUrl);
        const data = await r.json();
        if (data.storage === 'redis' && data.ok) {
          break;
        }
      } catch (e) {
        // Ещё запускается.
      }
      await sleep(100);
    }
  }
}

// Все аккаунты из базы.
async function allAccounts() {
  const list = [];
  if (memoryStore) {
    for (const [key, item] of memoryStore.values) {
      if (key.startsWith('poker:acc:')) {
        list.push(JSON.parse(item.value.substring(item.value.indexOf('|') + 1)));
      }
    }
    return list;
  }
  const { default: Redis } = await import('ioredis');
  const r = new Redis(`redis://127.0.0.1:${redisPort}`);
  const keys = await r.keys('poker:acc:*');
  for (const key of keys) {
    const value = await r.get(key);
    list.push(JSON.parse(value.substring(value.indexOf('|') + 1)));
  }
  r.disconnect();
  return list;
}

async function postAccount(server, body, api = 'account') {
  const url = urls[server].replace('ws://', 'http://').replace('/api/ws', `/api/${api}`);
  const r = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  return r.json();
}

// «Убить» копию сервера, не дав ей сообщить об отключениях (как обрыв на Vercel).
async function killServer(index) {
  if (useRedis) {
    children[1 + index].kill('SIGKILL');
    return;
  }
  const { hub, server } = hubs[index];
  for (const c of hub.connections) {
    c.ws.removeAllListeners('close');
  }
  for (const room of hub.rooms.values()) {
    clearInterval(room.heartbeat);
    clearTimeout(room.timer);
  }
  hub.rooms.clear();
  for (const c of hub.connections) {
    c.ws.terminate();
  }
  hub.close();
  server.close();
}

// ------------------------------------------------------------ боты

class Bot {
  constructor(index, hello) {
    this.index = index;
    this.hello = hello;
    this.server = index % 2;
    this.ws = null;
    this.next = null; // новое подключение, пока переходим на него
    this.state = null;
    this.errors = [];
    this.fatal = null;
    this.left = false;
    this.code = '';
    this.autoReconnect = true;
    this.onState = null;
    this.handoffs = 0;
    this.reconnects = 0;
  }

  open(server, onMessage, onClose) {
    const ws = new WebSocket(urls[server]);
    ws.on('message', (data) => onMessage(ws, JSON.parse(data.toString())));
    ws.on('close', () => onClose(ws));
    ws.on('error', () => {});
    ws.on('open', () => {
      ws.send(JSON.stringify(this.hello));
      if (this.code) {
        ws.send(JSON.stringify({ type: 'join', code: this.code }));
      }
    });
    return ws;
  }

  connect(server = this.server) {
    this.server = server;
    this.ws = this.open(server, (ws, msg) => this.handle(ws, msg), (ws) => this.closed(ws));
  }

  // Новое подключение уже за столом - старое больше не нужно.
  switchToNext() {
    const old = this.ws;
    this.ws = this.next;
    this.next = null;
    this.handoffs++;
    old.close();
  }

  handle(ws, msg) {
    if (this.next === ws && msg.type === 'state') {
      this.switchToNext();
    }
    if (this.next && ws === this.ws && msg.type === 'fatal') {
      // Старое подключение сервер закрыл, потому что новое уже вошло за стол.
      this.switchToNext();
      return;
    }
    if (ws !== this.ws) {
      return; // сообщения старого подключения не слушаем
    }
    if (msg.type === 'state') {
      this.state = msg;
      if (msg.code) {
        this.code = msg.code;
      }
      if (this.onState) {
        this.onState(this, msg);
      }
    } else if (msg.type === 'error') {
      this.errors.push(msg.message);
    } else if (msg.type === 'fatal') {
      this.fatal = msg.message;
      this.autoReconnect = false;
    } else if (msg.type === 'left') {
      this.left = true;
      this.autoReconnect = false;
    }
  }

  closed(ws) {
    if (ws === this.next) {
      this.next = null;
      return;
    }
    if (ws !== this.ws || !this.autoReconnect) {
      return;
    }
    if (this.next) {
      this.switchToNext();
      return;
    }
    // Связь пропала (например, сервер закрыл её через 5 минут) - переподключаемся.
    this.reconnects++;
    setTimeout(() => {
      if (this.autoReconnect && this.ws === ws) {
        this.connect(1 - this.server);
      }
    }, 50);
  }

  // Переход на новое подключение заранее, как делает приложение.
  handoff() {
    if (this.next || !this.code || !this.autoReconnect) {
      return;
    }
    this.server = 1 - this.server;
    this.next = this.open(this.server, (ws, msg) => this.handle(ws, msg), (ws) => this.closed(ws));
  }

  send(msg) {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify(msg));
    }
  }

  stop() {
    this.autoReconnect = false;
    if (this.ws) {
      this.ws.terminate();
    }
    if (this.next) {
      this.next.terminate();
    }
  }
}

function guestHello(i) {
  return { type: 'hello', guestId: `guest${i}`, guestName: `Гость ${i}` };
}

// ------------------------------------------------------------ проверка

async function main() {
  if (useRedis) {
    await startWithRedis();
  } else {
    await startInProcess();
  }
  console.log(`Копии сервера: ${urls.join(', ')} (${useRedis ? 'Redis' : 'память'})`);

  // --- Вход через Telegram с подписью и с поддельной подписью.
  const authDate = String(Math.floor(Date.now() / 1000));
  const goodInit = signInitData(TOKEN, {
    user: JSON.stringify({ id: 42, first_name: 'Аня', photo_url: 'https://t.me/i/userpic/320/a.jpg' }),
    auth_date: authDate,
  });
  const tg = new Bot(0, { type: 'hello', initData: goodInit });
  const fake = new Bot(9, { type: 'hello', initData: goodInit.replace('42', '43') });
  tg.connect(0);
  fake.connect(1);
  await waitFor(() => fake.fatal !== null, 'отказ поддельной подписи');

  // --- Стол: Аня создаёт, 4 гостя входят по коду через разные копии сервера.
  tg.send({ type: 'create', tableName: 'Тест', smallBlind: 10, bigBlind: 20, startStack: 500, turnSeconds: 2 });
  await waitFor(() => tg.state !== null, 'стол создан');
  const code = tg.state.code;
  check(/^[A-Z2-9]{4}$/.test(code), `код стола из 4 символов: ${code}`);
  check(tg.state.isHost === true, 'создатель - хозяин');
  const me = tg.state.players.find((p) => p.id === 'tg42');
  check(me && me.avatar === 'api/avatar?u=tg42', 'аватарка из Telegram');

  const bots = [tg];
  for (let i = 1; i <= 4; i++) {
    const b = new Bot(i, guestHello(i));
    b.code = code.toLowerCase();
    b.connect(i % 2);
    bots.push(b);
  }
  await waitFor(() => tg.state.players.length === 5, '5 игроков за столом');

  const lost = new Bot(8, guestHello('lost'));
  lost.code = 'ZZZZ';
  lost.connect(1);
  await waitFor(() => lost.fatal !== null, 'стол ZZZZ не найден');

  // --- Игра.
  let seed = 3;
  const rnd = (n) => {
    seed = (seed * 1103515245 + 12345) % 2147483648;
    return seed % n;
  };
  let maxHand = 0;
  let lastChecked = -1;
  let checkChips = true;
  const gaps = [];
  let gapKey = '';
  let gapAt = Date.now();
  const play = (bot, s) => {
    maxHand = Math.max(maxHand, s.handNumber);
    if (process.env.GAPS && bot.index === 0) {
      const key = `${s.handNumber}:${s.stage}:${s.turnSeat}`;
      if (key !== gapKey) {
        gaps.push([Date.now() - gapAt, gapKey, s.players.map((p) => `${p.id}${p.connected ? '' : '(off)'}${p.mustReveal ? '(r)' : ''}`).join(' ')]);
        gapKey = key;
        gapAt = Date.now();
      }
    }
    if (bot.index === 0 && s.stage === 'handover' && s.handNumber !== lastChecked && checkChips) {
      lastChecked = s.handNumber;
      let sum = 0;
      let rebuys = 0;
      for (const p of s.players) {
        sum += p.stack;
        rebuys += p.rebuys;
      }
      check(s.players.length === 5, `5 игроков в раздаче ${s.handNumber}`);
      check(sum === (5 + rebuys) * 500, `фишки сходятся в раздаче ${s.handNumber}: ${sum}`);
    }
    const open = s.stage === 'handover' || s.stage === 'showdown';
    for (const p of s.players) {
      if (p.id !== s.you && p.cards.length > 0 && !open) {
        check(false, 'игрок видит чужие карты');
      }
      if (p.id === s.you && p.stack === 0 && !(p.inHand && s.stage !== 'handover')) {
        bot.send({ type: 'rebuy' });
      }
    }
    const mine = s.players.find((p) => p.id === s.you);
    if (s.stage === 'showdown' && mine && mine.mustReveal && bot.index !== 4 && rnd(10) < 7) {
      // Чаще открываем сами; гость 4 никогда не открывает - его карты должны открыться по времени.
      setTimeout(() => bot.send({ type: 'reveal' }), rnd(30));
    }
    if (s.stage === 'showdown') {
      for (const p of s.players) {
        if (p.id !== s.you && !p.revealed && p.cards.length > 0) {
          check(false, 'карты видны до того, как игрок их открыл');
        }
      }
    }
    if (rnd(40) === 0) {
      bot.send({ type: 'emote', e: rnd(8) });
    }
    const a = s.actions;
    if (a) {
      setTimeout(() => {
        const x = rnd(100);
        if (x < 15) {
          bot.send({ type: 'action', action: 'fold' });
        } else if (x < 60) {
          bot.send({ type: 'action', action: a.canCheck ? 'check' : 'call' });
        } else if (x < 92 && a.canRaise) {
          const amount = a.minRaiseTo + rnd(Math.max(1, Math.floor((a.maxRaiseTo - a.minRaiseTo) / 4) + 1));
          bot.send({ type: 'action', action: 'raise', amount });
        } else {
          bot.send({ type: 'action', action: 'allin' });
        }
      }, rnd(4));
    }
  };
  for (const b of bots) {
    b.onState = play;
  }
  tg.send({ type: 'start' });

  // Гость 3 то и дело теряет связь и возвращается через другую копию сервера.
  const reconnectTimer = setInterval(() => {
    const b = bots[3];
    if (b.autoReconnect) {
      b.ws.terminate();
    }
  }, 1500);
  // Гости 1 и 2 заранее переходят на новое подключение, как приложение.
  const handoffTimer = setInterval(() => {
    bots[1].handoff();
    bots[2].handoff();
  }, 2500);

  const started = Date.now();
  let secondWindowDone = false;
  while (maxHand < HANDS && Date.now() - started < 180000) {
    await sleep(100);
    // Гость 4 открывает стол во втором окне: первое окно должно закрыться.
    if (!secondWindowDone && maxHand >= HANDS / 3) {
      secondWindowDone = true;
      const first = bots[4];
      const second = new Bot(4, guestHello(4));
      second.code = code;
      second.onState = play;
      second.connect(1 - first.server);
      await waitFor(() => first.fatal !== null, 'первое окно закрылось');
      check(first.fatal === 'Вы открыли этот стол в другом окне', `сообщение первому окну: ${first.fatal}`);
      bots[4] = second;
    }
  }
  clearInterval(reconnectTimer);
  clearInterval(handoffTimer);
  if (process.env.GAPS) {
    gaps.sort((x, y) => y[0] - x[0]);
    console.log(gaps.slice(0, 5), 'последнее:', gapKey, Date.now() - gapAt, 'мс назад');
    const st = tg.state;
    console.log(st.stage, st.handNumber, 'paused', st.paused, 'started', st.gameStarted, 'turn', st.turnSeat,
      st.players.map((p) => `${p.id} st${p.stack} in${p.inHand} f${p.folded} out${p.sittingOut} c${p.connected} r${p.revealed}/${p.mustReveal}`));
    console.log(st.log.slice(-12));
  }
  check(maxHand >= HANDS, `сыграно раздач: ${maxHand}`);
  console.log(`Сыграно раздач: ${maxHand} за ${Math.round((Date.now() - started) / 1000)} с; ` +
    `переходов на новое подключение: ${bots[1].handoffs + bots[2].handoffs}, ` +
    `переподключений: ${bots.reduce((s, b) => s + b.reconnects, 0)}`);
  for (const b of bots) {
    check(b.fatal === null, `бот ${b.index} не получил ошибку: ${b.fatal}`);
  }

  // Дальше состав стола меняется - фишки по 5 игрокам больше не считаем.
  checkChips = false;
  tg.send({ type: 'pause' });
  await waitFor(() => tg.state.paused === true && tg.state.stage === 'handover', 'пауза после раздачи', 15000);

  // --- Отключение игрока видно остальным.
  const b1 = bots[1];
  b1.stop();
  await waitFor(() => tg.state.players.some((p) => p.id === 'g_guest1' && p.connected === false), 'гость 1 не в сети');

  // --- Копия сервера «умерла», не успев ничего сообщить: игрок всё равно станет «не в сети».
  const b3 = bots[3];
  b3.autoReconnect = false;
  if (b3.server === tg.server) {
    // Переводим гостя 3 на другую копию, чтобы «убить» не ту, где хозяин.
    b3.ws.terminate();
    await sleep(300);
    b3.autoReconnect = true;
    b3.connect(1 - tg.server);
    await waitFor(() => tg.state.players.some((p) => p.id === 'g_guest3' && p.connected), 'гость 3 вернулся');
    b3.autoReconnect = false;
  }
  for (const b of bots) {
    if (b !== b3 && b.server === b3.server && b.autoReconnect) {
      // Остальных уводим с этой копии.
      b.ws.terminate();
    }
  }
  await sleep(500);
  const deadServer = b3.server;
  await killServer(deadServer);
  await waitFor(
    () => tg.state.players.some((p) => p.id === 'g_guest3' && p.connected === false),
    'гость 3 «не в сети» после падения копии сервера',
    10000,
  );

  // --- Хозяин убирает гостя 2: он получает сообщение и не может сразу вернуться.
  const b2 = bots[2];
  tg.send({ type: 'kick', playerId: 'g_guest2' });
  await waitFor(() => b2.fatal !== null, 'гость 2 убран');
  check(b2.fatal === 'Хозяин убрал вас из-за стола', `сообщение убранному: ${b2.fatal}`);
  const again = new Bot(2, guestHello(2));
  again.code = code;
  again.connect(1 - deadServer);
  await waitFor(() => again.fatal !== null, 'убранный не может вернуться');

  // --- Хозяин уходит - хозяином становится другой.
  const b4 = bots[4];
  await leaveTable(tg, 'хозяин вышел');
  await waitFor(() => b4.state && !b4.state.players.some((p) => p.id === 'tg42') &&
    b4.state.log.some((line) => line.endsWith('теперь хозяин стола')), 'хозяин сменился', 10000);

  // --- Счёт фишек: всё, что на счетах и за столами, = стартовому счёту каждого аккаунта (бонусов не брали).
  await sleep(1500);
  const accs = await allAccounts();
  let total = 0;
  let wonSum = 0;
  let lostSum = 0;
  for (const acc of accs) {
    total += acc.balance;
    for (const entry of Object.values(acc.tables)) {
      total += entry.stack;
    }
    wonSum += acc.won;
    lostSum += acc.lost;
  }
  check(total === accs.length * START, `фишки на счетах сходятся: ${total} из ${accs.length * START}`);
  check(wonSum === lostSum, `выиграно = проиграно: ${wonSum} / ${lostSum}`);
  const host = accs.find((acc) => acc.id === 'tg42');
  check(host && host.hands >= HANDS / 3 && Object.keys(host.tables).length === 0,
    `статистика хозяина: ${host && host.hands} раздач, столы ${host && JSON.stringify(host.tables)}`);
  check(accs.some((acc) => acc.xp > 0), 'у кого-то выросло звание');
  console.log(`Аккаунтов: ${accs.length}, раздач у хозяина: ${host && host.hands}, ` +
    `побед: ${host && host.wins}, выиграно всеми: ${wonSum}`);

  if (useRedis) {
    const server = 1 - deadServer;
    const auth = { guestId: 'guest4', guestName: 'Гость 4' };
    const got = await postAccount(server, { auth, action: 'get' });
    check(got.ok && got.account.level.level >= 1 && got.account.stats.hands > 0, `аккаунт по HTTP: ${JSON.stringify(got).slice(0, 200)}`);
    const bonus = await postAccount(server, { auth, action: 'bonus' });
    check(!bonus.ok && bonus.error === 'Бонус ещё не готов', `бонус не раньше чем через 4 часа: ${bonus.error}`);
    const profile = await postAccount(server, { auth, action: 'profile', avatar: 'icon:3', frame: 'rank0' });
    check(profile.ok && profile.account.avatar === 'icon:3' && profile.account.frame === 'rank0', 'смена аватарки и рамки');
    const locked = await postAccount(server, { auth, action: 'profile', frame: 'rank5' });
    check(!locked.ok, 'рамка высокого ранга закрыта');
    const gold = await postAccount(server, { auth, action: 'profile', frame: 'gold' });
    check(!gold.ok, 'особая рамка закрыта без промокода');
    check(got.account.pid > 100000, `у игрока есть ID: ${got.account.pid}`);

    // --- Админка: без прав нельзя, с кодом администратора - можно.
    const admin = { guestId: 'guest1', guestName: 'Гость 1' };
    const denied = await postAccount(server, { auth: admin, action: 'promos' }, 'admin');
    check(!denied.ok, 'админка закрыта без прав');
    const wrong = await postAccount(server, { auth: admin, action: 'promo', code: 'wrong-code' });
    check(!wrong.ok && !wrong.account.isAdmin, 'неверный код не даёт прав');
    const made = await postAccount(server, { auth: admin, action: 'promo', code: ADMIN_CODE });
    check(made.ok && made.account.isAdmin, 'код администратора');
    const saved = await postAccount(server,
      { auth: admin, action: 'promoSave', code: 'test1', uses: 1, chips: 777, frames: ['halloween'], titles: ['dem'] }, 'admin');
    check(saved.ok, `промокод создан: ${saved.error}`);
    const before = (await postAccount(server, { auth, action: 'get' })).account.balance;
    const used = await postAccount(server, { auth, action: 'promo', code: 'TEST1' });
    check(used.ok && used.account.balance === before + 777 && used.account.frames.includes('halloween') &&
      used.account.titles.includes('dem'), `промокод сработал: ${JSON.stringify(used).slice(0, 200)}`);
    const gone = await postAccount(server, { auth: admin, action: 'promos' }, 'admin');
    check(gone.ok && gone.promos.length === 0, 'промокод на одно использование удалился');
    const dressed = await postAccount(server, { auth, action: 'profile', frame: 'halloween', title: 'dem' });
    check(dressed.ok && dressed.account.titleText === 'Тот самый дем', 'выданные рамка и приписка');
    const pid = got.account.pid;
    const gave = await postAccount(server, { auth: admin, action: 'chips', pid, amount: 5000 }, 'admin');
    check(gave.ok && gave.user.balance === before + 777 + 5000, 'админ выдал фишки');
    const lv = await postAccount(server, { auth: admin, action: 'level', pid, level: 50 }, 'admin');
    check(lv.ok && lv.user.level.level === 50, 'админ поставил уровень');
  }

  // --- Стол с ботами: хозяин добавляет двух ботов и играет с ними.
  const solo = new Bot(30, guestHello(30));
  // Одна копия сервера уже «убита» - переподключаемся всегда к живой.
  solo.connect = () => Bot.prototype.connect.call(solo, 1 - deadServer);
  solo.connect();
  await waitFor(() => solo.ws.readyState === WebSocket.OPEN, 'подключение хозяина стола с ботами');
  await sleep(300);
  solo.send({ type: 'create', tableName: 'С ботами', smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 5 });
  if (!(await waitFor(() => solo.state !== null, 'стол для ботов создан'))) {
    throw new Error('стол для ботов не создан');
  }
  solo.send({ type: 'addBot' });
  solo.send({ type: 'addBot' });
  await waitFor(() => solo.state.players.length === 3, 'два бота сели за стол');
  check(solo.state.players.filter((p) => p.bot).length === 2, 'боты отмечены');
  solo.onState = (bot, st) => {
    const mine = st.players.find((p) => p.id === st.you);
    if (st.stage === 'showdown' && mine && mine.mustReveal) {
      bot.send({ type: 'reveal' });
    }
    if (mine && mine.stack === 0 && st.stage === 'handover') {
      bot.send({ type: 'rebuy' });
    }
    if (st.actions) {
      bot.send({ type: 'action', action: st.actions.canCheck ? 'check' : 'call' });
    }
  };
  solo.send({ type: 'start' });
  await waitFor(() => solo.state.handNumber >= 6, 'с ботами сыграно 6 раздач', 60000);
  const botMoves = solo.state.log.filter((line) => /^Бот .+: (фолд|чек|колл|рейз|ставка|олл-ин)/.test(line)).length;
  check(botMoves > 0, `боты ходят сами: ${botMoves}`);
  await leaveTable(solo, 'хозяин стола с ботами вышел');
  await sleep(800);
  const accs2 = await allAccounts();
  check(!accs2.some((acc) => acc.id.startsWith('bot_')), 'у ботов нет аккаунтов');
  const soloAcc = accs2.find((acc) => acc.id === 'g_guest30');
  check(soloAcc && soloAcc.hands >= 5 && soloAcc.xp === 0 && Object.keys(soloAcc.tables).length === 0,
    `с ботами: раздачи считаются, звание не растёт: ${soloAcc && soloAcc.hands}, xp ${soloAcc && soloAcc.xp}`);
  solo.stop();

  for (const b of bots.concat([lost, fake, again])) {
    b.stop();
  }
  for (const child of children) {
    child.kill('SIGKILL');
  }
  for (const { hub, server } of hubs) {
    hub.close();
    server.close();
  }
  if (failures === 0) {
    console.log('САМОПРОВЕРКА ПРОЙДЕНА');
    process.exit(0);
  }
  console.log(`Ошибок: ${failures}`);
  process.exit(1);
}

main().catch((e) => {
  console.log(e.stack || e);
  for (const child of children) {
    child.kill('SIGKILL');
  }
  process.exit(1);
});
