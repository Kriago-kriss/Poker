// Общая память для всех копий сервера.
// На Vercel игроки одного стола могут попасть на разные копии функции, поэтому стол
// хранится в Redis, а об изменениях копии узнают через подписку (pub/sub).
// Для проверок на компьютере есть MemoryStore - то же самое в памяти одного процесса.
import { EventEmitter } from 'node:events';
import Redis from 'ioredis';

const ROOM_TTL_MS = 60 * 60 * 1000; // стол без игроков живёт час

function roomKey(code) {
  return `poker:room:${code}`;
}

function seenKey(code) {
  return `poker:seen:${code}`;
}

// Значение стола в базе: "версия|json". Версия растёт на 1 при каждом изменении.
function splitValue(value) {
  const bar = value.indexOf('|');
  return { v: Number.parseInt(value.substring(0, bar), 10), text: value.substring(bar + 1) };
}

// Записать документ (стол, аккаунт), только если в базе всё ещё ожидаемая версия,
// и оповестить подписчиков. ARGV: ожидаемая версия, json, время жизни (мс, 0 - вечно), канал ('' - без оповещения).
const CAS_SCRIPT = `
local cur = redis.call('GET', KEYS[1])
local v = 0
if cur then
  v = tonumber(string.sub(cur, 1, string.find(cur, '|', 1, true) - 1))
end
if v ~= tonumber(ARGV[1]) then
  if cur then return {0, cur} end
  return {0, ''}
end
local value = (v + 1) .. '|' .. ARGV[2]
if tonumber(ARGV[3]) > 0 then
  redis.call('SET', KEYS[1], value, 'PX', ARGV[3])
else
  redis.call('SET', KEYS[1], value)
end
if ARGV[4] ~= '' then
  redis.call('PUBLISH', ARGV[4], value)
end
return {1, v + 1}
`;

export class RedisStore {
  constructor(url) {
    const options = {
      // Подключаемся при первой команде, а не при запуске копии сервера: Vercel может
      // «заморозить» копию сразу после запуска, и начатое подключение протухнет.
      lazyConnect: true,
      connectTimeout: 5000,
      // Команда не может висеть вечно: лучше ошибка и повтор, чем вечное «Подключаемся…».
      commandTimeout: 6000,
      maxRetriesPerRequest: 2,
      keepAlive: 10000,
      retryStrategy: (times) => Math.min(times * 200, 2000),
      enableAutoPipelining: true,
    };
    this.url = url;
    this.options = options;
    this.cmd = new Redis(url, options);
    this.cmd.on('error', (e) => console.log(`Redis: ${e.message}`));
    this.cmd.defineCommand('pokerCas', { numberOfKeys: 1, lua: CAS_SCRIPT });
    this.sub = null;
    this.handlers = new Map(); // канал -> набор обработчиков
  }

  subscriber() {
    if (this.sub === null) {
      this.sub = new Redis(this.url, this.options);
      this.sub.on('error', (e) => console.log(`Redis (подписка): ${e.message}`));
      this.sub.on('message', (channel, message) => {
        const set = this.handlers.get(channel);
        if (!set) {
          return;
        }
        const { v, text } = splitValue(message);
        for (const handler of set) {
          handler(v, text);
        }
      });
    }
    return this.sub;
  }

  async getDoc(key) {
    const value = await this.cmd.get(key);
    return value ? splitValue(value) : null;
  }

  async casDoc(key, expectedVersion, text, ttlMs = 0, channel = '') {
    const r = await this.cmd.pokerCas(key, expectedVersion, text, ttlMs, channel);
    if (Number(r[0]) === 1) {
      return { ok: true, v: Number(r[1]) };
    }
    if (!r[1]) {
      return { ok: false, v: 0, text: null };
    }
    const cur = splitValue(r[1]);
    return { ok: false, v: cur.v, text: cur.text };
  }

  async roomExists(code) {
    return (await this.cmd.exists(roomKey(code))) === 1;
  }

