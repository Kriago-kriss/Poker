// Каталог, который ведёт администратор: приписки (титулы), свои рамки и общие аватарки.
// Хранится в базе одним документом с версией; картинки - отдельными ключами.
import { randomBytes } from 'node:crypto';

const CATALOG_KEY = 'poker:catalog';
const CACHE_MS = 3000;

export const TITLE_COLORS = ['gold', 'blue', 'pink', 'green', 'purple', 'red', 'silver', 'fire'];

// Особые приписки, с которых начинался каталог (их id уже есть у игроков).
export const SEED_TITLES = [
  { id: 'vash', text: 'Ващ-Ващ', color: 'gold' },
  { id: 'dron', text: 'Дрон', color: 'gold' },
  { id: 'vocal', text: 'Куратор Вокала', color: 'gold' },
  { id: 'stasyan', text: 'Это Стасян', color: 'gold' },
  { id: 'alko', text: 'Алкоголик', color: 'gold' },
  { id: 'random', text: 'Рандомный тип', color: 'gold' },
  { id: 'dem', text: 'Тот самый дем', color: 'gold' },
  { id: 'temtem', text: 'Тём-Тём', color: 'gold' },
  { id: 'normal', text: 'Нооормааальнооо', color: 'gold' },
  { id: 'buhnem', text: 'Чё бухнем', color: 'gold' },
];

export const MAX_MEDIA_BASE64 = 400000; // ~300 КБ картинки

export function mediaKey(id) {
  return `poker:media:${id}`;
}

function emptyCatalog() {
  return { titles: SEED_TITLES.map((t) => ({ ...t })), frames: [], avatars: [] };
}

function newId(prefix) {
  return `${prefix}_${randomBytes(4).toString('hex')}`;
}

function cleanText(value, max) {
  return String(value || '').replace(/\s+/g, ' ').trim().substring(0, max);
}

function cleanColor(value) {
  const s = String(value || '').trim();
  return /^#[0-9a-fA-F]{6}$/.test(s) ? s.toUpperCase() : null;
}

// Картинка от администратора: data:image/...;base64,...
export function parseImage(dataUrl, maxBase64 = MAX_MEDIA_BASE64) {
  const m = /^data:image\/(jpeg|png|webp|gif);base64,([A-Za-z0-9+/=]+)$/.exec(String(dataUrl || ''));
  if (!m) {
    return { error: 'Не получилось прочитать картинку' };
  }
  if (m[2].length > maxBase64) {
    return { error: 'Картинка слишком большая' };
  }
  return { stored: `${m[1]}:${m[2]}` };
}

export class Catalog {
  constructor(store) {
    this.store = store;
    this.cached = null;
    this.cachedAt = 0;
  }

  async load(fresh = false) {
    const now = Date.now();
    if (!fresh && this.cached && now - this.cachedAt < CACHE_MS) {
      return this.cached;
    }
    const cur = await this.store.getDoc(CATALOG_KEY);
    const cat = cur ? JSON.parse(cur.text) : emptyCatalog();
    cat.titles = cat.titles || [];
    cat.frames = cat.frames || [];
    cat.avatars = cat.avatars || [];
    this.cached = cat;
    this.cachedAt = now;
    return cat;
  }

