// Магазин: кейсы за доллары. Кейсы создаёт администратор: что внутри и с каким шансом,
// цена, срок продажи (бессрочно, до даты или N открытий) и кешбэк за повторки.
// Закончившийся кейс не исчезает - он «Sold out», пока администратор не запустит его снова.
import { randomBytes, randomInt } from 'node:crypto';
import { avatarUrl, findAvatar, findTitle } from './catalog.js';
import { frameName, isGrantFrame } from './accounts.js';
import { CARD_CODES, cardName, deckName, hasCard, isCollectible, missingCards, setCard } from './decks.js';

const PITY_OPENS = 10; // за 10 открытий точно одна новая карта

function caseKey(id) {
  return `poker:case:${id}`;
}

export function caseStatus(c, now) {
  if (c.mode === 'until' && now > c.until) {
    return 'soldout';
  }
  if (c.mode === 'count' && c.opened >= c.limit) {
    return 'soldout';
  }
  return 'active';
}

function dropValid(d, cat) {
  switch (d.kind) {
    case 'card':
      return isCollectible(d.deck);
    case 'frame':
      return isGrantFrame(cat, d.id);
    case 'title':
      return findTitle(cat, d.id) !== null;
    case 'avatar':
      return findAvatar(cat, d.id) !== null;
    case 'chips':
      return d.amount > 0;
    case 'usd':
      return d.cents > 0;
    default:
      return false;
  }
}

// Как предмет выглядит в приложении.
export function describeDrop(d, cat) {
  const base = { kind: d.kind, weight: d.weight };
  switch (d.kind) {
    case 'card':
      return { ...base, deck: d.deck, name: `Карта «${deckName(d.deck)}»` };
    case 'frame':
      return { ...base, id: d.id, name: `Рамка «${frameName(d.id, cat)}»` };
    case 'title': {
      const t = findTitle(cat, d.id);
      return { ...base, id: d.id, name: t ? t.text : d.id, color: t ? t.color : 'gold' };
    }
    case 'avatar': {
      const a = findAvatar(cat, d.id);
      return { ...base, id: d.id, name: a ? a.name : d.id, url: a ? avatarUrl(a) : '' };
    }
    case 'chips':
      return { ...base, amount: d.amount, name: `${d.amount} фишек` };
    case 'usd':
      return { ...base, cents: d.cents, name: `$${(d.cents / 100).toFixed(2)}` };
    default:
      return base;
  }
}

function pickWeighted(items) {
  let total = 0;
  for (const d of items) {
    total += d.weight;
  }
  let x = Math.random() * total;
  for (const d of items) {
    x -= d.weight;
    if (x < 0) {
      return d;
    }
  }
  return items[items.length - 1];
}

function cleanDrops(drops, cat) {
  const out = [];
  for (const raw of Array.isArray(drops) ? drops : []) {
    const weight = Number(raw.weight);
    if (!(weight > 0) || weight > 1e6) {
      continue;
    }
    const d = { kind: String(raw.kind || ''), weight };
    if (d.kind === 'card') {
      d.deck = String(raw.deck || '');
    } else if (d.kind === 'frame' || d.kind === 'title' || d.kind === 'avatar') {
      d.id = String(raw.id || '');
    } else if (d.kind === 'chips') {
      d.amount = Math.floor(Number(raw.amount) || 0);
    } else if (d.kind === 'usd') {
      d.cents = Math.floor(Number(raw.cents) || 0);
    }
    if (dropValid(d, cat)) {
      out.push(d);
    }
  }
  return out.slice(0, 40);
}

export class Shop {
  constructor(store, accounts) {
    this.store = store;
    this.accounts = accounts;
  }

  async getCase(id) {
    const cur = await this.store.getDoc(caseKey(id));
    return cur ? { v: cur.v, c: JSON.parse(cur.text) } : null;
  }

  async listCases() {
    const keys = await this.store.keys('poker:case:');
    const out = [];
    for (const key of keys) {
      const cur = await this.store.getDoc(key);
      if (cur) {
        out.push(JSON.parse(cur.text));
      }
    }
    out.sort((a, b) => (a.order || 0) - (b.order || 0) || a.createdAt - b.createdAt);
    return out;
  }

