// Публичные комнаты: список, полный стол с ботами, замена бота, зрители (до 3).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import WebSocket, { WebSocketServer } from 'ws';
import { applyDue, GameHub, listPublicRooms, scheduleTimers } from '../hub.js';
import { PokerTable } from '../engine.js';
import { MemoryStore } from '../store.js';

const PAUSES = { afterShowdown: 30, afterFold: 20, beforeFirstHand: 30, runout: 10, reveal: 300, botThinkMin: 10, botThinkMax: 30 };

async function startHub(pauses = {}) {
  const store = new MemoryStore();
  const hub = new GameHub({ store, botToken: '', allowGuests: true, pauses: { ...PAUSES, ...pauses }, startBalance: 1000000 });
  const server = http.createServer();
  const wss = new WebSocketServer({ server });
  wss.on('connection', (ws) => hub.handleSocket(ws));
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const url = `ws://127.0.0.1:${server.address().port}/api/ws`;
  return {
    store,
    hub,
    url,
    close: () => {
      hub.close();
      wss.close();
      server.close();
    },
  };
}

// Простой клиент: помнит последнее состояние и все сообщения.
function client(url, id) {
  const ws = new WebSocket(url);
  const c = { ws, id, state: null, messages: [] };
  c.ready = new Promise((resolve) => {
    ws.on('open', () => {
      ws.send(JSON.stringify({ type: 'hello', guestId: id, guestName: id }));
      setTimeout(resolve, 150);
    });
  });
  ws.on('message', (data) => {
    const m = JSON.parse(data.toString());
    c.messages.push(m);
    if (m.type === 'state') {
      c.state = m;
      if (c.autoplay && m.actions) {
        ws.send(JSON.stringify({ type: 'action', action: m.actions.canCheck ? 'check' : 'call' }));
      }
      const me = m.players.find((p) => p.id === m.you);
      if (c.autoplay && m.stage === 'showdown' && me && me.mustReveal) {
        ws.send(JSON.stringify({ type: 'reveal' }));
      }
      if (c.autoplay && me && m.rebuyMsLeft > 0 && c.rebuyHand !== m.handNumber) {
        c.rebuyHand = m.handNumber; // проигрался - докупает сразу
        ws.send(JSON.stringify({ type: 'rebuy' }));
      }
    }
  });
  c.send = (msg) => ws.send(JSON.stringify(msg));
  c.last = (type) => c.messages.filter((m) => m.type === type).pop();
  return c;
}

async function waitFor(fn, what, ms = 8000) {
  const start = Date.now();
  while (Date.now() - start < ms) {
    if (fn()) {
      return;
    }
    await new Promise((r) => setTimeout(r, 25));
  }
  throw new Error(`не дождались: ${what}`);
}

test('публичная комната: замена бота, зрители, список', async () => {
  const env = await startHub();
  try {
    const host = client(env.url, 'host');
    await host.ready;
    host.send({ type: 'create', tableName: 'Публичный', smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 10, public: true });
    await waitFor(() => host.state, 'стол создан');
    const code = host.state.code;
    assert.equal(host.state.public, true);
    // Частный стол в список не попадает.
    const other = client(env.url, 'other');
    await other.ready;
    other.send({ type: 'create', tableName: 'Частный', smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 10 });
    await waitFor(() => other.state, 'частный стол');
    for (let i = 0; i < 7; i++) {
      host.send({ type: 'addBot' });
    }
    await waitFor(() => host.state.players.length === 8, '7 ботов');
    let rooms = await listPublicRooms(env.store);
    assert.equal(rooms.length, 1);
    assert.equal(rooms[0].code, code);
    assert.equal(rooms[0].bots, 7);

    // Полный стол: сначала спросят, что делать.
    const b = client(env.url, 'b');
    await b.ready;
    b.send({ type: 'join', code });
    await waitFor(() => b.last('full'), 'ответ «мест нет»');
    assert.equal(b.last('full').bots, 7);
    // Замена бота до начала игры - сразу за стол.
    b.send({ type: 'join', code, mode: 'replace' });
    await waitFor(() => b.state && b.state.players.some((p) => p.id === 'g_b'), 'b сел вместо бота');
    assert.equal(b.state.players.length, 8);
    assert.equal(b.state.players.filter((p) => p.bot).length, 6);

    // Зрители: трое могут, четвёртый - нет.
    const watchers = [];
    for (const id of ['w1', 'w2', 'w3']) {
      const w = client(env.url, id);
      await w.ready;
      w.send({ type: 'join', code, mode: 'watch' });
      await waitFor(() => w.state && w.state.watching, `${id} смотрит`);
      watchers.push(w);
    }
    const w4 = client(env.url, 'w4');
    await w4.ready;
    w4.send({ type: 'join', code, mode: 'watch' });
    await waitFor(() => w4.last('fatal'), 'четвёртому зрителю отказ');
    assert.match(w4.last('fatal').message, /зрител/);
    assert.equal(host.state.watchers.length, 3);
    // Зритель не видит чужих карт.
    host.autoplay = true;
    b.autoplay = true;
    host.send({ type: 'start' });
    await waitFor(() => watchers[0].state.handNumber >= 1 && watchers[0].state.stage !== 'waiting', 'раздача идёт');
    assert.ok(watchers[0].state.players.every((p) => p.cards.length === 0 || p.revealed || watchers[0].state.stage === 'handover'));

    // Зритель заменяет бота посреди раздачи - сядет со следующей.
    watchers[0].send({ type: 'join', code, mode: 'replace' });
    try {
      // На медленной машине раздача с восемью игроками может идти дольше.
      await waitFor(() => watchers[0].state && watchers[0].state.players.some((p) => p.id === 'g_w1'), 'w1 сел со следующей раздачи', 30000);
    } catch (e) {
      const s = host.state;
      console.log('СОСТОЯНИЕ', s.stage, s.handNumber, JSON.stringify(s.players.map((p) => [p.id, p.stack, p.inHand, p.folded])), s.log.slice(-12));
      throw e;
    }
    await waitFor(() => !watchers[0].state.watching, 'w1 больше не зритель');

    // 8 человек? Нет - пока 3 человека и боты: комната в списке.
    rooms = await listPublicRooms(env.store);
    assert.equal(rooms[0].humans, 3);

    // Зритель ушёл - место зрителя освободилось.
    watchers[1].send({ type: 'leave' });
    await waitFor(() => host.state.watchers.length === 1, 'зритель ушёл');
    for (const c of [host, other, b, w4, ...watchers]) {
      c.ws.close();
    }
  } finally {
    env.close();
  }
});

