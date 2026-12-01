// Действия администратора: фишки, статистика, звание, рамки, приписки, промокоды.
import {
  adminAccount,
  ACHIEVEMENTS,
  GRANT_FRAMES,
  levelInfo,
  levelThreshold,
  MAX_LEVEL,
  SPECIAL_TITLES,
} from './accounts.js';

function int(value) {
  const n = Math.floor(Number(value));
  return Number.isFinite(n) ? n : null;
}

// Короткая строчка для списка игроков.
function summary(acc) {
  return {
    pid: acc.pid,
    name: acc.name,
    balance: acc.balance,
    level: levelInfo(acc.xp).level,
    isAdmin: acc.isAdmin,
    lastSeen: acc.seenAt || acc.createdAt || 0,
  };
}

async function changeUser(accounts, body, fn) {
  const userId = await accounts.userIdByPid(body.pid);
  if (!userId) {
    return { error: 'Игрок с таким ID не найден' };
  }
  const r = await accounts.mutate(userId, fn);
  if (r.missing) {
    return { error: 'Игрок с таким ID не найден' };
  }
  if (r.error) {
    return { error: r.error };
  }
  return { user: adminAccount(r.account) };
}

export async function adminAction(accounts, action, body) {
  switch (action) {
    case 'meta':
      return {
        frames: GRANT_FRAMES,
        titles: SPECIAL_TITLES,
        achievements: ACHIEVEMENTS.map((a) => ({ id: a.id, text: a.text })),
        maxLevel: MAX_LEVEL,
      };

    case 'users': {
      const query = String(body.query || '').trim().toLowerCase();
      let list = (await accounts.listAccounts()).filter((a) => a.pid);
      if (query) {
        list = list.filter((a) => String(a.pid).includes(query) || (a.name || '').toLowerCase().includes(query));
      }
      list.sort((a, b) => (b.seenAt || 0) - (a.seenAt || 0));
      return { users: list.slice(0, 200).map(summary), total: list.length };
    }

    case 'user': {
      const userId = await accounts.userIdByPid(body.pid);
      const acc = userId ? await accounts.get(userId) : null;
      return acc ? { user: adminAccount(acc) } : { error: 'Игрок с таким ID не найден' };
    }

    // amount > 0 - выдать, amount < 0 - забрать (не ниже нуля).
    case 'chips': {
      const amount = int(body.amount);
      if (!amount || Math.abs(amount) > 1e10) {
        return { error: 'Укажите количество фишек' };
      }
      return changeUser(accounts, body, (acc) => {
        acc.balance = Math.max(0, acc.balance + amount);
      });
    }

    case 'stats': {
      const fields = ['hands', 'wins', 'won', 'lost'];
      const values = {};
      for (const f of fields) {
        if (body[f] !== undefined) {
          const v = int(body[f]);
          if (v === null || v < 0 || v > 1e12) {
            return { error: 'Неверное значение статистики' };
          }
          values[f] = v;
        }
      }
      return changeUser(accounts, body, (acc) => {
        Object.assign(acc, values);
        acc.wins = Math.min(acc.wins, acc.hands);
        acc.net = acc.won - acc.lost;
        acc.peak = Math.max(acc.peak, acc.net); // звание меняется отдельно
      });
    }

    case 'level': {
      const level = int(body.level);
      if (!level || level < 1 || level > MAX_LEVEL) {
        return { error: `Уровень - от 1 до ${MAX_LEVEL}` };
      }
      return changeUser(accounts, body, (acc) => {
        acc.xp = levelThreshold(level);
      });
    }

    case 'frame': {
      const frame = String(body.frame || '');
      if (!GRANT_FRAMES.includes(frame)) {
        return { error: 'Такой рамки нет' };
      }
      return changeUser(accounts, body, (acc) => {
        acc.frames = acc.frames.filter((f) => f !== frame);
        if (body.give) {
          acc.frames.push(frame);
        } else if (acc.frame === frame) {
          acc.frame = 'none';
        }
      });
    }

    case 'title': {
      const title = String(body.title || '');
      if (!SPECIAL_TITLES.some((t) => t.id === title)) {
        return { error: 'Такой приписки нет' };
      }
      return changeUser(accounts, body, (acc) => {
        acc.titles = acc.titles.filter((t) => t !== title);
        if (body.give) {
          acc.titles.push(title);
        } else if (acc.title === title) {
          acc.title = '';
        }
      });
    }

    case 'promos':
      return { promos: await accounts.listPromos() };

    case 'promoSave':
      return accounts.savePromo(body);

    case 'promoDelete':
      await accounts.deletePromo(body.code);
      return { promos: await accounts.listPromos() };

    default:
      return { error: 'Неизвестное действие' };
  }
}
