// Колоды карт. «Классика» есть у всех; остальные собираются по карточкам из кейсов:
// выбить все 52 карты, нажать «Собрать», потом «Использовать».

export const DECKS = [
  { id: 'classic', name: 'Классика', free: true },
  { id: 'foxmoon', name: 'Лисья луна' },
  { id: 'neon', name: 'Неоновая ночь' },
  { id: 'imperial', name: 'Имперское золото' },
  { id: 'stairs', name: 'Бесконечная лестница' },
  { id: 'viim', name: 'ВИИМ' },
];

export const RANKS = '23456789TJQKA';
export const SUITS = 'shdc';

// 52 карты: «2s», «Th», «Ad»... Порядок совпадает со строкой из 0 и 1 в аккаунте.
export const CARD_CODES = [];
for (const s of SUITS) {
  for (const r of RANKS) {
    CARD_CODES.push(r + s);
  }
}

export const EMPTY_CARDS = '0'.repeat(52);

export function deckExists(id) {
  return DECKS.some((d) => d.id === id);
}

export function isCollectible(id) {
  return DECKS.some((d) => d.id === id && !d.free);
}

export function cardIndex(code) {
  return CARD_CODES.indexOf(code);
}

export function countCards(bits) {
  let n = 0;
  for (const ch of bits || '') {
    if (ch === '1') {
      n++;
    }
  }
  return n;
}

export function hasCard(bits, index) {
  return (bits || EMPTY_CARDS)[index] === '1';
}

export function setCard(bits, index, on) {
  const b = (bits || EMPTY_CARDS).split('');
  b[index] = on ? '1' : '0';
  return b.join('');
}

export function missingCards(bits) {
  const out = [];
  for (let i = 0; i < 52; i++) {
    if (!hasCard(bits, i)) {
      out.push(i);
    }
  }
  return out;
}

export function deckName(id) {
  const d = DECKS.find((x) => x.id === id);
  return d ? d.name : id;
}

// Карта по-русски: «Туз червей».
const RANK_NAMES = { 2: 'Двойка', 3: 'Тройка', 4: 'Четвёрка', 5: 'Пятёрка', 6: 'Шестёрка', 7: 'Семёрка', 8: 'Восьмёрка',
  9: 'Девятка', T: 'Десятка', J: 'Валет', Q: 'Дама', K: 'Король', A: 'Туз' };
const SUIT_NAMES = { s: 'пик', h: 'червей', d: 'бубен', c: 'треф' };

export function cardName(code) {
  return `${RANK_NAMES[code[0]]} ${SUIT_NAMES[code[1]]}`;
}