  async getRoom(code) {
    return this.getDoc(roomKey(code));
  }

  async casRoom(code, expectedVersion, text) {
    return this.casDoc(roomKey(code), expectedVersion, text, ROOM_TTL_MS, roomKey(code));
  }

  async subscribe(code, handler) {
    const channel = roomKey(code);
    let set = this.handlers.get(channel);
    if (!set) {
      set = new Set();
      this.handlers.set(channel, set);
      await this.subscriber().subscribe(channel);
    }
    set.add(handler);
  }

  async unsubscribe(code, handler) {
    const channel = roomKey(code);
    const set = this.handlers.get(channel);
    if (!set) {
      return;
    }
    set.delete(handler);
    if (set.size === 0) {
      this.handlers.delete(channel);
      await this.subscriber().unsubscribe(channel);
    }
  }

  // Отметить, что игроки на связи, продлить жизнь стола и получить свежую копию.
  async heartbeat(code, userIds, nowMs) {
    const pipe = this.cmd.multi();
    if (userIds.length > 0) {
      const args = [];
      for (const id of userIds) {
        args.push(nowMs, id);
      }
      pipe.zadd(seenKey(code), ...args);
    }
    pipe.zrange(seenKey(code), 0, -1, 'WITHSCORES');
    pipe.pexpire(seenKey(code), ROOM_TTL_MS);
    pipe.pexpire(roomKey(code), ROOM_TTL_MS);
    pipe.get(roomKey(code));
    const results = await pipe.exec();
    const offset = userIds.length > 0 ? 1 : 0;
    const flat = results[offset][1] || [];
    const seen = {};
    for (let i = 0; i + 1 < flat.length; i += 2) {
      seen[flat[i]] = Number(flat[i + 1]);
    }
    const value = results[offset + 3][1];
    return { seen, room: value ? splitValue(value) : null };
  }

  async touchSeen(code, userId, nowMs) {
    await this.cmd.zadd(seenKey(code), nowMs, userId);
  }

  async get(key) {
    return this.cmd.get(key);
  }

  // ttlMs = 0 - хранить всегда.
  async set(key, value, ttlMs = 0) {
    if (ttlMs > 0) {
      await this.cmd.set(key, value, 'PX', ttlMs);
    } else {
      await this.cmd.set(key, value);
    }
  }

  // ttlMs = 0 - без срока.
  async setNX(key, value, ttlMs = 0) {
    const r = ttlMs > 0 ? await this.cmd.set(key, value, 'PX', ttlMs, 'NX') : await this.cmd.set(key, value, 'NX');
    return r === 'OK';
  }

  async del(key) {
    await this.cmd.del(key);
  }

  async incr(key) {
    return Number(await this.cmd.incr(key));
  }

  // Все ключи с таким началом (для админки: список игроков и промокодов).
  async keys(prefix) {
    const result = [];
    let cursor = '0';
    do {
      const [next, batch] = await this.cmd.scan(cursor, 'MATCH', `${prefix}*`, 'COUNT', 500);
      cursor = next;
      result.push(...batch);
    } while (cursor !== '0');
    return Array.from(new Set(result));
  }

  async ping() {
    return this.cmd.ping();
  }

  // Для /api/health: сколько подключений к базе сейчас открыто.
  async clientsInfo() {
    const info = await this.cmd.info('clients');
    const read = (name) => {
      const m = info.match(new RegExp(`${name}:(\\d+)`));
      return m ? Number(m[1]) : null;
    };
    let host = '';
    try {
      const u = new URL(this.url);
      host = u.hostname.split('.').slice(-3).join('.');
      host = `${u.protocol.replace(':', '')}://…${host}`;
    } catch (e) {
      host = '?';
    }
    return { host, connectedClients: read('connected_clients'), maxClients: read('maxclients') };
  }

  async close() {
    this.cmd.disconnect();
    if (this.sub) {
      this.sub.disconnect();
    }
  }
}