  // Витрина для игрока (или админа): кейсы со статусом, содержимым и шансами.
  async showcase(acc, cat) {
    const now = Date.now();
    const cases = await this.listCases();
    return cases.map((c) => {
      const drops = c.drops.filter((d) => dropValid(d, cat));
      const total = drops.reduce((s, d) => s + d.weight, 0) || 1;
      const hasCards = drops.some((d) => d.kind === 'card');
      return {
        id: c.id,
        name: c.name,
        color: c.color,
        price: c.price,
        mode: c.mode,
        until: c.until,
        limit: c.limit,
        opened: c.opened,
        cashback: c.cashback,
        status: caseStatus(c, now),
        drops: drops.map((d) => ({ ...describeDrop(d, cat), chance: d.weight / total })),
        pity: hasCards && acc ? Math.max(0, PITY_OPENS - 1 - (acc.pity[c.id] || 0)) : null,
      };
    });
  }

  // ---------------------------------------------------------- администратор

  async saveCase(data) {
    const cat = await this.accounts.catalog(true);
    const name = String(data.name || '').replace(/\s+/g, ' ').trim().substring(0, 32);
    if (!name) {
      return { error: 'Введите название кейса' };
    }
    const price = Math.floor(Number(data.price));
    if (!(price >= 1 && price <= 1e10)) {
      return { error: 'Цена - от $0.01' };
    }
    const cashback = Math.max(0, Math.floor(Number(data.cashback) || 0));
    if (cashback > price * 10) {
      return { error: 'Кешбэк слишком большой' };
    }
    const mode = ['forever', 'until', 'count'].includes(data.mode) ? data.mode : 'forever';
    const until = Math.floor(Number(data.until) || 0);
    const limit = Math.floor(Number(data.limit) || 0);
    if (mode === 'until' && until <= Date.now()) {
      return { error: 'Выберите время окончания в будущем' };
    }
    if (mode === 'count' && !(limit >= 1 && limit <= 1e7)) {
      return { error: 'Число открытий - от 1' };
    }
    const drops = cleanDrops(data.drops, cat);
    if (drops.length === 0) {
      return { error: 'Добавьте в кейс хотя бы один предмет' };
    }
    const color = /^#[0-9a-fA-F]{6}$/.test(String(data.color || '')) ? data.color.toUpperCase() : '#7C4DFF';
    const id = data.id ? String(data.id) : `c_${randomBytes(4).toString('hex')}`;
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.getCase(id);
      if (data.id && !cur) {
        return { error: 'Кейс не найден' };
      }
      const old = cur ? cur.c : null;
      const c = {
        id, name, color, price, cashback, mode, until: mode === 'until' ? until : 0, limit: mode === 'count' ? limit : 0,
        opened: old ? old.opened : 0, drops, createdAt: old ? old.createdAt : Date.now(), order: Number(data.order) || 0,
      };
      // Новый срок или лимит больше открытых - кейс снова в продаже.
      const r = await this.store.casDoc(caseKey(id), cur ? cur.v : 0, JSON.stringify(c));
      if (r.ok) {
        return { ok: true, id };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  // Снова в продажу: новый срок или новый лимит (счётчик открытий начинается заново).
  async relaunch(id, { mode, until, limit }) {
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.getCase(id);
      if (!cur) {
        return { error: 'Кейс не найден' };
      }
      const c = cur.c;
      const m = ['forever', 'until', 'count'].includes(mode) ? mode : 'forever';
      if (m === 'until' && !(Number(until) > Date.now())) {
        return { error: 'Выберите время окончания в будущем' };
      }
      if (m === 'count' && !(Number(limit) >= 1)) {
        return { error: 'Число открытий - от 1' };
      }
      c.mode = m;
      c.until = m === 'until' ? Math.floor(Number(until)) : 0;
      c.limit = m === 'count' ? Math.floor(Number(limit)) : 0;
      c.opened = 0;
      const r = await this.store.casDoc(caseKey(id), cur.v, JSON.stringify(c));
      if (r.ok) {
        return { ok: true };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  // Снять с продажи сейчас (кейс остаётся «Sold out»).
  async stop(id) {
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.getCase(id);
      if (!cur) {
        return { error: 'Кейс не найден' };
      }
      const c = cur.c;
      c.mode = 'until';
      c.until = Date.now() - 1;
      const r = await this.store.casDoc(caseKey(id), cur.v, JSON.stringify(c));
      if (r.ok) {
        return { ok: true };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  async deleteCase(id) {
    await this.store.del(caseKey(id));
    return { ok: true };
  }

  // Изменить счётчик открытий (+1 при покупке, -1 если покупка не прошла).
  async countOpen(id, delta) {
    for (let attempt = 0; attempt < 15; attempt++) {
      const cur = await this.getCase(id);
      if (!cur) {
        return { error: 'Кейс не найден' };
      }
      const c = cur.c;
      if (delta > 0 && caseStatus(c, Date.now()) === 'soldout') {
        return { error: 'Sold out' };
      }
      c.opened = Math.max(0, c.opened + delta);
      const r = await this.store.casDoc(caseKey(id), cur.v, JSON.stringify(c));
      if (r.ok) {
        return { ok: true, c };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  // ---------------------------------------------------------- открыть кейс

  async open(userId, caseId) {
    const found = await this.getCase(caseId);
    if (!found) {
      return { error: 'Кейс не найден' };
    }
    const acc0 = await this.accounts.get(userId);
    if (!acc0) {
      return { error: 'Аккаунт не найден' };
    }
    if (acc0.usd < found.c.price) {
      return { error: 'Не хватает долларов — обменяйте фишки в банке' };
    }
    const reserved = await this.countOpen(caseId, 1);
    if (reserved.error) {
      return reserved;
    }
    const c = reserved.c;
    const cat = await this.accounts.catalog();
    const r = await this.accounts.mutate(userId, (acc) => {
      if (acc.usd < c.price) {
        return { noWrite: true, error: 'Не хватает долларов' };
      }
      acc.usd -= c.price;
      acc.ach.cases += 1;
      return { drop: rollDrop(c, acc, cat) };
    });
    if (r.error || !r.drop) {
      await this.countOpen(caseId, -1);
      return { error: r.error || 'Не получилось открыть кейс' };
    }
    return r;
  }
}

// Что выпало. Повторка (карта, рамка, приписка или аватарка, которые уже есть) - кешбэк.
function rollDrop(c, acc, cat) {
  const drops = c.drops.filter((d) => dropValid(d, cat));
  const cardDrops = drops.filter((d) => d.kind === 'card');
  const withMissing = cardDrops.filter((d) => missingCards(acc.cards[d.deck]).length > 0);
  const pity = acc.pity[c.id] || 0;
  let chosen;
  let forced = false;
  if (withMissing.length > 0 && pity >= PITY_OPENS - 1) {
    chosen = withMissing[randomInt(withMissing.length)];
    forced = true; // гарант: новая карта
  } else {
    chosen = pickWeighted(drops);
  }
  const result = describeDrop(chosen, cat);
  let duplicate = false;
  switch (chosen.kind) {
    case 'card': {
      const missing = missingCards(acc.cards[chosen.deck]);
      const index = forced ? missing[randomInt(missing.length)] : randomInt(52);
      result.card = CARD_CODES[index];
      result.cardName = cardName(result.card);
      if (hasCard(acc.cards[chosen.deck], index)) {
        duplicate = true;
      } else {
        acc.cards[chosen.deck] = setCard(acc.cards[chosen.deck], index, true);
      }
      break;
    }
    case 'frame':
      if (acc.frames.includes(chosen.id)) {
        duplicate = true;
      } else {
        acc.frames.push(chosen.id);
      }
      break;
    case 'title':
      if (acc.titles.includes(chosen.id)) {
        duplicate = true;
      } else {
        acc.titles.push(chosen.id);
      }
      break;
    case 'avatar':
      if (acc.avatars.includes(chosen.id)) {
        duplicate = true;
      } else {
        acc.avatars.push(chosen.id);
      }
      break;
    case 'chips':
      acc.balance += chosen.amount;
      break;
    case 'usd':
      acc.usd += chosen.cents;
      break;
    default:
      break;
  }
  if (cardDrops.length > 0) {
    const gotNewCard = chosen.kind === 'card' && !duplicate;
    acc.pity[c.id] = gotNewCard ? 0 : pity + 1;
  }
  result.isNew = !duplicate;
  result.forced = forced;
  result.cashback = 0;
  if (duplicate && c.cashback > 0) {
    acc.usd += c.cashback;
    result.cashback = c.cashback;
  }
  result.pityLeft = cardDrops.length > 0 ? Math.max(0, PITY_OPENS - 1 - acc.pity[c.id]) : null;
  return result;
}