test('стол из 8 человек и 3 зрителей не виден в списке', async () => {
  const env = await startHub();
  try {
    const people = [];
    const host = client(env.url, 'p0');
    await host.ready;
    host.send({ type: 'create', tableName: 'Полный', smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 10, public: true });
    await waitFor(() => host.state, 'стол');
    const code = host.state.code;
    people.push(host);
    for (let i = 1; i < 8; i++) {
      const p = client(env.url, `p${i}`);
      await p.ready;
      p.send({ type: 'join', code });
      await waitFor(() => p.state, `p${i} сел`);
      people.push(p);
    }
    for (let i = 0; i < 2; i++) {
      const w = client(env.url, `v${i}`);
      await w.ready;
      w.send({ type: 'join', code, mode: 'watch' });
      await waitFor(() => w.state, `v${i} смотрит`);
      people.push(w);
    }
    assert.equal((await listPublicRooms(env.store)).length, 1); // ещё можно посмотреть
    const last = client(env.url, 'v2');
    await last.ready;
    last.send({ type: 'join', code, mode: 'watch' });
    await waitFor(() => last.state, 'третий зритель');
    people.push(last);
    assert.equal((await listPublicRooms(env.store)).length, 0); // 8 + 3 - комнаты нет в списке
    last.send({ type: 'leave' });
    await waitFor(() => host.state.watchers.length === 2, 'зритель ушёл');
    assert.equal((await listPublicRooms(env.store)).length, 1); // место освободилось
    for (const c of people) {
      c.ws.close();
    }
  } finally {
    env.close();
  }
});

// Стол в базе для проверок таймеров без сервера.
function tableDoc(stacks, now) {
  const table = new PokerTable({ smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 10 });
  table.nameTakeover = false;
  const live = {};
  for (const [id, stack] of Object.entries(stacks)) {
    table.addPlayer(id, id, stack);
    live[id] = `conn_${id}`;
  }
  table.gameStarted = true;
  table.stage = 'handover';
  table.handNumber = 3;
  const doc = { code: 'TEST', tableName: 'Т', hostId: Object.keys(stacks)[0], table, live, kicked: {}, watchers: {}, pending: [], rebuyUntil: {}, turnKey: '', turnDeadline: 0, runoutAt: 0, nextHandAt: 0, revealAt: 0 };
  scheduleTimers(doc, now, { ...PAUSES, afterFold: 1000, rebuy: 10000 });
  return doc;
}

test('кончились фишки: 10 секунд на докупку, раздача ждёт', () => {
  const pauses = { ...PAUSES, afterFold: 1000, rebuy: 10000 };
  const now = 1000000;
  const doc = tableDoc({ a: 1000, b: 0, c: 500 }, now);
  assert.equal(doc.rebuyUntil.b, now + 10000);
  assert.equal(doc.rebuyUntil.a, undefined);
  assert.equal(doc.nextHandAt, now + 1000);
  // Пришло время раздачи, а b ещё решает - ждём его.
  applyDue(doc, now + 1000);
  scheduleTimers(doc, now + 1000, pauses);
  assert.equal(doc.table.stage, 'handover');
  assert.equal(doc.nextHandAt, now + 10050);
  // Докупил на 4-й секунде - раздача почти сразу.
  doc.table.rebuy('b', 1000);
  scheduleTimers(doc, now + 4000, pauses);
  assert.deepEqual(doc.rebuyUntil, {});
  assert.equal(doc.nextHandAt, now + 4800);
  applyDue(doc, now + 4800);
  assert.equal(doc.table.stage, 'preflop');
});

