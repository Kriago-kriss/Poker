// Обработчики обычных запросов (не WebSocket). Используются и на Vercel (папка api/),
// и в local_server.js на компьютере.
import { Accounts, photoKey, publicAccount } from './accounts.js';
import { adminAction } from './admin.js';
import { mediaKey, publicCatalog } from './catalog.js';
import { authenticate, listPublicRooms, loadAccount, roomHasPlayerFn } from './hub.js';
import { News } from './news.js';
import { Shop } from './shop.js';
import { storeFromEnv } from './store.js';
import {
  botTokenFromEnv,
  handleBotUpdate,
  publicUrlFromEnv,
  setupBot,
  webhookSecret,
} from './telegram.js';

function sendJson(res, status, data, cache = 'no-store') {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', cache);
  res.end(JSON.stringify(data));
}

async function readBody(req) {
  if (req.body !== undefined) {
    return typeof req.body === 'string' ? JSON.parse(req.body) : req.body;
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 1024 * 1024) {
      throw new Error('слишком большое сообщение');
    }
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
}

function sendImage(res, stored) {
  const sep = stored ? stored.indexOf(':') : -1;
  if (sep < 0) {
    return false;
  }
  res.statusCode = 200;
  res.setHeader('Content-Type', `image/${stored.substring(0, sep)}`);
  // У каждой версии свой адрес, поэтому картинку можно кешировать надолго.
  res.setHeader('Cache-Control', 'public, max-age=31536000, s-maxage=31536000, immutable');
  res.end(Buffer.from(stored.substring(sep + 1), 'base64'));
  return true;
}

// Картинки: /api/avatar?u=tg123 - фото из Telegram, /api/avatar?u=tg123&p=ver - своё фото,
// /api/avatar?m=ID&p=ver - аватарка или рамка из каталога администратора.
export async function avatarHandler(req, res) {
  const url = new URL(req.url, 'http://localhost');
  const mediaId = (url.searchParams.get('m') || '').replace(/[^a-zA-Z0-9_]/g, '').substring(0, 40);
  if (mediaId) {
    if (!sendImage(res, await storeFromEnv().get(mediaKey(mediaId)))) {
      res.statusCode = 404;
      res.setHeader('Cache-Control', 'public, max-age=60');
      res.end();
    }
    return;
  }
  const userId = (url.searchParams.get('u') || '').replace(/[^a-zA-Z0-9_]/g, '').substring(0, 40);
  const notFound = () => {
    res.statusCode = 404;
    res.setHeader('Cache-Control', 'public, max-age=60');
    res.end();
  };
  if (userId === '') {
    notFound();
    return;
  }
  if (url.searchParams.get('p')) {
    if (!sendImage(res, await storeFromEnv().get(photoKey(userId)))) {
      notFound();
    }
    return;
  }
  const photoUrl = await storeFromEnv().get(`poker:avatar:${userId}`);
  if (!photoUrl) {
    notFound();
    return;
  }
  try {
    const response = await fetch(photoUrl, { signal: AbortSignal.timeout(8000) });
    if (!response.ok) {
      notFound();
      return;
    }
    const bytes = Buffer.from(await response.arrayBuffer());
    if (bytes.length > 512 * 1024) {
      notFound();
      return;
    }
    res.statusCode = 200;
    res.setHeader('Content-Type', response.headers.get('content-type') || 'image/jpeg');
    // Картинку запоминает CDN Vercel, функция почти не вызывается.
    res.setHeader('Cache-Control', 'public, max-age=3600, s-maxage=86400');
    res.end(bytes);
  } catch (e) {
    notFound();
  }
}

// Сообщения для бота от Telegram.
export async function telegramHandler(req, res) {
  const token = botTokenFromEnv();
  if (req.method !== 'POST') {
    sendJson(res, 200, { ok: true });
    return;
  }
  if (token === '' || req.headers['x-telegram-bot-api-secret-token'] !== webhookSecret(token)) {
    sendJson(res, 403, { ok: false });
    return;
  }
  try {
    const update = await readBody(req);
    const store = storeFromEnv();
    await handleBotUpdate(token, publicUrlFromEnv(), update, (code) => store.roomExists(code));
  } catch (e) {
    console.log(`Бот: ${e.message}`);
  }
  sendJson(res, 200, { ok: true });
}

// Настроить бота вручную: открыть /api/setup в браузере.
export async function setupHandler(req, res) {
  const token = botTokenFromEnv();
  if (token === '') {
    sendJson(res, 200, { ok: false, message: 'Переменная BOT_TOKEN не задана в настройках проекта' });
    return;
  }
  const store = storeFromEnv();
  if (!(await store.setNX('poker:bot:setup-lock', '1', 20 * 1000))) {
    sendJson(res, 200, { ok: false, message: 'Настройка уже идёт, обновите страницу через 20 секунд' });
    return;
  }
  const publicUrl = publicUrlFromEnv();
  const report = await setupBot(token, publicUrl);
  if (report.bot) {
    await store.set('poker:bot:username', report.bot, 6 * 3600 * 1000);
  }
  sendJson(res, 200, { ok: report.webhook && report.menuButton, publicUrl, ...report });
}

