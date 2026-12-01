// Vercel: игроки подключаются сюда по WebSocket (wss://адрес/api/ws).
// Одно подключение живёт до 5 минут, потом приложение незаметно переподключается.
import http from 'node:http';
import { WebSocketServer } from 'ws';
import { GameHub } from '../backend/hub.js';
import { storeFromEnv } from '../backend/store.js';
import { botTokenFromEnv } from '../backend/telegram.js';

const hub = new GameHub({
  store: storeFromEnv(),
  botToken: botTokenFromEnv(),
  allowGuests: process.env.ALLOW_GUESTS !== '0',
});

const server = http.createServer((req, res) => {
  res.statusCode = 426;
  res.setHeader('Content-Type', 'text/plain; charset=utf-8');
  res.end('Здесь только WebSocket');
});

const wss = new WebSocketServer({ server, maxPayload: 16 * 1024 });
wss.on('connection', (ws) => hub.handleSocket(ws));

export default server;
