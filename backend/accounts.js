// Аккаунты игроков: фишки на счету, бонус раз в 4 часа, статистика, звания, аватарка и рамка,
// приписки и достижения, промокоды и права администратора.
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';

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

// ------------------------------------------------------------ аватарки и рамки

export const AVATAR_COUNT = 24;

// Рамки. «Без рамки» есть у всех; рамки рангов открываются с рангом; остальные - особые:
// их выдаёт администратор (по ID игрока или через промокод).
export const GRANT_FRAMES = ['gold', 'silver', 'neon', 'ocean', 'rose', 'newyear', 'halloween', 'valentine', 'cosmos', 'spring'];
export const FRAMES = [{ id: 'none', level: 1 }];
for (let rank = 0; rank < RANK_COUNT; rank++) {
  FRAMES.push({ id: `rank${rank}`, level: rank * LEVELS_PER_RANK + 1 });
}
for (const id of GRANT_FRAMES) {
  FRAMES.push({ id, grant: true });
}

// ------------------------------------------------------------ приписки (титулы)

// Особые приписки - только от администратора.
export const SPECIAL_TITLES = [
  { id: 'vash', text: 'Ващ-Ващ' },
  { id: 'dron', text: 'Дрон' },
  { id: 'vocal', text: 'Куратор Вокала' },
  { id: 'stasyan', text: 'Это Стасян' },
  { id: 'alko', text: 'Алкоголик' },
  { id: 'random', text: 'Рандомный тип' },
  { id: 'dem', text: 'Тот самый дем' },
  { id: 'temtem', text: 'Тём-Тём' },
  { id: 'normal', text: 'Нооормааальнооо' },
  { id: 'buhnem', text: 'Чё бухнем' },
];

// Приписки-достижения: открываются сами.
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
  { id: 'officer', text: 'Офицер', desc: 'Дослужиться до младшего лейтенанта', goal: 9, value: (a) => levelInfo(a.xp).level },
  { id: 'general', text: 'Генерал', desc: 'Дослужиться до генерал-майора', goal: 16, value: (a) => levelInfo(a.xp).level },
  { id: 'marshal', text: 'Маршал', desc: 'Дослужиться до маршала', goal: 20, value: (a) => levelInfo(a.xp).level },
  { id: 'legend', text: 'Легенда', desc: 'Дойти до чёрного ранга', goal: 181, value: (a) => levelInfo(a.xp).level },
];

// Открыть достижения, которые уже заработаны (открытые не закрываются).
function refreshAchievements(acc) {
  for (const a of ACHIEVEMENTS) {
    if (!acc.unlocked.includes(a.id) && a.value(acc) >= a.goal) {
      acc.unlocked.push(a.id);
    }
  }
}

export function titleText(acc) {
  if (!acc.title) {
    return '';
  }
  const special = SPECIAL_TITLES.find((t) => t.id === acc.title);
  if (special) {
    return acc.titles.includes(special.id) ? special.text : '';
  }
  const ach = ACHIEVEMENTS.find((t) => t.id === acc.title);
  return ach && acc.unlocked.includes(ach.id) ? ach.text : '';
}

function hashCode(text) {
  let h = 0;
  for (const ch of text) {
    h = (h * 31 + ch.codePointAt(0)) | 0;
  }
  return Math.abs(h);
}

