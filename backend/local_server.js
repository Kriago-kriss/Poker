// Запуск покера на своём компьютере - те же адреса, что на Vercel:
//   /            - игра (собранный Flutter web из build/web)
//   /api/ws      - WebSocket для игроков
//   /api/avatar, /api/tg, /api/setup, /api/health
// Запуск: npm start   (или PORT=8080 node backend/local_server.js)
// Переменные: PORT, WEB_DIR, REDIS_URL (без неё столы хранятся в памяти), BOT_TOKEN,
// TEST_FAST=1 (короткие паузы для проверок), MAX_CONNECTION_MS (закрывать связь как Vercel).
import http from 'node:http';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { DEFAULT_PAUSES, GameHub } from './hub.js';
import { accountHandler, adminHandler, avatarHandler, healthHandler, setupHandler, telegramHandler } from './http_handlers.js';
import { storeFromEnv } from './store.js';
import { botTokenFromEnv } from './telegram.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const webDir = path.resolve(process.env.WEB_DIR || path.join(here, '..', 'build', 'web'));
const port = Number.parseInt(process.env.PORT || '8080', 10);

const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff2': 'font/woff2',
  '.frag': 'application/octet-stream',
  '.bin': 'application/octet-stream',
};

async function serveStatic(req, res) {
  const url = new URL(req.url, 'http://localhost');
  let rel = decodeURIComponent(url.pathname);
  if (rel.endsWith('/')) {
    rel += 'index.html';
  }
  const file = path.resolve(webDir, `.${rel}`);
  if (!file.startsWith(webDir + path.sep)) {
    res.statusCode = 403;
    res.end();
    return;
  }
  try {
    const info = await stat(file);
    if (!info.isFile()) {
      throw new Error('не файл');
    }
    res.setHeader('Content-Type', types[path.extname(file)] || 'application/octet-stream');
    res.setHeader('Content-Length', info.size);
    res.setHeader('Cache-Control', 'no-cache');
    createReadStream(file).pipe(res);
  } catch (e) {
    res.statusCode = 404;
    res.end('Не найдено');
  }
}

const fast = process.env.TEST_FAST === '1';
const hub = new GameHub({
  store: storeFromEnv(),
  botToken: botTokenFromEnv(),
  allowGuests: process.env.ALLOW_GUESTS !== '0',
  pauses: fast ? { afterShowdown: 20, afterFold: 10, beforeFirstHand: 30, runout: 10, reveal: 400, botThinkMin: 20, botThinkMax: 80 } : DEFAULT_PAUSES,
  maxConnectionMs: Number.parseInt(process.env.MAX_CONNECTION_MS || '0', 10),
  startBalance: process.env.TEST_START_BALANCE ? Number(process.env.TEST_START_BALANCE) : undefined,
  heartbeatMs: fast ? 500 : undefined,
  staleMs: fast ? 2500 : undefined,
});

const routes = {
  '/api/account': accountHandler,
  '/api/admin': adminHandler,
  '/api/avatar': avatarHandler,
  '/api/tg': telegramHandler,
  '/api/setup': setupHandler,
  '/api/health': healthHandler,
};

const server = http.createServer((req, res) => {
  const pathname = new URL(req.url, 'http://localhost').pathname;
  const handler = routes[pathname];
  const work = handler ? handler(req, res) : serveStatic(req, res);
  Promise.resolve(work).catch((e) => {
    console.log(`Ошибка: ${e.stack || e}`);
    if (!res.headersSent) {
      res.statusCode = 500;
    }
    res.end();
  });
});

const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });
wss.on('connection', (ws) => hub.handleSocket(ws));
server.on('upgrade', (req, socket, head) => {
  if (new URL(req.url, 'http://localhost').pathname !== '/api/ws') {
    socket.destroy();
    return;
  }
  wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws, req));
});

server.listen(port, () => {
  console.log(`Покер запущен: http://localhost:${port}  (игра из ${webDir})`);
});
