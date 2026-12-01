// Аккаунты игроков: фишки на счету, бонус раз в 4 часа, статистика, звания, аватарка и рамка.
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

// Рамки: обычные доступны сразу, рамки рангов - когда игрок дорос до ранга.
export const FRAMES = [
  { id: 'none', level: 1 },
  { id: 'gold', level: 1 },
  { id: 'silver', level: 1 },
  { id: 'neon', level: 1 },
  { id: 'ocean', level: 1 },
  { id: 'rose', level: 1 },
];
for (let rank = 0; rank < RANK_COUNT; rank++) {
  FRAMES.push({ id: `rank${rank}`, level: rank * LEVELS_PER_RANK + 1 });
}

function hashCode(text) {
  let h = 0;
  for (const ch of text) {
    h = (h * 31 + ch.codePointAt(0)) | 0;
  }
  return Math.abs(h);
}

// Аватарка для стола: ссылка на фото из Telegram или номер встроенной картинки.
export function tableAvatar(acc) {
  if (acc.avatar && acc.avatar.startsWith('icon:')) {
    return acc.avatar;
  }
  if (acc.photo) {
    return `api/avatar?u=${acc.id}`;
  }
  return `icon:${hashCode(acc.id) % AVATAR_COUNT}`;
}

// ------------------------------------------------------------ аккаунт

function accountKey(userId) {
  return `poker:acc:${userId}`;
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
    xp: 0, // лучший чистый выигрыш - от него зависит звание
    avatar: '', // '' - по умолчанию, 'tg' - фото из Telegram, 'icon:N' - встроенная
    frame: 'none',
    photo: '', // фото из Telegram
    tables: {}, // фишки за столами: код -> { stack, at }
    createdAt: now,
  };
}

// То, что видит сам игрок.
export function publicAccount(acc, now = Date.now()) {
  let atTables = 0;
  for (const entry of Object.values(acc.tables || {})) {
    atTables += entry.stack;
  }
  const nextBonusAt = acc.bonusAt + BONUS_INTERVAL_MS;
  return {
    id: acc.id,
    name: acc.name,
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
    frame: acc.frame,
  };
}

export class Accounts {
  constructor(store, { startBalance = START_BALANCE } = {}) {
    this.store = store;
    this.startBalance = startBalance; // для проверок можно дать больше
  }

  async get(userId) {
    const cur = await this.store.getDoc(accountKey(userId));
    return cur ? JSON.parse(cur.text) : null;
  }

  // Изменить аккаунт с проверкой версии (повторяем, если кто-то успел раньше).
  // fn(acc, now) меняет acc и возвращает результат; { noWrite: true } - ничего не записывать.
  async mutate(userId, fn, init = null) {
    let cur = await this.store.getDoc(accountKey(userId));
    for (let attempt = 0; attempt < 10; attempt++) {
      const now = Date.now();
      let acc;
      if (cur) {
        acc = JSON.parse(cur.text);
      } else if (init) {
        acc = newAccount(userId, init.name, now, this.startBalance);
      } else {
        return { missing: true };
      }
      const result = fn(acc, now) || {};
      if (result.noWrite && cur) {
        return { ...result, account: acc };
      }
      const text = JSON.stringify(acc);
      const r = await this.store.casDoc(accountKey(userId), cur ? cur.v : 0, text);
      if (r.ok) {
        return { ...result, account: acc };
      }
      cur = r.text ? { v: r.v, text: r.text } : null;
    }
    throw new Error('аккаунт занят');
  }

  // Вход: создать аккаунт, если его нет, обновить имя и фото.
  async touch(userId, name, photo) {
    const r = await this.mutate(userId, (acc) => {
      if (acc.name === name && acc.photo === photo) {
        return { noWrite: true };
      }
      acc.name = name;
      acc.photo = photo;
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

  // Итог раздачи: статистика, звание и сколько фишек теперь за столом.
  // Фишки за столом меняем на delta (а не записываем остаток): докупка могла
  // случиться раньше, чем сюда дошёл итог раздачи.
  async handResult(userId, code, delta, win) {
    return this.mutate(userId, (acc, now) => {
      const before = levelInfo(acc.xp).level;
      acc.hands += 1;
      if (win) {
        acc.wins += 1;
      }
      if (delta > 0) {
        acc.won += delta;
      } else {
        acc.lost -= delta;
      }
      acc.net += delta;
      if (acc.net > acc.xp) {
        acc.xp = acc.net;
      }
      // Запись о столе только обновляем: если игрок уже ушёл, фишки ему уже вернули.
      const entry = acc.tables[code];
      if (entry) {
        entry.stack = Math.max(0, entry.stack + delta);
        entry.at = now;
      }
      return { levelBefore: before, levelAfter: levelInfo(acc.xp).level };
    });
  }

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

  async setProfile(userId, avatar, frame) {
    return this.mutate(userId, (acc) => {
      const level = levelInfo(acc.xp).level;
      if (avatar !== undefined) {
        const m = /^icon:(\d+)$/.exec(avatar);
        if (avatar === 'tg' && acc.photo) {
          acc.avatar = 'tg';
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
        if (level < f.level) {
          return { noWrite: true, error: 'Эта рамка откроется с новым рангом' };
        }
        acc.frame = frame;
      }
      return {};
    });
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
