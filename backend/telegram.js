// Всё, что связано с Telegram: проверка входа мини-приложения и бот с кнопкой «Играть».
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

// Проверка подписи initData, которую Telegram передаёт мини-приложению.
// Алгоритм из документации Telegram:
//   secret = HMAC_SHA256(key: "WebAppData", data: токен бота)
//   hash   = HMAC_SHA256(key: secret, data: все поля кроме hash, по алфавиту, через \n)
// Возвращает поля initData или null, если подпись не сходится или устарела.
export function checkInitData(initData, botToken, nowMs = Date.now()) {
  let params;
  try {
    params = new URLSearchParams(initData);
  } catch (e) {
    return null;
  }
  const hash = params.get('hash') || '';
  if (!/^[0-9a-f]{64}$/.test(hash)) {
    return null;
  }
  const fields = {};
  for (const [key, value] of params) {
    if (key !== 'hash') {
      fields[key] = value;
    }
  }
  const secret = createHmac('sha256', 'WebAppData').update(botToken).digest();
  const expected = Buffer.from(hash, 'hex');
  const matches = (keys) => {
    const dataCheck = keys.sort().map((key) => `${key}=${fields[key]}`).join('\n');
    const actual = createHmac('sha256', secret).update(dataCheck).digest();
    return timingSafeEqual(actual, expected);
  };
  // Новые версии Telegram добавляют поле signature. Подпись hash считается
  // по всем полям; на всякий случай принимаем и вариант без signature.
  const allKeys = Object.keys(fields);
  let ok = matches(allKeys.slice());
  if (!ok && 'signature' in fields) {
    ok = matches(allKeys.filter((key) => key !== 'signature'));
  }
  if (!ok) {
    return null;
  }
  // Подпись не старше двух суток.
  const authDate = Number.parseInt(fields.auth_date || '0', 10) || 0;
  if (Math.floor(nowMs / 1000) - authDate > 2 * 24 * 3600) {
    return null;
  }
  return fields;
}

// Без токена бота (проверка на компьютере) подпись проверить нельзя - просто читаем поля.
export function fieldsWithoutCheck(initData) {
  try {
    return Object.fromEntries(new URLSearchParams(initData));
  } catch (e) {
    return null;
  }
}

// Игрок из полей initData (поле user - это JSON).
export function userFromFields(fields) {
  try {
    const user = JSON.parse(fields.user || '');
    const id = Number(user.id);
    if (!Number.isSafeInteger(id) || id <= 0) {
      return null;
    }
    let name = String(user.first_name || '').trim();
    if (name === '') {
      name = String(user.username || 'Игрок');
    }
    name = Array.from(name).slice(0, 16).join('');
    const photoUrl = String(user.photo_url || '');
    return { id, name, photoUrl };
  } catch (e) {
    return null;
  }
}

// Подпись initData так же, как это делает Telegram (нужно для проверок).
export function signInitData(botToken, fields) {
  const keys = Object.keys(fields).sort();
  const dataCheck = keys.map((key) => `${key}=${fields[key]}`).join('\n');
  const secret = createHmac('sha256', 'WebAppData').update(botToken).digest();
  const hash = createHmac('sha256', secret).update(dataCheck).digest('hex');
  const params = new URLSearchParams(fields);
  params.set('hash', hash);
  return params.toString();
}

// Секрет, который Telegram присылает в заголовке вместе с сообщениями для бота.
export function webhookSecret(botToken) {
  return createHash('sha256').update(`webhook:${botToken}`).digest('hex').substring(0, 32);
}

export async function callTelegram(botToken, method, body) {
  try {
    const response = await fetch(`https://api.telegram.org/bot${botToken}/${method}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
    const data = await response.json();
    if (data.ok !== true) {
      console.log(`Telegram ${method}: ${data.description}`);
      return null;
    }
    return data.result;
  } catch (e) {
    console.log(`Telegram ${method}: ошибка ${e.message}`);
    return null;
  }
}

// Настройка бота: куда присылать сообщения, кнопка «Играть» в чате, команда /start.
// Возвращает отчёт без секретов.
export async function setupBot(botToken, publicUrl) {
  const report = { bot: '', webhook: false, menuButton: false, commands: false };
  const me = await callTelegram(botToken, 'getMe', {});
  if (me) {
    report.bot = me.username || '';
  }
  if (!publicUrl) {
    return report;
  }
  report.webhook = (await callTelegram(botToken, 'setWebhook', {
    url: `${publicUrl}/api/tg`,
    secret_token: webhookSecret(botToken),
    allowed_updates: ['message', 'callback_query'],
    drop_pending_updates: false,
  })) === true;
  report.menuButton = (await callTelegram(botToken, 'setChatMenuButton', {
    menu_button: { type: 'web_app', text: 'Играть', web_app: { url: publicUrl } },
  })) === true;
  report.commands = (await callTelegram(botToken, 'setMyCommands', {
    commands: [{ command: 'start', description: 'Открыть покер' }],
  })) === true;
  return report;
}

// Сообщение боту: на любое отвечаем кнопкой, которая открывает игру.
// roomExists(code) - есть ли такой стол.
export async function handleBotUpdate(botToken, publicUrl, update, roomExists) {
  // Кнопка «Играть» под игрой, созданной в BotFather через /newgame: Telegram спрашивает,
  // какой адрес открыть.
  const callback = update && update.callback_query;
  if (callback && callback.game_short_name) {
    await callTelegram(botToken, 'answerCallbackQuery', { callback_query_id: callback.id, url: publicUrl });
    return;
  }
  const message = update && update.message;
  if (!message || !message.chat) {
    return;
  }
  const text = String(message.text || '');
  let code = '';
  if (text.startsWith('/start ')) {
    code = text.substring(7).trim().toUpperCase().replace(/[^A-Z0-9]/g, '').substring(0, 8);
  }
  let reply;
  let buttonText;
  let url = publicUrl;
  if (code !== '' && (await roomExists(code))) {
    reply = `Тебя зовут за покерный стол ${code} 🃏\nНажми кнопку, чтобы сесть за стол.`;
    buttonText = `Сесть за стол ${code}`;
    url = `${publicUrl}/?room=${code}`;
  } else if (code !== '') {
    reply = `Стол ${code} уже закрыт 😕\nСоздай новый стол и позови друзей.`;
    buttonText = 'Открыть покер';
  } else {
    reply = 'Покер с друзьями 🃏\nСоздай стол и позови друзей — или войди по коду стола.';
    buttonText = 'Открыть покер';
  }
  await callTelegram(botToken, 'sendMessage', {
    chat_id: message.chat.id,
    text: reply,
    reply_markup: { inline_keyboard: [[{ text: buttonText, web_app: { url } }]] },
  });
}

// Настройки из переменных окружения Vercel.
export function botTokenFromEnv() {
  return String(process.env.BOT_TOKEN || process.env.TELEGRAM_BOT_TOKEN || '').trim();
}

export function publicUrlFromEnv() {
  let url = String(process.env.PUBLIC_URL || '').trim();
  if (url === '' && process.env.VERCEL_PROJECT_PRODUCTION_URL) {
    url = `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}`;
  }
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  return url;
}