  async mutate(fn) {
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.store.getDoc(CATALOG_KEY);
      const cat = cur ? JSON.parse(cur.text) : emptyCatalog();
      const result = fn(cat) || {};
      if (result.error) {
        return result;
      }
      const r = await this.store.casDoc(CATALOG_KEY, cur ? cur.v : 0, JSON.stringify(cat));
      if (r.ok) {
        this.cached = cat;
        this.cachedAt = Date.now();
        return { ...result, catalog: cat };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  // ---------------------------------------------------------- приписки

  async saveTitle({ id, text, color }) {
    const t = cleanText(text, 28);
    if (t.length < 1) {
      return { error: 'Введите текст приписки' };
    }
    const c = TITLE_COLORS.includes(color) ? color : 'gold';
    return this.mutate((cat) => {
      if (id) {
        const item = cat.titles.find((x) => x.id === id);
        if (!item) {
          return { error: 'Приписка не найдена' };
        }
        item.text = t;
        item.color = c;
        return { id };
      }
      const nid = newId('t');
      cat.titles.push({ id: nid, text: t, color: c });
      return { id: nid };
    });
  }

  async deleteTitle(id) {
    return this.mutate((cat) => {
      cat.titles = cat.titles.filter((x) => x.id !== id);
    });
  }

  // ---------------------------------------------------------- рамки

  // style: { colors: ['#RRGGBB', ...], glow, emoji, count, spin } или картинка поверх аватарки.
  async saveFrame({ id, name, colors, glow, emoji, count, image }) {
    const n = cleanText(name, 24);
    if (!n) {
      return { error: 'Введите название рамки' };
    }
    const cols = (Array.isArray(colors) ? colors : []).map(cleanColor).filter(Boolean).slice(0, 4);
    let stored = null;
    if (image) {
      const img = parseImage(image);
      if (img.error) {
        return img;
      }
      stored = img.stored;
    }
    if (cols.length === 0 && !stored && !id) {
      return { error: 'Выберите цвета рамки или картинку' };
    }
    const style = {
      colors: cols.length ? cols : ['#FFD86B', '#B8860B'],
      glow: glow === true,
      emoji: cleanText(emoji, 4),
      count: Math.max(0, Math.min(12, Math.floor(Number(count) || 0))),
    };
    const fid = id || newId('f');
    const version = randomBytes(3).toString('hex');
    if (stored) {
      await this.store.set(mediaKey(fid), stored);
    }
    return this.mutate((cat) => {
      let item = cat.frames.find((x) => x.id === fid);
      if (id && !item) {
        return { error: 'Рамка не найдена' };
      }
      if (!item) {
        item = { id: fid };
        cat.frames.push(item);
      }
      item.name = n;
      item.style = style;
      if (stored) {
        item.image = version;
      } else if (image === '') {
        item.image = '';
      }
      item.image = item.image || '';
      return { id: fid };
    });
  }

  async deleteFrame(id) {
    await this.store.del(mediaKey(id));
    return this.mutate((cat) => {
      cat.frames = cat.frames.filter((x) => x.id !== id);
    });
  }

  // ---------------------------------------------------------- аватарки

  // free: true - доступна всем; иначе только из кейса, промокода или от администратора.
  async saveAvatar({ id, name, free, image }) {
    const n = cleanText(name, 24) || 'Аватарка';
    let stored = null;
    if (image) {
      const img = parseImage(image);
      if (img.error) {
        return img;
      }
      stored = img.stored;
    }
    if (!id && !stored) {
      return { error: 'Выберите картинку' };
    }
    const aid = id || newId('a');
    const version = randomBytes(3).toString('hex');
    if (stored) {
      await this.store.set(mediaKey(aid), stored);
    }
    return this.mutate((cat) => {
      let item = cat.avatars.find((x) => x.id === aid);
      if (id && !item) {
        return { error: 'Аватарка не найдена' };
      }
      if (!item) {
        item = { id: aid };
        cat.avatars.push(item);
      }
      item.name = n;
      item.free = free === true;
      if (stored) {
        item.v = version;
      }
      return { id: aid };
    });
  }

  async deleteAvatar(id) {
    await this.store.del(mediaKey(id));
    return this.mutate((cat) => {
      cat.avatars = cat.avatars.filter((x) => x.id !== id);
    });
  }
}

export function findTitle(cat, id) {
  return cat.titles.find((t) => t.id === id) || null;
}

export function findFrame(cat, id) {
  return cat.frames.find((f) => f.id === id) || null;
}

export function findAvatar(cat, id) {
  return cat.avatars.find((a) => a.id === id) || null;
}

export function avatarUrl(item) {
  return `api/avatar?m=${item.id}&p=${item.v}`;
}

export function frameImageUrl(item) {
  return item.image ? `api/avatar?m=${item.id}&p=${item.image}` : '';
}

// То, что нужно приложению, чтобы рисовать приписки, рамки и аватарки.
export function publicCatalog(cat) {
  return {
    titles: cat.titles,
    frames: cat.frames.map((f) => ({ id: f.id, name: f.name, style: f.style, image: frameImageUrl(f) })),
    avatars: cat.avatars.map((a) => ({ id: a.id, name: a.name, free: a.free, url: avatarUrl(a) })),
  };
}