// Проверка, что всё на месте: /api/health
export async function healthHandler(req, res) {
  const store = storeFromEnv();
  let started = Date.now();
  let database = 'нет связи';
  try {
    await store.ping();
    // Второй раз - уже без установки соединения, это и есть задержка до базы.
    started = Date.now();
    await store.ping();
    database = 'ok';
  } catch (e) {
    database = `ошибка: ${e.message}`;
  }
  const pingMs = Date.now() - started;
  let clients = null;
  try {
    clients = await store.clientsInfo();
  } catch (e) {
    clients = { error: e.message };
  }
  sendJson(res, 200, {
    ok: database === 'ok',
    region: process.env.VERCEL_REGION || 'local',
    storage: store.constructor.name === 'RedisStore' ? 'redis' : 'memory',
    database,
    databasePingMs: pingMs,
    databaseClients: clients,
    botToken: botTokenFromEnv() !== '',
    publicUrl: publicUrlFromEnv(),
  });
}

async function readAuthed(req, res) {
  if (req.method !== 'POST') {
    sendJson(res, 405, { ok: false, error: 'Нужен POST' });
    return null;
  }
  let body;
  try {
    body = await readBody(req);
  } catch (e) {
    sendJson(res, 400, { ok: false, error: 'Неверный запрос' });
    return null;
  }
  const auth = authenticate(body.auth || {}, botTokenFromEnv(), process.env.ALLOW_GUESTS !== '0');
  if (auth.error) {
    sendJson(res, 200, { ok: false, error: auth.error });
    return null;
  }
  const store = storeFromEnv();
  const accounts = new Accounts(store);
  await loadAccount(store, accounts, auth);
  return { body, auth, store, accounts };
}

// Аккаунт игрока: POST /api/account { auth: { initData } | { guestId, guestName }, action, ... }
//   get - профиль; bonus - бонус раз в 4 часа; daily - награда за вход; profile - аватарка/рамка/приписка;
//   photo - своё фото; promo - промокод; bank - обмен и накопления; deck - собрать/использовать колоду;
//   shop - витрина кейсов; open - открыть кейс; news - новости; newsSeen - прочитал;
//   catalog - приписки, рамки и аватарки администратора; rooms - публичные комнаты.
export async function accountHandler(req, res) {
  const ctx = await readAuthed(req, res);
  if (!ctx) {
    return;
  }
  const { body, auth, store, accounts } = ctx;
  const action = String(body.action || 'get');
  const str = (v) => (typeof v === 'string' ? v : undefined);
  let result = {};
  const extra = {};
  switch (action) {
    case 'get':
      await accounts.returnFromClosedTables(auth.userId, roomHasPlayerFn(store, auth.userId));
      break;
    case 'bonus':
      result = await accounts.claimBonus(auth.userId);
      break;
    case 'daily':
      result = await accounts.claimDaily(auth.userId);
      extra.already = result.already === true;
      extra.dailyDay = result.dailyDay ?? null;
      break;
    case 'profile':
      result = await accounts.setProfile(auth.userId, { avatar: str(body.avatar), frame: str(body.frame), title: str(body.title) });
      break;
    case 'photo':
      result = await accounts.setPhoto(auth.userId, body.photo);
      break;
    case 'promo':
      result = await accounts.redeemPromo(auth.userId, body.code);
      extra.designs = result.designs || [];
      extra.decks = result.decks || [];
      break;
    case 'bank':
      result = await accounts.bank(auth.userId, String(body.op || ''), body.cents);
      break;
    case 'deck':
      result = await accounts.deckAction(auth.userId, String(body.op || ''), String(body.deck || ''));
      break;
    case 'shop': {
      const acc = await accounts.get(auth.userId);
      extra.cases = await new Shop(store, accounts).showcase(acc, await accounts.catalog());
      break;
    }
    case 'open':
      result = await new Shop(store, accounts).open(auth.userId, String(body.caseId || ''));
      extra.drop = result.drop || null;
      break;
    case 'news':
      extra.news = await new News(store).list();
      break;
    case 'newsSeen':
      result = await accounts.markNewsSeen(auth.userId, Math.floor(Number(body.at) || 0));
      break;
    case 'catalog':
      extra.catalog = publicCatalog(await accounts.catalog(true));
      break;
    case 'rooms':
      extra.rooms = await listPublicRooms(store);
      break;
    default:
      sendJson(res, 200, { ok: false, error: 'Неизвестное действие' });
      return;
  }
  const acc = result.account || (await accounts.get(auth.userId));
  sendJson(res, 200, {
    ok: !result.error,
    error: result.error || null,
    claimed: result.claimed || 0,
    message: result.message || null,
    ...extra,
    account: publicAccount(acc, await accounts.catalog()),
  });
}

// Админка: POST /api/admin { auth, action, ... } - только для администратора.
export async function adminHandler(req, res) {
  const ctx = await readAuthed(req, res);
  if (!ctx) {
    return;
  }
  const { body, auth, store, accounts } = ctx;
  const me = await accounts.get(auth.userId);
  if (!me || !me.isAdmin) {
    sendJson(res, 200, { ok: false, error: 'Нет прав администратора' });
    return;
  }
  const services = { accounts, shop: new Shop(store, accounts), news: new News(store) };
  const result = await adminAction(services, String(body.action || ''), body, me);
  sendJson(res, 200, { ok: !result.error, error: result.error || null, ...result });
}
