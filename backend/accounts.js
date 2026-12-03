// Аккаунты игроков: фишки и доллары, банк с накоплениями, бонусы, статистика, звания,
// аватарки, рамки, приписки, достижения, колоды, промокоды и права администратора.
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { avatarUrl, Catalog, findAvatar, findFrame, findTitle, mediaKey } from './catalog.js';
import { CARD_CODES, countCards, deckName, DECKS, EMPTY_CARDS, isCollectible } from './decks.js';

const FULL_DECK = '1'.repeat(CARD_CODES.length);

// Аккаунт хранится в базе одним документом с версией (как стол), поэтому две копии сервера
// не затрут изменения друг друга.

export const START_BALANCE = 10000; // фишки при первом входе
export const BONUS_AMOUNT = 10000; // бонус
export const BONUS_INTERVAL_MS = 4 * 3600 * 1000; // раз в 4 часа

// ------------------------------------------------------------ звания
// 10 рангов (цветов) по 20 армейских званий = 200 уровней.
// Уровень растёт от чистого выигрыша (выиграно минус проиграно, лучший результат за всё время):
// фишки, которые просто ходят туда-сюда между друзьями, уровень не поднимают.
// Последний уровень - 10 000 000 фишек = 1000 бонусов по 10 000 = 4000 часов.
export const LEVELS_PER_RANK = 20;
export const RANK_COUNT = 10;
export const MAX_LEVEL = LEVELS_PER_RANK * RANK_COUNT;
export const MAX_LEVEL_HOURS = 4000;
export const MAX_LEVEL_CHIPS = (MAX_LEVEL_HOURS * BONUS_AMOUNT * 3600 * 1000) / BONUS_INTERVAL_MS;

function roundNice(value) {
  if (value < 1000) {
    return Math.round(value / 10) * 10;
  }
  if (value < 100000) {
    return Math.round(value / 100) * 100;
  }
  return Math.round(value / 1000) * 1000;
}

// Сколько фишек нужно для уровня (1..200). Кривая квадратичная: первые звания быстро, дальше дольше.
export function levelThreshold(level) {
  if (level <= 1) {
    return 0;
  }
  if (level >= MAX_LEVEL) {
    return MAX_LEVEL_CHIPS;
  }
  const t = (level - 1) / (MAX_LEVEL - 1);
  return roundNice(MAX_LEVEL_CHIPS * t * t);
}

export function levelInfo(xp) {
  let level = 1;
  while (level < MAX_LEVEL && xp >= levelThreshold(level + 1)) {
    level++;
  }
  return {
    level,
    rank: Math.floor((level - 1) / LEVELS_PER_RANK), // 0..9 - цвет
    step: (level - 1) % LEVELS_PER_RANK, // 0..19 - звание
    xp,
    levelXp: levelThreshold(level),
    nextXp: level < MAX_LEVEL ? levelThreshold(level + 1) : null,
  };
}

// ------------------------------------------------------------ деньги

export const CHIPS_PER_CENT = 10; // 1 доллар = 1000 фишек, 1 цент = 10 фишек
// Накопления: каждый час (ровно в начале часа) с каждого доллара капает 0.000042 $.
// Доход идёт на сами накопления, так что в следующий час считается уже с ним.
export const SAVINGS_HOURLY_RATE = 0.000042;
export const HOUR_MS = 3600 * 1000;

// Ежедневная награда за вход: 7 дней подряд, потом заново.
export const DAILY_REWARDS = [1000, 2000, 1000, 1500, 5000, 1000, 7000];

// Дни считаем по московскому времени.
export function moscowDay(now) {
  return new Date(now + 3 * 3600 * 1000).toISOString().slice(0, 10);
}