test('не докупил за 10 секунд - становится зрителем, хозяин передаётся', () => {
  const pauses = { ...PAUSES, afterFold: 1000, rebuy: 10000 };
  const now = 2000000;
  const doc = tableDoc({ a: 0, b: 1000 }, now);
  assert.equal(doc.rebuyUntil.a, now + 10000);
  // Вдвоём, один без фишек: раздача ждёт его решения.
  assert.equal(doc.nextHandAt, now + 1000);
  applyDue(doc, now + 1000);
  scheduleTimers(doc, now + 1000, pauses);
  applyDue(doc, now + 10000);
  scheduleTimers(doc, now + 10000, pauses);
  assert.equal(doc.table.playerById('a'), null);
  assert.equal(doc.watchers.a.conn, 'conn_a');
  assert.equal(doc.watchers.a.busted, true);
  assert.equal(doc.live.a, undefined);
  assert.equal(doc.hostId, 'b');
  assert.deepEqual(doc.rebuyUntil, {});
  assert.equal(doc.nextHandAt, 0); // один за столом - раздачи нет
  // Боты не ждут: проигравшийся бот докупает сам.
  const doc2 = tableDoc({ h: 1000, x: 0 }, now);
  doc2.table.playerById('x').bot = { tight: 0.5, aggro: 0.5, bluff: 0.1 };
  scheduleTimers(doc2, now, pauses);
  assert.deepEqual(doc2.rebuyUntil, {});
});

test('докупка за столом: таймер, зритель, снова за стол', async () => {
  const env = await startHub({ rebuy: 700 });
  try {
    const host = client(env.url, 'h');
    await host.ready;
    host.send({ type: 'create', tableName: 'Докупка', smallBlind: 10, bigBlind: 20, startStack: 1000, turnSeconds: 10 });
    await waitFor(() => host.state, 'стол');
    const code = host.state.code;
    const g = client(env.url, 'g');
    await g.ready;
    g.send({ type: 'join', code });
    await waitFor(() => g.state && g.state.players.length === 2, 'g сел');
    const zero = (id) => env.hub.mutate(code, (doc) => {
      doc.table.playerById(id).stack = 0;
      return {};
    });

    // У g кончились фишки - видно время на докупку, у него и у других.
    await zero('g_g');
    await waitFor(() => g.state.rebuyMsLeft > 0, 'время на докупку');
    assert.equal(g.state.rebuySeconds, 1);
    assert.ok(host.state.rebuying.g_g > 0);
    // Не докупил - смотрит игру.
    await waitFor(() => g.state.watching === true, 'g стал зрителем', 3000);
    assert.equal(g.state.bustedOut, true);
    assert.equal(g.state.players.length, 1);
    assert.deepEqual(host.state.watchers, ['g']);
    assert.ok(host.state.log.some((l) => l.includes('не докупил')));
    // Снова за стол - со стартовыми фишками со счёта.
    g.send({ type: 'join', code, mode: 'seat' });
    await waitFor(() => g.state && !g.state.watching && g.state.players.some((p) => p.id === 'g_g' && p.stack === 1000), 'g снова за столом');

    // Хозяин докупает вовремя - остаётся за столом.
    await zero('g_h');
    await waitFor(() => host.state.rebuyMsLeft > 0, 'время у хозяина');
    host.send({ type: 'rebuy' });
    await waitFor(() => host.state.rebuyMsLeft === 0 && host.state.players.find((p) => p.id === 'g_h').stack === 1000, 'хозяин докупил');
    await new Promise((r) => setTimeout(r, 1000));
    assert.equal(host.state.watching, false);
    assert.equal(host.state.players.length, 2);

    // Сам решил смотреть - сразу зритель; с фишками так нельзя.
    host.send({ type: 'spectate' });
    await waitFor(() => host.last('error'), 'с фишками смотреть нельзя');
    await zero('g_g');
    await waitFor(() => g.state.rebuyMsLeft > 0, 'снова без фишек');
    g.send({ type: 'spectate' });
    await waitFor(() => g.state.watching === true, 'g смотрит по своему желанию');
    assert.ok(host.state.log.some((l) => l.includes('встаёт из-за стола')));

    // Хозяин проигрался и не докупил - управление у другого игрока.
    g.send({ type: 'join', code, mode: 'seat' });
    await waitFor(() => g.state && !g.state.watching && g.state.players.length === 2, 'g вернулся');
    await zero('g_h');
    await waitFor(() => host.state.watching === true, 'хозяин стал зрителем', 3000);
    await waitFor(() => g.state.isHost === true, 'хозяин теперь g');
    for (const c of [host, g]) {
      c.ws.close();
    }
  } finally {
    env.close();
  }
});
