// Новости: пишет администратор, читают все.
import { randomBytes } from 'node:crypto';

const NEWS_KEY = 'poker:news';

// Первая новость - о выходе версии 1.0.
export const RELEASE_NEWS = {
  id: 'release-1-0',
  title: 'Покер с друзьями 1.0 — релиз!',
  text: [
    'Вот и первая полноценная версия. Что уже можно делать:',
    '',
    '♠ Играть в техасский холдем с друзьями: частные столы по коду и публичные комнаты — их видно во вкладке «Комнаты». За полным столом можно заменить бота или посмотреть игру (до 3 зрителей).',
    '♥ Добавлять за стол ботов — они не идеальны, но и проигрывать всё время не будут.',
    '♦ Получать фишки: бонус 10 000 раз в 4 часа и награды за вход 7 дней подряд — до 7 000 фишек в седьмой день.',
    '♣ Доллары и банк: 1 $ = 1000 фишек. Положите доллары на накопления — каждый час с каждого доллара капает 0.000042 $, даже когда вы не в игре.',
    '🎁 Магазин кейсов: карточки колод, рамки, приписки и аватарки. Каждые 10 открытий — точно новая карта, за повторки — кешбэк.',
    '🃏 Колоды: соберите все 52 карты, нажмите «Собрать» и «Использовать». За столом играют картами победителя последней раздачи.',
    '🎖 Звания, достижения, приписки, рамки, своё фото на аватарке и три оформления — Неон, Классика и новое «Релиз».',
    '',
    'Удачи за столом!',
  ].join('\n'),
  at: Date.UTC(2026, 11, 2, 9, 0, 0),
};

function cleanText(value, max) {
  return String(value || '').replace(/\r/g, '').trim().substring(0, max);
}

export class News {
  constructor(store) {
    this.store = store;
  }

  async list() {
    const cur = await this.store.getDoc(NEWS_KEY);
    if (!cur) {
      // Новостей ещё не было - начинаем с новости о релизе.
      const doc = { items: [RELEASE_NEWS] };
      await this.store.casDoc(NEWS_KEY, 0, JSON.stringify(doc));
      return doc.items;
    }
    const items = JSON.parse(cur.text).items || [];
    return items.sort((a, b) => b.at - a.at);
  }

  async mutate(fn) {
    for (let attempt = 0; attempt < 10; attempt++) {
      const cur = await this.store.getDoc(NEWS_KEY);
      const doc = cur ? JSON.parse(cur.text) : { items: [RELEASE_NEWS] };
      const result = fn(doc) || {};
      if (result.error) {
        return result;
      }
      const r = await this.store.casDoc(NEWS_KEY, cur ? cur.v : 0, JSON.stringify(doc));
      if (r.ok) {
        return { ok: true, items: doc.items.sort((a, b) => b.at - a.at) };
      }
    }
    return { error: 'Попробуйте ещё раз' };
  }

  async save({ id, title, text }) {
    const t = cleanText(title, 80);
    const body = cleanText(text, 4000);
    if (!t || !body) {
      return { error: 'Нужны заголовок и текст' };
    }
    return this.mutate((doc) => {
      if (id) {
        const item = doc.items.find((x) => x.id === id);
        if (!item) {
          return { error: 'Новость не найдена' };
        }
        item.title = t;
        item.text = body;
        item.edited = Date.now();
        return {};
      }
      doc.items.push({ id: `n_${randomBytes(4).toString('hex')}`, title: t, text: body, at: Date.now() });
      return {};
    });
  }

  async remove(id) {
    return this.mutate((doc) => {
      doc.items = doc.items.filter((x) => x.id !== id);
    });
  }
}