// Аватарка для стола: своё фото из галереи, фото из Telegram или встроенная картинка.
export function tableAvatar(acc) {
  if (acc.avatar === 'photo' && acc.photoV) {
    return `api/avatar?u=${acc.id}&p=${acc.photoV}`;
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
export function frameOf(acc) {
  const f = FRAMES.find((x) => x.id === acc.frame);
  if (!f) {
    return 'none';
  }
  if (f.grant && !acc.frames.includes(f.id)) {
    return 'none';
  }
  if (f.level && levelInfo(acc.xp).level < f.level) {
    return 'none';
  }
  return f.id;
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
    avatar: '', // '' - по умолчанию, 'tg' - фото из Telegram, 'photo' - своё фото, 'icon:N' - встроенная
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
  acc.ach = { foldWins: 0, allInWins: 0, flush: 0, fullHouse: 0, quads: 0, straightFlush: 0, royal: 0, bigPot: 0, ...(acc.ach || {}) };
  acc.isAdmin = acc.isAdmin === true;
  acc.photoV = acc.photoV || '';
  acc.pid = acc.pid || 0;
  if (acc.peak === undefined) {
    acc.peak = Math.max(0, acc.xp); // лучший чистый выигрыш; звание растёт, когда он растёт
  }
  return acc;
}

// То, что видит сам игрок.
export function publicAccount(acc, now = Date.now()) {
  upgrade(acc);
  let atTables = 0;
  for (const entry of Object.values(acc.tables || {})) {
    atTables += entry.stack;
  }
  const nextBonusAt = acc.bonusAt + BONUS_INTERVAL_MS;
  return {
    id: acc.id,
    pid: acc.pid,
    name: acc.name,
    isAdmin: acc.isAdmin,
    balance: acc.balance,
    atTables,
    bonusAmount: BONUS_AMOUNT,
    bonusReady: now >= nextBonusAt,
    bonusInMs: Math.max(0, nextBonusAt - now),
    stats: { hands: acc.hands, wins: acc.wins, won: acc.won, lost: acc.lost, net: acc.net },
    level: levelInfo(acc.xp),
    avatar: tableAvatar(acc),
    avatarChoice: acc.avatar || (acc.photo ? 'tg' : ''),
    hasPhoto: acc.photo !== '',
    customPhoto: acc.photoV ? `api/avatar?u=${acc.id}&p=${acc.photoV}` : '',
    frame: frameOf(acc),
    frames: acc.frames,
    title: acc.title,
    titleText: titleText(acc),
    titles: acc.titles,
    achievements: ACHIEVEMENTS.map((a) => ({
      id: a.id,
      text: a.text,
      desc: a.desc,
      goal: a.goal,
      value: Math.min(a.goal, a.value(acc)),
      unlocked: acc.unlocked.includes(a.id),
    })),
  };
}

// Что видит администратор об игроке.
export function adminAccount(acc) {
  const pub = publicAccount(acc);
  pub.lastSeen = acc.seenAt || acc.createdAt || 0;
  return pub;
}

export class Accounts {
  constructor(store, { startBalance = START_BALANCE } = {}) {
    this.store = store;
    this.startBalance = startBalance; // для проверок можно дать больше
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
      pid = PID_START + (await this.store.incr('poker:seq:pid'));
    }
    const r = await this.mutate(userId, (acc, now) => {
      acc.name = name;
      acc.photo = photo;
      acc.pid = acc.pid || pid;
      acc.seenAt = now;
      return {};
    }, { name });
    if (!existing || !existing.pid) {
      await this.store.set(pidKey(r.account.pid), userId);
    }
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

  async setProfile(userId, { avatar, frame, title } = {}) {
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
        } else {
          return { noWrite: true, error: 'Такой аватарки нет' };
        }
      }
      if (frame !== undefined) {
        const f = FRAMES.find((x) => x.id === frame);
        if (!f) {
          return { noWrite: true, error: 'Такой рамки нет' };
        }
        if (f.grant && !acc.frames.includes(f.id)) {
          return { noWrite: true, error: 'Эту рамку можно получить только по промокоду' };
        }
        if (f.level && level < f.level) {
          return { noWrite: true, error: 'Эта рамка откроется с новым рангом' };
        }
        acc.frame = frame;
      }
      if (title !== undefined) {
        if (title === '') {
          acc.title = '';
        } else if (SPECIAL_TITLES.some((t) => t.id === title)) {
          if (!acc.titles.includes(title)) {
            return { noWrite: true, error: 'Эта приписка выдаётся только по промокоду' };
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

  // Ввести промокод. Особый код делает игрока администратором.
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
    const key = promoKey(code);
    let promo = null;
    for (let attempt = 0; ; attempt++) {
      const cur = await this.store.getDoc(key);
      if (!cur) {
        return { error: 'Такого промокода нет' };
      }
      promo = JSON.parse(cur.text);
      if (promo.usedBy.includes(userId)) {
        return { error: 'Вы уже вводили этот промокод' };
      }
      if (promo.uses <= 0) {
        return { error: 'Промокод закончился' };
      }
      promo.uses -= 1;
      promo.usedBy.push(userId);
      const r = await this.store.casDoc(key, cur.v, JSON.stringify(promo));
      if (r.ok) {
        break;
      }
      if (attempt >= 10) {
        return { error: 'Попробуйте ещё раз' };
      }
    }
    if (promo.uses <= 0) {
      await this.store.del(key); // использования кончились - промокода больше нет
    }
    const r = await this.mutate(userId, (acc) => {
      acc.balance += promo.chips;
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
      return {};
    });
    return { ...r, message: promoMessage(promo) };
  }

  // ------------------------------------------------------------ промокоды (для админа)

  async listPromos() {
    const keys = await this.store.keys('poker:promo:');
    const out = [];
    for (const key of keys) {
      const cur = await this.store.getDoc(key);
      if (cur) {
        const p = JSON.parse(cur.text);
        out.push({ code: p.code, uses: p.uses, chips: p.chips, frames: p.frames, titles: p.titles, used: p.usedBy.length });
      }
    }
    out.sort((a, b) => a.code.localeCompare(b.code));
    return out;
  }

  async savePromo({ code, uses, chips, frames, titles }) {
    const c = normalizePromo(code);
    if (c.length < 3) {
      return { error: 'Промокод - от 3 букв или цифр' };
    }
    if (isAdminCode(String(code))) {
      return { error: 'Этот код занят' };
    }
    const u = Math.floor(Number(uses));
    if (!(u >= 1 && u <= 100000)) {
      return { error: 'Число использований - от 1 до 100000' };
    }
    const ch = Math.floor(Number(chips) || 0);
    if (ch < 0 || ch > 1e9) {
      return { error: 'Неверное число фишек' };
    }
    const fr = [...new Set((frames || []).filter((f) => GRANT_FRAMES.includes(f)))];
    const ti = [...new Set((titles || []).filter((t) => SPECIAL_TITLES.some((x) => x.id === t)))];
    if (ch === 0 && fr.length === 0 && ti.length === 0) {
      return { error: 'Добавьте в промокод фишки, рамку или приписку' };
    }
    const key = promoKey(c);
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.store.getDoc(key);
      const old = cur ? JSON.parse(cur.text) : null;
      const promo = { code: c, uses: u, chips: ch, frames: fr, titles: ti, usedBy: old ? old.usedBy : [], createdAt: old ? old.createdAt : Date.now() };
      const r = await this.store.casDoc(key, cur ? cur.v : 0, JSON.stringify(promo));
      if (r.ok) {
        return { ok: true, promo: { code: c, uses: u, chips: ch, frames: fr, titles: ti, used: promo.usedBy.length } };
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

export function frameName(id) {
  return FRAME_NAMES[id] || id;
}

function promoMessage(promo) {
  const parts = [];
  if (promo.chips > 0) {
    parts.push(`${promo.chips} фишек`);
  }
  for (const f of promo.frames) {
    parts.push(`рамка «${frameName(f)}»`);
  }
  for (const t of promo.titles) {
    const title = SPECIAL_TITLES.find((x) => x.id === t);
    parts.push(`приписка «${title ? title.text : t}»`);
  }
  return parts.length ? `Получено: ${parts.join(', ')}` : 'Промокод принят';
}
