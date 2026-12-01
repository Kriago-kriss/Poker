// Самопроверка сервера, как на Vercel: ДВЕ копии сервера и общая база.
// Боты садятся за стол через разные копии, постоянно переподключаются (в том числе
// заранее, как приложение раз в несколько минут), открывают второе окно, вылетают.
// Проверяем, что фишки не теряются, чужие карты не видны и игра не зависает.
//
// Запуск:  node backend/test/selftest.mjs            - две копии в одном процессе, база в памяти
//          node backend/test/selftest.mjs --redis    - две копии-процесса и настоящий redis-server
import { spawn } from 'node:child_process';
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

let failures = 0;
function check(ok, what) {
  if (!ok) {
    failures++;
    console.log(`ОШИБКА: ${what}`);
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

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

async function startInProcess() {
  const store = new MemoryStore();
  for (let i = 0; i < 2; i++) {
    const hub = new GameHub({
      store,
      botToken: TOKEN,
      allowGuests: true,
      pauses: { afterShowdown: 20, afterFold: 10, beforeFirstHand: 30, runout: 10 },
      maxConnectionMs: 4000,
      heartbeatMs: 500,
      staleMs: 2500,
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
  const redisPort = 6390 + Math.floor(Math.random() * 100);
  spawnLogged('redis-server', ['--port', String(redisPort), '--save', '', '--appendonly', 'no'], {}, 'redis');
  await sleep(400);
  const base = 8300 + Math.floor(Math.random() * 300);
  for (let i = 0; i < 2; i++) {
    spawnLogged('node', [path.join(here, '..', 'local_server.js')], {
      PORT: String(base + i),
      REDIS_URL: `redis://127.0.0.1:${redisPort}`,
      BOT_TOKEN: TOKEN,
      TEST_FAST: '1',
      MAX_CONNECTION_MS: '4000',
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
  const play = (bot, s) => {
    maxHand = Math.max(maxHand, s.handNumber);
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
    const open = s.stage === 'handover' || s.runout === true;
    for (const p of s.players) {
      if (p.id !== s.you && p.cards.length > 0 && !open) {
        check(false, 'игрок видит чужие карты');
      }
      if (p.id === s.you && p.stack === 0 && !(p.inHand && s.stage !== 'handover')) {
        bot.send({ type: 'rebuy' });
      }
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
  tg.send({ type: 'leave' });
  await waitFor(() => tg.left, 'хозяин вышел');
  await waitFor(() => b4.state && !b4.state.players.some((p) => p.id === 'tg42') &&
    b4.state.log.some((line) => line.endsWith('теперь хозяин стола')), 'хозяин сменился', 10000);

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