function prevDay(day) {
  const d = new Date(`${day}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() - 1);
  return d.toISOString().slice(0, 10);
}

// Начисления на накопления - в начале каждого часа, и когда игрок не в игре.
// В первый час считаются только деньги, пролежавшие весь час (savingsBase): положил за минуту
// до начисления - доход с них будет только через час. Если игрока не было несколько часов,
// за остальные часы доход считается со всей суммы вместе с уже начисленным.
export function accrueSavings(acc, now) {
  const hours = Math.floor(now / HOUR_MS) - Math.floor(acc.savingsAt / HOUR_MS);
  if (hours > 0) {
    const base = Math.max(0, Math.min(acc.savingsBase, acc.savings));
    let total = acc.savings + acc.savingsFrac + base * SAVINGS_HOURLY_RATE;
    if (hours > 1) {
      total *= Math.pow(1 + SAVINGS_HOURLY_RATE, hours - 1);
    }
    acc.savings = Math.floor(total);
    acc.savingsFrac = total - acc.savings;
    acc.savingsBase = acc.savings;
  }
  acc.savingsAt = Math.max(acc.savingsAt, now);
}

// Сколько центов (с долями) придёт в следующем начислении.
export function nextSavingsGain(acc) {
  return Math.max(0, Math.min(acc.savingsBase, acc.savings)) * SAVINGS_HOURLY_RATE;
}

export function formatUsd(cents) {
  const sign = cents < 0 ? '-' : '';
  const v = Math.abs(cents);
  return `${sign}$${Math.floor(v / 100)}.${String(v % 100).padStart(2, '0')}`;
}

// ------------------------------------------------------------ аватарки и рамки

export const AVATAR_COUNT = 24;

// Рамки. «Без рамки» есть у всех; рамки рангов открываются с рангом; остальные - особые:
// их выдаёт администратор (по ID игрока, через промокод или кейс). Свои рамки администратора
// (id с «f_») лежат в каталоге и тоже особые.
// Секретные оформления приложения: их не видно в настройках, пока не выдадут промокодом.
export const SECRET_DESIGNS = [{ id: 'newyear', name: 'Новогоднее оформление' }];
export function isSecretDesign(id) {
  return SECRET_DESIGNS.some((d) => d.id === id);
}
function designName(id) {
  const d = SECRET_DESIGNS.find((x) => x.id === id);
  return d ? d.name : id;
}

export const GRANT_FRAMES = ['gold', 'silver', 'neon', 'ocean', 'rose', 'newyear', 'halloween', 'valentine', 'cosmos', 'spring'];
export const FRAMES = [{ id: 'none', level: 1 }];
for (let rank = 0; rank < RANK_COUNT; rank++) {
  FRAMES.push({ id: `rank${rank}`, level: rank * LEVELS_PER_RANK + 1 });
}
for (const id of GRANT_FRAMES) {
  FRAMES.push({ id, grant: true });
}

export function isGrantFrame(cat, id) {
  return GRANT_FRAMES.includes(id) || findFrame(cat, id) !== null;
}

// ------------------------------------------------------------ приписки и достижения

// Приписки-достижения: открываются сами (администратор может выдать или забрать).
export const ACHIEVEMENTS = [
  { id: 'novice', text: 'Новичок', desc: 'Сыграть первую раздачу', goal: 1, value: (a) => a.hands },
  { id: 'lucky', text: 'Счастливчик', desc: 'Выиграть 10 раздач', goal: 10, value: (a) => a.wins },
  { id: 'fortunate', text: 'Удачливый', desc: 'Выиграть 100 раздач', goal: 100, value: (a) => a.wins },
  { id: 'veteran', text: 'Ветеран', desc: 'Сыграть 1000 раздач', goal: 1000, value: (a) => a.hands },
  { id: 'marathon', text: 'Марафонец', desc: 'Сыграть 5000 раздач', goal: 5000, value: (a) => a.hands },
  { id: 'bluffer', text: 'Блефун', desc: 'Выиграть 50 раздач, когда все сбросили', goal: 50, value: (a) => a.ach.foldWins },
  { id: 'allin', text: 'Ва-банк', desc: 'Выиграть 10 раз, пойдя олл-ин', goal: 10, value: (a) => a.ach.allInWins },
  { id: 'flusher', text: 'Мастер Флеша', desc: 'Выиграть 5 раз с флешем', goal: 5, value: (a) => a.ach.flush },
  { id: 'house', text: 'Хозяин Дома', desc: 'Выиграть 5 раз с фулл-хаусом', goal: 5, value: (a) => a.ach.fullHouse },
  { id: 'quads', text: 'Мастер Каре', desc: 'Выиграть с каре', goal: 1, value: (a) => a.ach.quads },
  { id: 'sflush', text: 'Стрит-флешер', desc: 'Выиграть со стрит-флешем', goal: 1, value: (a) => a.ach.straightFlush },
  { id: 'royal', text: 'Королевская Удача', desc: 'Выиграть с роял-флешем', goal: 1, value: (a) => a.ach.royal },
  { id: 'highroller', text: 'Хайроллер', desc: 'Выиграть банк в 100 000 фишек', goal: 100000, value: (a) => a.ach.bigPot },
  { id: 'millionaire', text: 'Миллионер', desc: 'Накопить 1 000 000 фишек на счету', goal: 1000000, value: (a) => a.balance },
  { id: 'banker', text: 'Банкир', desc: 'Положить на накопления 1000 $', goal: 100000, value: (a) => a.savings },
  { id: 'opener', text: 'Охотник за кейсами', desc: 'Открыть 25 кейсов', goal: 25, value: (a) => a.ach.cases },
  { id: 'collector', text: 'Коллекционер', desc: 'Собрать колоду из 52 карт', goal: 1, value: (a) => a.built.length },
  { id: 'officer', text: 'Офицер', desc: 'Дослужиться до младшего лейтенанта', goal: 9, value: (a) => levelInfo(a.xp).level },
  { id: 'general', text: 'Генерал', desc: 'Дослужиться до генерал-майора', goal: 16, value: (a) => levelInfo(a.xp).level },
  { id: 'marshal', text: 'Маршал', desc: 'Дослужиться до маршала', goal: 20, value: (a) => levelInfo(a.xp).level },
  { id: 'legend', text: 'Легенда', desc: 'Дойти до чёрного ранга', goal: 181, value: (a) => levelInfo(a.xp).level },
];

// Открыть достижения, которые уже заработаны (открытые не закрываются).
// Достижение, которое забрал администратор, само больше не открывается.
function refreshAchievements(acc) {
  for (const a of ACHIEVEMENTS) {
    if (!acc.unlocked.includes(a.id) && !acc.achRevoked.includes(a.id) && a.value(acc) >= a.goal) {
      acc.unlocked.push(a.id);
    }
  }
}

// Выбранная приписка: { text, color } или пустая.
export function titleOf(acc, cat) {
  if (!acc.title) {
    return { text: '', color: '' };
  }
  const t = findTitle(cat, acc.title);
  if (t) {
    return acc.titles.includes(t.id) ? { text: t.text, color: t.color } : { text: '', color: '' };
  }
  const ach = ACHIEVEMENTS.find((x) => x.id === acc.title);
  return ach && acc.unlocked.includes(ach.id) ? { text: ach.text, color: 'blue' } : { text: '', color: '' };
}

function hashCode(text) {
  let h = 0;
  for (const ch of text) {
    h = (h * 31 + ch.codePointAt(0)) | 0;
  }
  return Math.abs(h);
}

// Аватарка для стола: своё фото, аватарка из каталога, встроенная картинка или фото из Telegram.
export function tableAvatar(acc, cat) {
  if (acc.avatar === 'photo' && acc.photoV) {
    return `api/avatar?u=${acc.id}&p=${acc.photoV}`;
  }
  if (acc.avatar && acc.avatar.startsWith('av:')) {
    const item = findAvatar(cat, acc.avatar.substring(3));
    if (item && (item.free || acc.avatars.includes(item.id))) {
      return avatarUrl(item);
    }
  }
  if (acc.avatar && acc.avatar.startsWith('icon:')) {
    return acc.avatar;
  }
  if (acc.photo) {
    return `api/avatar?u=${acc.id}`;
  }
  return `icon:${hashCode(acc.id) % AVATAR_COUNT}`;
}

// Рамка, которую сейчас можно показывать (особую рамку могли забрать).
export function frameOf(acc, cat) {
  const f = FRAMES.find((x) => x.id === acc.frame);
  if (!f) {
    return findFrame(cat, acc.frame) && acc.frames.includes(acc.frame) ? acc.frame : 'none';
  }
  if (f.grant && !acc.frames.includes(f.id)) {
    return 'none';
  }
  if (f.level && levelInfo(acc.xp).level < f.level) {
    return 'none';
  }
  return f.id;
}

// Колода, с которой игрок садится за стол.
export function deckOf(acc) {
  return acc.deck !== 'classic' && acc.built.includes(acc.deck) ? acc.deck : 'classic';
}

// ------------------------------------------------------------ аккаунт

const PID_START = 100000; // ID игроков начинаются со 100001

function accountKey(userId) {
  return `poker:acc:${userId}`;
}

function pidKey(pid) {
  return `poker:pid:${pid}`;
}

function promoKey(code) {
  return `poker:promo:${code}`;
}

export function photoKey(userId) {
  return `poker:photo:${userId}`;
}

// Код администратора хранится только в виде хеша; сам код знает владелец игры.
const ADMIN_CODE_SHA256 = process.env.ADMIN_CODE_SHA256 || '84f960778ea8e2f20df8e7ba33ef2d167de8e9949f7ee37bd09b9e3c8eefab84';

function isAdminCode(code) {
  const hash = createHash('sha256').update(code).digest();
  const expected = Buffer.from(ADMIN_CODE_SHA256, 'hex');
  return hash.length === expected.length && timingSafeEqual(hash, expected);
}

export function normalizePromo(code) {
  return String(code || '').trim().toUpperCase().replace(/[^A-ZА-ЯЁ0-9_-]/g, '').substring(0, 24);
}

function newAccount(userId, name, now, startBalance) {
  return {
    id: userId,
    name,
    balance: startBalance,
    bonusAt: now, // когда последний раз получен бонус
    hands: 0,
    wins: 0,
    won: 0,
    lost: 0,
    net: 0, // выиграно минус проиграно
    xp: 0, // опыт: растёт вместе с лучшим чистым выигрышем, от него зависит звание
    peak: 0, // лучший чистый выигрыш
    avatar: '', // '' - по умолчанию, 'tg', 'photo', 'icon:N', 'av:ID' - из каталога
    frame: 'none',
    photo: '', // фото из Telegram
    tables: {}, // фишки за столами: код -> { stack, at }
    createdAt: now,
  };
}

// Поля, которых не было в старых аккаунтах.
function upgrade(acc) {
  acc.frames = acc.frames || []; // выданные особые рамки
  acc.titles = acc.titles || []; // выданные особые приписки
  acc.title = acc.title || ''; // выбранная приписка
  acc.unlocked = acc.unlocked || []; // открытые достижения
  acc.achRevoked = acc.achRevoked || []; // достижения, которые забрал администратор
  acc.ach = { foldWins: 0, allInWins: 0, flush: 0, fullHouse: 0, quads: 0, straightFlush: 0, royal: 0, bigPot: 0, cases: 0, ...(acc.ach || {}) };
  acc.isAdmin = acc.isAdmin === true;
  acc.photoV = acc.photoV || '';
  acc.pid = acc.pid || 0;
  if (acc.peak === undefined) {
    acc.peak = Math.max(0, acc.xp); // лучший чистый выигрыш; звание растёт, когда он растёт
  }
  acc.usd = acc.usd || 0; // доллары в центах
  acc.savings = acc.savings || 0; // накопления в центах
  acc.savingsAt = acc.savingsAt || Date.now();
  acc.savingsFrac = acc.savingsFrac || 0; // доли цента
  if (typeof acc.savingsBase !== 'number') {
    acc.savingsBase = acc.savings; // сумма, пролежавшая весь текущий час
  }
  acc.daily = acc.daily || { day: -1, last: '' };
  acc.avatars = acc.avatars || []; // аватарки из каталога, которые выданы
  acc.cards = acc.cards || {}; // колода -> строка из 52 «0»/«1»
  acc.built = acc.built || []; // собранные колоды
  acc.deck = acc.deck || 'classic'; // колода, которая используется
  acc.pity = acc.pity || {}; // кейс -> открытий подряд без новой карты
  acc.promos = acc.promos || []; // какие промокоды уже вводил
  acc.newsSeen = acc.newsSeen || 0;
  acc.designs = acc.designs || []; // открытые секретные оформления
  return acc;
}

function dailyInfo(acc, now) {
  const today = moscowDay(now);
  const claimed = acc.daily.last === today;
  let day;
  if (claimed) {
    day = acc.daily.day;
  } else {
    day = acc.daily.last === prevDay(today) ? (acc.daily.day + 1) % DAILY_REWARDS.length : 0;
  }
  return { rewards: DAILY_REWARDS, day, claimed };
}

// То, что видит сам игрок.
export function publicAccount(acc, cat, now = Date.now()) {
  upgrade(acc);
  let atTables = 0;
  for (const entry of Object.values(acc.tables || {})) {
    atTables += entry.stack;
  }
  // Накопления показываем со всеми начислениями до этого часа.
  const projected = { savings: acc.savings, savingsAt: acc.savingsAt, savingsFrac: acc.savingsFrac, savingsBase: acc.savingsBase };
  accrueSavings(projected, now);
  const nextBonusAt = acc.bonusAt + BONUS_INTERVAL_MS;
  const title = titleOf(acc, cat);
  const ownedTitles = acc.titles.filter((id) => findTitle(cat, id));
  return {
    id: acc.id,
    pid: acc.pid,
    name: acc.name,
    isAdmin: acc.isAdmin,
    balance: acc.balance,
    atTables,
    usd: acc.usd,
    savings: projected.savings,
    savingsFrac: projected.savingsFrac,
    savingsRate: SAVINGS_HOURLY_RATE, // долларов с доллара в час
    savingsNextGain: nextSavingsGain(projected), // центов (с долями) в ближайшее начисление
    savingsNextAt: (Math.floor(now / HOUR_MS) + 1) * HOUR_MS,
    // Для старых версий приложения: примерно за сутки.
    savingsPerDay: projected.savings * (Math.pow(1 + SAVINGS_HOURLY_RATE, 24) - 1),
    serverTime: now,
    bonusAmount: BONUS_AMOUNT,
    bonusReady: now >= nextBonusAt,
    bonusInMs: Math.max(0, nextBonusAt - now),
    daily: dailyInfo(acc, now),
    stats: { hands: acc.hands, wins: acc.wins, won: acc.won, lost: acc.lost, net: acc.net },
    level: levelInfo(acc.xp),
    avatar: tableAvatar(acc, cat),
    avatarChoice: acc.avatar || (acc.photo ? 'tg' : ''),
    hasPhoto: acc.photo !== '',
    customPhoto: acc.photoV ? `api/avatar?u=${acc.id}&p=${acc.photoV}` : '',
    avatars: acc.avatars.filter((id) => findAvatar(cat, id)),
    frame: frameOf(acc, cat),
    frames: acc.frames.filter((id) => isGrantFrame(cat, id)),
    title: acc.title,
    titleText: title.text,
    titleColor: title.color,
    titles: ownedTitles,
    achievements: ACHIEVEMENTS.map((a) => ({
      id: a.id,
      text: a.text,
      desc: a.desc,
      goal: a.goal,
      value: Math.max(0, Math.min(a.goal, a.value(acc))),
      unlocked: acc.unlocked.includes(a.id),
    })),
    decks: DECKS.map((d) => ({
      id: d.id,
      name: d.name,
      free: d.free === true,
      count: d.free ? 52 : countCards(acc.cards[d.id]),
      built: d.free === true || acc.built.includes(d.id),
      cards: d.free ? '' : acc.cards[d.id] || EMPTY_CARDS,
    })),
    deck: deckOf(acc),
    newsSeen: acc.newsSeen,
    designs: acc.designs.filter(isSecretDesign),
  };
}

// Что видит администратор об игроке.
export function adminAccount(acc, cat) {
  const pub = publicAccount(acc, cat);
  pub.lastSeen = acc.seenAt || acc.createdAt || 0;
  pub.achRevoked = acc.achRevoked;
  return pub;
}

export class Accounts {
  constructor(store, { startBalance = START_BALANCE } = {}) {
    this.store = store;
    this.startBalance = startBalance; // для проверок можно дать больше
    this.catalogs = new Catalog(store);
  }

  catalog(fresh = false) {
    return this.catalogs.load(fresh);
  }

  async get(userId) {
    const cur = await this.store.getDoc(accountKey(userId));
    return cur ? upgrade(JSON.parse(cur.text)) : null;
  }

  // ID игрока (короткий номер) -> внутренний id из Telegram.
  async userIdByPid(pid) {
    const n = Number(pid);
    if (!Number.isInteger(n) || n <= 0) {
      return null;
    }
    return this.store.get(pidKey(n));
  }

  // Изменить аккаунт с проверкой версии (повторяем, если кто-то успел раньше).
  // fn(acc, now) меняет acc и возвращает результат; { noWrite: true } - ничего не записывать.
  async mutate(userId, fn, init = null) {
    let cur = await this.store.getDoc(accountKey(userId));
    for (let attempt = 0; attempt < 10; attempt++) {
      const now = Date.now();
      let acc;
      if (cur) {
        acc = upgrade(JSON.parse(cur.text));
      } else if (init) {
        acc = upgrade(newAccount(userId, init.name, now, this.startBalance));
      } else {
        return { missing: true };
      }
      accrueSavings(acc, now);
      const result = fn(acc, now) || {};
      if (result.noWrite && cur) {
        return { ...result, account: acc };
      }
      refreshAchievements(acc);
      const text = JSON.stringify(acc);
      const r = await this.store.casDoc(accountKey(userId), cur ? cur.v : 0, text);
      if (r.ok) {
        return { ...result, account: acc };
      }
      cur = r.text ? { v: r.v, text: r.text } : null;
    }
    throw new Error('аккаунт занят');
  }

  // Вход: создать аккаунт, если его нет, обновить имя и фото, выдать ID.
  async touch(userId, name, photo) {
    const existing = await this.get(userId);
    let pid = existing ? existing.pid : 0;
    if (!pid) {
      // Номер, который не занят (администратор мог вручную выдать кому-то такой ID).
      for (let attempt = 0; attempt < 50; attempt++) {
        const candidate = PID_START + (await this.store.incr('poker:seq:pid'));
        if (await this.store.setNX(pidKey(candidate), userId)) {
          pid = candidate;
          break;
        }
      }
    }
    const r = await this.mutate(userId, (acc, now) => {
      acc.name = name;
      acc.photo = photo;
      acc.pid = acc.pid || pid;
      acc.seenAt = now;
      return {};
    }, { name });
    return r.account;
  }

  // Сесть за стол или докупить: снять фишки со счёта (не больше, чем есть).
  async buyIn(userId, code, wanted, minimum) {
    return this.mutate(userId, (acc, now) => {
      const amount = Math.min(wanted, acc.balance);
      if (amount < minimum) {
        return { noWrite: true, error: `Недостаточно фишек: нужно хотя бы ${minimum}, на счету ${acc.balance}` };
      }
      acc.balance -= amount;
      const entry = acc.tables[code] || { stack: 0, at: now };
      entry.stack += amount;
      entry.at = now;
      acc.tables[code] = entry;
      return { amount };
    });
  }

  // Вернуть снятые фишки, если сесть не получилось.
  async refundBuyIn(userId, code, amount) {
    return this.mutate(userId, (acc) => {
      acc.balance += amount;
      const entry = acc.tables[code];
      if (entry) {
        entry.stack -= amount;
        if (entry.stack <= 0) {
          delete acc.tables[code];
        }
      }
      return {};
    });
  }

  // Игрок ушёл из-за стола: фишки возвращаются на счёт.
  async cashOut(userId, code, stack) {
    return this.mutate(userId, (acc) => {
      if (!acc.tables[code]) {
        return { noWrite: true }; // уже вернули
      }
      acc.balance += stack;
      delete acc.tables[code];
      return {};
    });
  }

  // Итог раздачи: статистика, звание, достижения и сколько фишек теперь за столом.
  // r = { delta, win, category, royal, allIn, foldWin, potWon, withBots }.
  // Фишки за столом меняем на delta (а не записываем остаток): докупка могла
  // случиться раньше, чем сюда дошёл итог раздачи.
  // Раздачи с ботами идут в счёт раздач и побед, но не в выигрыш и не в звание.
  async handResult(userId, code, r) {
    return this.mutate(userId, (acc, now) => {
      const before = levelInfo(acc.xp).level;
      acc.hands += 1;
      if (r.win) {
        acc.wins += 1;
        const a = acc.ach;
        if (r.foldWin) {
          a.foldWins += 1;
        }
        if (r.allIn) {
          a.allInWins += 1;
        }
        if (!r.foldWin) {
          if (r.royal) {
            a.royal += 1;
          } else if (r.category === 8) {
            a.straightFlush += 1;
          } else if (r.category === 7) {
            a.quads += 1;
          } else if (r.category === 6) {
            a.fullHouse += 1;
          } else if (r.category === 5) {
            a.flush += 1;
          }
        }
        if (!r.withBots && r.potWon > a.bigPot) {
          a.bigPot = r.potWon;
        }
      }
      if (!r.withBots) {
        if (r.delta > 0) {
          acc.won += r.delta;
        } else {
          acc.lost -= r.delta;
        }
        acc.net += r.delta;
        if (acc.net > acc.peak) {
          acc.xp += acc.net - acc.peak; // опыт растёт на столько, на сколько побит рекорд
          acc.peak = acc.net;
        }
      }
      // Запись о столе только обновляем: если игрок уже ушёл, фишки ему уже вернули.
      const entry = acc.tables[code];
      if (entry) {
        entry.stack = Math.max(0, entry.stack + r.delta);
        entry.at = now;
      }
      return { levelBefore: before, levelAfter: levelInfo(acc.xp).level };
    });
  }

  // Бонус: раз в 4 часа по настоящему времени - считается и когда игрок не в игре.
  async claimBonus(userId) {
    return this.mutate(userId, (acc, now) => {
      const nextAt = acc.bonusAt + BONUS_INTERVAL_MS;
      if (now < nextAt) {
        return { noWrite: true, error: 'Бонус ещё не готов' };
      }
      acc.balance += BONUS_AMOUNT;
      acc.bonusAt = now;
      return { claimed: BONUS_AMOUNT };
    });
  }

  // Награда за вход: раз в день; пропустил день - серия начинается заново.
  async claimDaily(userId) {
    return this.mutate(userId, (acc, now) => {
      const info = dailyInfo(acc, now);
      if (info.claimed) {
        return { noWrite: true, already: true };
      }
      const amount = DAILY_REWARDS[info.day];
      acc.balance += amount;
      acc.daily = { day: info.day, last: moscowDay(now) };
      return { claimed: amount, dailyDay: info.day };
    });
  }

  // Банк. Все суммы в центах.
  //   buy - купить доллары за фишки, sell - продать доллары за фишки,
  //   deposit - положить на накопления, withdraw - снять с накоплений.
  async bank(userId, op, cents) {
    const n = Math.floor(Number(cents));
    if (!(n > 0) || n > 1e13) {
      return { error: 'Введите сумму' };
    }
    return this.mutate(userId, (acc) => {
      if (op === 'buy') {
        const chips = n * CHIPS_PER_CENT;
        if (acc.balance < chips) {
          return { noWrite: true, error: 'Не хватает фишек' };
        }
        acc.balance -= chips;
        acc.usd += n;
      } else if (op === 'sell') {
        if (acc.usd < n) {
          return { noWrite: true, error: 'Не хватает долларов' };
        }
        acc.usd -= n;
        acc.balance += n * CHIPS_PER_CENT;
      } else if (op === 'deposit') {
        if (acc.usd < n) {
          return { noWrite: true, error: 'Не хватает долларов' };
        }
        acc.usd -= n;
        acc.savings += n;
      } else if (op === 'withdraw') {
        if (acc.savings < n) {
          return { noWrite: true, error: 'На накоплениях меньше' };
        }
        acc.savings -= n;
        acc.savingsBase = Math.min(acc.savingsBase, acc.savings);
        acc.usd += n;
      } else {
        return { noWrite: true, error: 'Неизвестная операция' };
      }
      return { done: true };
    });
  }

  async setProfile(userId, { avatar, frame, title } = {}) {
    const cat = await this.catalog();
    return this.mutate(userId, (acc) => {
      const level = levelInfo(acc.xp).level;
      if (avatar !== undefined) {
        const m = /^icon:(\d+)$/.exec(avatar);
        if (avatar === 'tg' && acc.photo) {
          acc.avatar = 'tg';
        } else if (avatar === 'photo' && acc.photoV) {
          acc.avatar = 'photo';
        } else if (m && Number(m[1]) < AVATAR_COUNT) {
          acc.avatar = avatar;
        } else if (avatar.startsWith('av:')) {
          const item = findAvatar(cat, avatar.substring(3));
          if (!item) {
            return { noWrite: true, error: 'Такой аватарки нет' };
          }
          if (!item.free && !acc.avatars.includes(item.id)) {
            return { noWrite: true, error: 'Эту аватарку можно получить в кейсе или по промокоду' };
          }
          acc.avatar = avatar;
        } else {
          return { noWrite: true, error: 'Такой аватарки нет' };
        }
      }
      if (frame !== undefined) {
        const f = FRAMES.find((x) => x.id === frame);
        const custom = findFrame(cat, frame);
        if (!f && !custom) {
          return { noWrite: true, error: 'Такой рамки нет' };
        }
        if ((custom || f.grant) && !acc.frames.includes(frame)) {
          return { noWrite: true, error: 'Эту рамку можно получить в кейсе или по промокоду' };
        }
        if (f && f.level && level < f.level) {
          return { noWrite: true, error: 'Эта рамка откроется с новым рангом' };
        }
        acc.frame = frame;
      }
      if (title !== undefined) {
        if (title === '') {
          acc.title = '';
        } else if (findTitle(cat, title)) {
          if (!acc.titles.includes(title)) {
            return { noWrite: true, error: 'Эта приписка выдаётся в кейсе или по промокоду' };
          }
          acc.title = title;
        } else if (ACHIEVEMENTS.some((t) => t.id === title)) {
          refreshAchievements(acc);
          if (!acc.unlocked.includes(title)) {
            return { noWrite: true, error: 'Сначала получите это достижение' };
          }
          acc.title = title;
        } else {
          return { noWrite: true, error: 'Такой приписки нет' };
        }
      }
      return {};
    });
  }

  // Своё фото на аватарку: JPEG в base64 (уже уменьшенное на телефоне).
  async setPhoto(userId, dataUrl) {
    const m = /^data:image\/(jpeg|png|webp);base64,([A-Za-z0-9+/=]+)$/.exec(String(dataUrl || ''));
    if (!m) {
      return { error: 'Не получилось прочитать фото' };
    }
    if (m[2].length > MAX_PHOTO_BASE64) {
      return { error: 'Фото слишком большое' };
    }
    await this.store.set(photoKey(userId), `${m[1]}:${m[2]}`);
    return this.mutate(userId, (acc) => {
      acc.photoV = randomBytes(4).toString('hex');
      acc.avatar = 'photo';
      return {};
    });
  }

  // Колода: собрать (когда есть все 52 карты) и использовать.
  async deckAction(userId, op, deck) {
    return this.mutate(userId, (acc) => {
      if (op === 'build') {
        if (!isCollectible(deck)) {
          return { noWrite: true, error: 'Такой колоды нет' };
        }
        if (acc.built.includes(deck)) {
          return { noWrite: true, error: 'Колода уже собрана' };
        }
        if (countCards(acc.cards[deck]) < 52) {
          return { noWrite: true, error: 'Нужны все 52 карты' };
        }
        acc.built.push(deck);
        return { built: true };
      }
      if (op === 'use') {
        if (deck !== 'classic' && !acc.built.includes(deck)) {
          return { noWrite: true, error: 'Сначала соберите колоду' };
        }
        acc.deck = deck;
        return {};
      }
      return { noWrite: true, error: 'Неизвестное действие' };
    });
  }

  async markNewsSeen(userId, at) {
    return this.mutate(userId, (acc) => {
      if (acc.newsSeen >= at) {
        return { noWrite: true };
      }
      acc.newsSeen = at;
      return {};
    });
  }

  // Ввести промокод. Особый код делает игрока администратором.
  // Один и тот же промокод на одном аккаунте - только один раз (даже если его создали заново).
  async redeemPromo(userId, rawCode) {
    const text = String(rawCode || '').trim();
    if (text && isAdminCode(text)) {
      const r = await this.mutate(userId, (acc) => {
        acc.isAdmin = true;
        return {};
      });
      return { ...r, admin: true, message: 'Вы теперь администратор' };
    }
    const code = normalizePromo(text);
    if (!code) {
      return { error: 'Введите промокод' };
    }
    const acc0 = await this.get(userId);
    if (acc0 && acc0.promos.includes(code)) {
      return { error: 'Вы уже вводили этот промокод' };
    }
    const key = promoKey(code);
    let promo = null;
    for (let attempt = 0; ; attempt++) {
      const cur = await this.store.getDoc(key);
      if (!cur) {
        return { error: 'Такого промокода нет' };
      }
      promo = upgradePromo(JSON.parse(cur.text));
      if (promoExpired(promo, Date.now())) {
        await this.store.del(key);
        return { error: 'Промокод больше не действует' };
      }
      if (promo.usedBy.includes(userId)) {
        return { error: 'Вы уже вводили этот промокод' };
      }
      if (promo.mode === 'uses' && promo.uses <= 0) {
        return { error: 'Промокод закончился' };
      }
      if (promo.mode === 'uses') {
        promo.uses -= 1;
      }
      promo.usedBy.push(userId);
      const r = await this.store.casDoc(key, cur.v, JSON.stringify(promo));
      if (r.ok) {
        break;
      }
      if (attempt >= 10) {
        return { error: 'Попробуйте ещё раз' };
      }
    }
    if (promo.mode === 'uses' && promo.uses <= 0) {
      await this.store.del(key); // использования кончились - промокода больше нет
    }
    const cat = await this.catalog();
    const r = await this.mutate(userId, (acc) => {
      if (acc.promos.includes(code)) {
        return { noWrite: true, error: 'Вы уже вводили этот промокод' };
      }
      acc.promos.push(code);
      acc.balance += promo.chips;
      acc.usd += promo.usd;
      for (const f of promo.frames) {
        if (!acc.frames.includes(f)) {
          acc.frames.push(f);
        }
      }
      for (const t of promo.titles) {
        if (!acc.titles.includes(t)) {
          acc.titles.push(t);
        }
      }
      for (const a of promo.avatars) {
        if (!acc.avatars.includes(a)) {
          acc.avatars.push(a);
        }
      }
      for (const d of promo.designs) {
        if (isSecretDesign(d) && !acc.designs.includes(d)) {
          acc.designs.push(d);
        }
      }
      // Колода целиком: все 52 карты. Собрать и включить её игрок может сам во вкладке «Колоды».
      for (const deck of promo.decks) {
        if (isCollectible(deck)) {
          acc.cards[deck] = FULL_DECK;
        }
      }
      return {};
    });
    if (r.error) {
      return r;
    }
    return {
      ...r,
      message: promoMessage(promo, cat),
      designs: promo.designs.filter(isSecretDesign),
      decks: promo.decks.filter(isCollectible),
    };
  }

  // ------------------------------------------------------------ промокоды (для админа)

  async listPromos() {
    const keys = await this.store.keys('poker:promo:');
    const out = [];
    const now = Date.now();
    for (const key of keys) {
      const cur = await this.store.getDoc(key);
      if (!cur) {
        continue;
      }
      const p = upgradePromo(JSON.parse(cur.text));
      if (promoExpired(p, now)) {
        await this.store.del(key); // время вышло - промокода больше нет
        continue;
      }
      out.push({
        code: p.code, mode: p.mode, uses: p.uses, until: p.until, chips: p.chips, usd: p.usd,
        frames: p.frames, titles: p.titles, avatars: p.avatars, designs: p.designs, decks: p.decks, used: p.usedBy.length,
      });
    }
    out.sort((a, b) => a.code.localeCompare(b.code));
    return out;
  }

  // mode: 'uses' - N раз (потом удаляется), 'until' - до даты, 'forever' - бессрочно.
  async savePromo({ code, mode, uses, until, chips, usd, frames, titles, avatars, designs, decks }) {
    const c = normalizePromo(code);
    if (c.length < 3) {
      return { error: 'Промокод - от 3 букв или цифр' };
    }
    if (isAdminCode(String(code))) {
      return { error: 'Этот код занят' };
    }
    const m = ['uses', 'until', 'forever'].includes(mode) ? mode : 'uses';
    const u = Math.floor(Number(uses));
    if (m === 'uses' && !(u >= 1 && u <= 100000)) {
      return { error: 'Число использований - от 1 до 100000' };
    }
    const end = Math.floor(Number(until) || 0);
    if (m === 'until' && end <= Date.now()) {
      return { error: 'Выберите время окончания в будущем' };
    }
    const ch = Math.floor(Number(chips) || 0);
    const us = Math.floor(Number(usd) || 0);
    if (ch < 0 || ch > 1e10 || us < 0 || us > 1e10) {
      return { error: 'Неверная награда' };
    }
    const cat = await this.catalog(true);
    const fr = [...new Set((frames || []).filter((f) => isGrantFrame(cat, f)))];
    const ti = [...new Set((titles || []).filter((t) => findTitle(cat, t)))];
    const av = [...new Set((avatars || []).filter((a) => findAvatar(cat, a)))];
    const de = [...new Set((Array.isArray(designs) ? designs : []).filter(isSecretDesign))];
    const dk = [...new Set((Array.isArray(decks) ? decks : []).map(String).filter(isCollectible))];
    if (ch === 0 && us === 0 && fr.length === 0 && ti.length === 0 && av.length === 0 && de.length === 0 && dk.length === 0) {
      return { error: 'Добавьте в промокод фишки, доллары, рамку, приписку, аватарку, оформление или колоду' };
    }
    const key = promoKey(c);
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.store.getDoc(key);
      const old = cur ? upgradePromo(JSON.parse(cur.text)) : null;
      const promo = {
        code: c, mode: m, uses: m === 'uses' ? u : 0, until: m === 'until' ? end : 0,
        chips: ch, usd: us, frames: fr, titles: ti, avatars: av, designs: de, decks: dk,
        usedBy: old ? old.usedBy : [], createdAt: old ? old.createdAt : Date.now(),
      };
      const r = await this.store.casDoc(key, cur ? cur.v : 0, JSON.stringify(promo));
      if (r.ok) {
        return { ok: true, promo: { ...promo, usedBy: undefined, used: promo.usedBy.length } };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  async deletePromo(code) {
    await this.store.del(promoKey(normalizePromo(code)));
    return { ok: true };
  }

  // Все игроки (для админки). Друзей немного, поэтому просто обходим ключи.
  async listAccounts() {
    const keys = await this.store.keys('poker:acc:');
    const out = [];
    for (const key of keys) {
      const cur = await this.store.getDoc(key);
      if (cur) {
        out.push(upgrade(JSON.parse(cur.text)));
      }
    }
    return out;
  }

  // Поменять ID игрока (новый номер не должен быть занят).
  async changePid(userId, newPid) {
    const n = Math.floor(Number(newPid));
    if (!(n >= 1 && n <= 999999999)) {
      return { error: 'ID - число от 1 до 999999999' };
    }
    const acc = await this.get(userId);
    if (!acc) {
      return { error: 'Игрок не найден' };
    }
    if (acc.pid === n) {
      return { account: acc };
    }
    if (!(await this.store.setNX(pidKey(n), userId))) {
      return { error: `ID ${n} уже занят` };
    }
    const old = acc.pid;
    const r = await this.mutate(userId, (a) => {
      a.pid = n;
      return {};
    });
    if (old) {
      await this.store.del(pidKey(old));
    }
    return r;
  }

  // Удалить аккаунт насовсем.
  async deleteAccount(userId) {
    const acc = await this.get(userId);
    if (!acc) {
      return { error: 'Игрок не найден' };
    }
    await this.store.del(accountKey(userId));
    if (acc.pid) {
      await this.store.del(pidKey(acc.pid));
    }
    await this.store.del(photoKey(userId));
    return { ok: true };
  }

  // Столы, которые закрылись, пока игрок за ними сидел: вернуть фишки на счёт.
  // roomHasPlayer(code) - сидит ли ещё игрок за этим столом.
  async returnFromClosedTables(userId, roomHasPlayer) {
    const acc = await this.get(userId);
    if (!acc) {
      return;
    }
    const now = Date.now();
    for (const [code, entry] of Object.entries(acc.tables || {})) {
      // Свежие записи не трогаем: игрок может прямо сейчас садиться за стол.
      if (now - entry.at < 2 * 60 * 1000) {
        continue;
      }
      if (await roomHasPlayer(code)) {
        continue;
      }
      await this.mutate(userId, (a) => {
        const e = a.tables[code];
        if (!e || e.at !== entry.at) {
          return { noWrite: true };
        }
        a.balance += e.stack;
        delete a.tables[code];
        return {};
      });
    }
  }
}

export const MAX_PHOTO_BASE64 = 200000; // ~150 КБ картинки

const FRAME_NAMES = {
  gold: 'Золото', silver: 'Серебро', neon: 'Неон', ocean: 'Океан', rose: 'Роза',
  newyear: 'Новый год', halloween: 'Хэллоуин', valentine: 'Валентинка', cosmos: 'Космос', spring: 'Весна',
};

export function frameName(id, cat = null) {
  if (FRAME_NAMES[id]) {
    return FRAME_NAMES[id];
  }
  const f = cat ? findFrame(cat, id) : null;
  return f ? f.name : id;
}

function upgradePromo(p) {
  p.mode = p.mode || 'uses';
  p.until = p.until || 0;
  p.usd = p.usd || 0;
  p.chips = p.chips || 0;
  p.frames = p.frames || [];
  p.titles = p.titles || [];
  p.avatars = p.avatars || [];
  p.designs = p.designs || [];
  p.decks = p.decks || [];
  p.usedBy = p.usedBy || [];
  return p;
}

function promoExpired(p, now) {
  return p.mode === 'until' && now > p.until;
}

function promoMessage(promo, cat) {
  const parts = [];
  if (promo.chips > 0) {
    parts.push(`${promo.chips} фишек`);
  }
  if (promo.usd > 0) {
    parts.push(formatUsd(promo.usd));
  }
  for (const f of promo.frames) {
    parts.push(`рамка «${frameName(f, cat)}»`);
  }
  for (const t of promo.titles) {
    const title = findTitle(cat, t);
    parts.push(`приписка «${title ? title.text : t}»`);
  }
  for (const a of promo.avatars) {
    const item = findAvatar(cat, a);
    parts.push(`аватарка «${item ? item.name : a}»`);
  }
  for (const d of promo.designs) {
    parts.push(designName(d).toLowerCase());
  }
  for (const deck of promo.decks) {
    parts.push(`колода «${deckName(deck)}» (все 52 карты)`);
  }
  return parts.length ? `Получено: ${parts.join(', ')}` : 'Промокод принят';
}

// Для кейсов и админки.
export { accountKey, CARD_CODES, mediaKey, refreshAchievements, upgrade };
