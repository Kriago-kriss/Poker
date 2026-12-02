// Публичные комнаты: список, полный стол с ботами, замена бота, зрители (до 3).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import WebSocket, { WebSocketServer } from 'ws';
import { GameHub, listPublicRooms } from '../hub.js';
import { MemoryStore } from '../store.js';

const PAUSES = { afterShowdown: 30, afterFold: 20, beforeFirstHand: 30, runout: 10, reveal: 300, botThinkMin: 10, botThinkMax: 30 };

async function startHub() {
  const store = new MemoryStore();
  const hub = new GameHub({ store, botToken: '', allowGuests: true, pauses: PAUSES, startBalance: 1000000 });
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
    await waitFor(() => watchers[0].state && watchers[0].state.players.some((p) => p.id === 'g_w1'), 'w1 сел со следующей раздачи', 15000);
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