// То же самое без Redis: для запуска на компьютере и для проверок.
export class MemoryStore {
  constructor() {
    this.values = new Map(); // ключ -> { value, expiresAt }
    this.seen = new Map(); // код -> Map(id -> время)
    this.events = new EventEmitter();
    this.events.setMaxListeners(0);
  }

  read(key) {
    const item = this.values.get(key);
    if (!item) {
      return null;
    }
    if (item.expiresAt && item.expiresAt < Date.now()) {
      this.values.delete(key);
      return null;
    }
    return item.value;
  }

  write(key, value, ttlMs) {
    this.values.set(key, { value, expiresAt: ttlMs ? Date.now() + ttlMs : 0 });
  }

  async getDoc(key) {
    const value = this.read(key);
    return value ? splitValue(value) : null;
  }

  async casDoc(key, expectedVersion, text, ttlMs = 0, channel = '') {
    const cur = this.read(key);
    const v = cur ? splitValue(cur).v : 0;
    if (v !== expectedVersion) {
      return cur ? { ok: false, ...splitValue(cur) } : { ok: false, v: 0, text: null };
    }
    const value = `${v + 1}|${text}`;
    this.write(key, value, ttlMs);
    if (channel) {
      // Как в Redis: подписчики получают сообщение чуть позже.
      setImmediate(() => this.events.emit(channel, value));
    }
    return { ok: true, v: v + 1 };
  }

  async getRoom(code) {
    return this.getDoc(roomKey(code));
  }

  async casRoom(code, expectedVersion, text) {
    return this.casDoc(roomKey(code), expectedVersion, text, ROOM_TTL_MS, roomKey(code));
  }

  async roomExists(code) {
    return this.read(roomKey(code)) !== null;
  }

  async subscribe(code, handler) {
    const wrapped = (value) => {
      const { v, text } = splitValue(value);
      handler(v, text);
    };
    handler.memoryWrapper = wrapped;
    this.events.on(roomKey(code), wrapped);
  }

  async unsubscribe(code, handler) {
    if (handler.memoryWrapper) {
      this.events.off(roomKey(code), handler.memoryWrapper);
    }
  }

  async heartbeat(code, userIds, nowMs) {
    let map = this.seen.get(code);
    if (!map) {
      map = new Map();
      this.seen.set(code, map);
    }
    for (const id of userIds) {
      map.set(id, nowMs);
    }
    const value = this.read(roomKey(code));
    if (value) {
      this.write(roomKey(code), value, ROOM_TTL_MS);
    }
    return { seen: Object.fromEntries(map), room: value ? splitValue(value) : null };
  }

  async touchSeen(code, userId, nowMs) {
    await this.heartbeat(code, [userId], nowMs);
  }

  async get(key) {
    return this.read(key);
  }

  async set(key, value, ttlMs = 0) {
    this.write(key, value, ttlMs);
  }

  async setNX(key, value, ttlMs = 0) {
    if (this.read(key) !== null) {
      return false;
    }
    this.write(key, value, ttlMs);
    return true;
  }

  async del(key) {
    this.values.delete(key);
  }

  async incr(key) {
    const value = Number(this.read(key) || 0) + 1;
    this.write(key, String(value), 0);
    return value;
  }

  async keys(prefix) {
    return Array.from(this.values.keys()).filter((key) => key.startsWith(prefix) && this.read(key) !== null);
  }

  async ping() {
    return 'PONG';
  }

  async clientsInfo() {
    return { host: 'memory', connectedClients: null, maxClients: null };
  }

  async close() {}
}

// Redis, если он подключён к проекту (REDIS_URL или KV_URL), иначе память процесса.
let sharedStore = null;

export function storeFromEnv() {
  if (sharedStore === null) {
    const url = String(process.env.REDIS_URL || process.env.KV_URL || '').trim();
    sharedStore = url ? new RedisStore(url) : new MemoryStore();
  }
  return sharedStore;
}
