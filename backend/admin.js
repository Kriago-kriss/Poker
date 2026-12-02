// Действия администратора: игроки (фишки, доллары, статистика, звание, рамки, приписки,
// аватарки, достижения, карты колод, ID, удаление), каталог, промокоды, кейсы и новости.
import {
  ACHIEVEMENTS,
  adminAccount,
  CARD_CODES,
  GRANT_FRAMES,
  isGrantFrame,
  levelInfo,
  levelThreshold,
  MAX_LEVEL,
  SECRET_DESIGNS,
} from './accounts.js';
import { findAvatar, findTitle, publicCatalog, TITLE_COLORS } from './catalog.js';
import { countCards, DECKS, EMPTY_CARDS, isCollectible, setCard } from './decks.js';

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
    usd: acc.usd,
    level: levelInfo(acc.xp).level,
    isAdmin: acc.isAdmin,
    lastSeen: acc.seenAt || acc.createdAt || 0,
  };
}

function toggle(list, id, give) {
  const rest = list.filter((x) => x !== id);
  if (give) {
    rest.push(id);
  }
  return rest;
}

export async function adminAction(ctx, action, body, me) {
  const { accounts, shop, news } = ctx;
  const cat = await accounts.catalog(true);

  async function changeUser(fn) {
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
    return { user: adminAccount(r.account, cat) };
  }

  switch (action) {
    case 'meta':
      return {
        grantFrames: GRANT_FRAMES,
        catalog: publicCatalog(cat),
        achievements: ACHIEVEMENTS.map((a) => ({ id: a.id, text: a.text, desc: a.desc })),
        decks: DECKS,
        titleColors: TITLE_COLORS,
        maxLevel: MAX_LEVEL,
        designs: SECRET_DESIGNS,
      };

    // ------------------------------------------------------ игроки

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
      return acc ? { user: adminAccount(acc, cat) } : { error: 'Игрок с таким ID не найден' };
    }

    // amount > 0 - выдать, amount < 0 - забрать (не ниже нуля).
    case 'chips': {
      const amount = int(body.amount);
      if (!amount || Math.abs(amount) > 1e12) {
        return { error: 'Укажите количество фишек' };
      }
      return changeUser((acc) => {
        acc.balance = Math.max(0, acc.balance + amount);
      });
    }

    // Доллары в центах.
    case 'usd': {
      const cents = int(body.cents);
      if (!cents || Math.abs(cents) > 1e12) {
        return { error: 'Укажите сумму' };
      }
      return changeUser((acc) => {
        acc.usd = Math.max(0, acc.usd + cents);
      });
    }

    case 'stats': {
      const fields = ['hands', 'wins', 'won', 'lost'];
      const values = {};
      for (const f of fields) {
        if (body[f] !== undefined && body[f] !== null) {
          const v = int(body[f]);
          if (v === null || v < 0 || v > 1e12) {
            return { error: 'Неверное значение статистики' };
          }
          values[f] = v;
        }
      }
      return changeUser((acc) => {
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
      return changeUser((acc) => {
        acc.xp = levelThreshold(level);
      });
    }

    case 'frame': {
      const frame = String(body.frame || '');
      if (!isGrantFrame(cat, frame)) {
        return { error: 'Такой рамки нет' };
      }
      return changeUser((acc) => {
        acc.frames = toggle(acc.frames, frame, body.give);
        if (!body.give && acc.frame === frame) {
          acc.frame = 'none';
        }
      });
    }

    case 'title': {
      const title = String(body.title || '');
      if (!findTitle(cat, title)) {
        return { error: 'Такой приписки нет' };
      }
      return changeUser((acc) => {
        acc.titles = toggle(acc.titles, title, body.give);
        if (!body.give && acc.title === title) {
          acc.title = '';
        }
      });
    }

    case 'avatar': {
      const id = String(body.avatar || '');
      if (!findAvatar(cat, id)) {
        return { error: 'Такой аватарки нет' };
      }
      return changeUser((acc) => {
        acc.avatars = toggle(acc.avatars, id, body.give);
        if (!body.give && acc.avatar === `av:${id}`) {
          acc.avatar = '';
        }
      });
    }

    case 'achievement': {
      const id = String(body.achievement || '');
      if (!ACHIEVEMENTS.some((a) => a.id === id)) {
        return { error: 'Такого достижения нет' };
      }
      return changeUser((acc) => {
        acc.unlocked = toggle(acc.unlocked, id, body.give);
        acc.achRevoked = toggle(acc.achRevoked, id, !body.give);
        if (!body.give && acc.title === id) {
          acc.title = '';
        }
      });
    }

    // Карты колоды: cards - список кодов («As», «Td»…) или 'all'.
    case 'cards': {
      const deck = String(body.deck || '');
      if (!isCollectible(deck)) {
        return { error: 'Такой колоды нет' };
      }
      const codes = body.cards === 'all' ? CARD_CODES : (Array.isArray(body.cards) ? body.cards : []);
      const indexes = codes.map((c) => CARD_CODES.indexOf(String(c))).filter((i) => i >= 0);
      if (indexes.length === 0) {
        return { error: 'Выберите карты' };
      }
      return changeUser((acc) => {
        let bits = acc.cards[deck] || EMPTY_CARDS;
        for (const i of indexes) {
          bits = setCard(bits, i, body.give === true);
        }
        acc.cards[deck] = bits;
        // Не хватает карт - колода больше не собрана.
        if (countCards(bits) < 52) {
          acc.built = acc.built.filter((d) => d !== deck);
          if (acc.deck === deck) {
            acc.deck = 'classic';
          }
        }
      });
    }

    case 'pid': {
      const userId = await accounts.userIdByPid(body.pid);
      if (!userId) {
        return { error: 'Игрок с таким ID не найден' };
      }
      const r = await accounts.changePid(userId, body.newPid);
      return r.error ? r : { user: adminAccount(r.account, cat) };
    }

    case 'deleteUser': {
      const userId = await accounts.userIdByPid(body.pid);
      if (!userId) {
        return { error: 'Игрок с таким ID не найден' };
      }
      if (me && userId === me.id) {
        return { error: 'Нельзя удалить свой аккаунт' };
      }
      return accounts.deleteAccount(userId);
    }

    // ------------------------------------------------------ каталог

    case 'titleSave':
      return withCatalog(await accounts.catalogs.saveTitle(body));
    case 'titleDelete':
      return withCatalog(await accounts.catalogs.deleteTitle(String(body.id || '')));
    case 'frameSave':
      return withCatalog(await accounts.catalogs.saveFrame(body));
    case 'frameDelete':
      return withCatalog(await accounts.catalogs.deleteFrame(String(body.id || '')));
    case 'avatarSave':
      return withCatalog(await accounts.catalogs.saveAvatar(body));
    case 'avatarDelete':
      return withCatalog(await accounts.catalogs.deleteAvatar(String(body.id || '')));

    // ------------------------------------------------------ промокоды

    case 'promos':
      return { promos: await accounts.listPromos() };
    case 'promoSave':
      return accounts.savePromo(body);
    case 'promoDelete':
      await accounts.deletePromo(body.code);
      return { promos: await accounts.listPromos() };

    // ------------------------------------------------------ кейсы

    case 'cases':
      return { cases: await shop.showcase(null, cat) };
    case 'caseGet': {
      const found = await shop.getCase(String(body.id || ''));
      return found ? { case: found.c } : { error: 'Кейс не найден' };
    }
    case 'caseSave':
      return shop.saveCase(body);
    case 'caseRelaunch':
      return shop.relaunch(String(body.id || ''), body);
    case 'caseStop':
      return shop.stop(String(body.id || ''));
    case 'caseDelete':
      return shop.deleteCase(String(body.id || ''));

    // ------------------------------------------------------ новости

    case 'newsSave':
      return news.save(body);
    case 'newsDelete':
      return news.remove(String(body.id || ''));

    default:
      return { error: 'Неизвестное действие' };
  }
}

function withCatalog(r) {
  if (r.error) {
    return r;
  }
  return { ok: true, id: r.id, catalog: r.catalog ? publicCatalog(r.catalog) : null };
}
