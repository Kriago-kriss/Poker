import 'cards.dart';

// Результат оценки руки: число для сравнения (больше - сильнее)
// и название комбинации по-русски.
class HandValue {
  final int score;
  final String name;
  final int category; // 0 старшая карта ... 8 стрит-флеш
  final List<PlayingCard> cards; // лучшие 5 карт
  final List<PlayingCard> core; // карты самой комбинации (их подсвечиваем)

  const HandValue(this.score, this.name, {this.category = -1, this.cards = const [], this.core = const []});
}

// Названия комбинаций от старшей к младшей (индекс = 8 - категория).
const List<String> categoryNames = [
  'Старшая карта',
  'Пара',
  'Две пары',
  'Тройка',
  'Стрит',
  'Флеш',
  'Фулл-хаус',
  'Каре',
  'Стрит-флеш',
];

// Названия рангов в разных падежах для красивых подписей.
// Индекс в списке = ранг карты.
const List<String> rankNameSingle = [
  '', '', 'двойка', 'тройка', 'четвёрка', 'пятёрка', 'шестёрка', 'семёрка',
  'восьмёрка', 'девятка', 'десятка', 'валет', 'дама', 'король', 'туз'
];
const List<String> rankNameOf = [
  '', '', 'двойки', 'тройки', 'четвёрки', 'пятёрки', 'шестёрки', 'семёрки',
  'восьмёрки', 'девятки', 'десятки', 'валета', 'дамы', 'короля', 'туза'
];
const List<String> rankNamePlural = [
  '', '', 'двойки', 'тройки', 'четвёрки', 'пятёрки', 'шестёрки', 'семёрки',
  'восьмёрки', 'девятки', 'десятки', 'вальты', 'дамы', 'короли', 'тузы'
];
const List<String> rankNamePluralOf = [
  '', '', 'двоек', 'троек', 'четвёрок', 'пятёрок', 'шестёрок', 'семёрок',
  'восьмёрок', 'девяток', 'десяток', 'вальтов', 'дам', 'королей', 'тузов'
];

// Лучшая комбинация из 5 карт среди 5, 6 или 7 карт.
HandValue evaluateBest(List<PlayingCard> cards) {
  HandValue best = const HandValue(-1, '');
  int n = cards.length;
  // Перебираем все наборы из 5 карт (для 7 карт это 21 вариант).
  for (int a = 0; a < n; a++) {
    for (int b = a + 1; b < n; b++) {
      for (int c = b + 1; c < n; c++) {
        for (int d = c + 1; d < n; d++) {
          for (int e = d + 1; e < n; e++) {
            List<PlayingCard> five = [cards[a], cards[b], cards[c], cards[d], cards[e]];
            HandValue value = evaluateFive(five);
            if (value.score > best.score) {
              best = value;
            }
          }
        }
      }
    }
  }
  return best;
}

// Оценка ровно 5 карт.
// Категории: 0 старшая карта, 1 пара, 2 две пары, 3 тройка, 4 стрит,
// 5 флеш, 6 фулл-хаус, 7 каре, 8 стрит-флеш.
HandValue evaluateFive(List<PlayingCard> five) {
  // Ранги по убыванию.
  List<int> ranks = [];
  for (PlayingCard card in five) {
    ranks.add(card.rank);
  }
  ranks.sort((x, y) => y.compareTo(x));

  // Флеш: все карты одной масти.
  bool isFlush = true;
  for (PlayingCard card in five) {
    if (card.suit != five[0].suit) {
      isFlush = false;
    }
  }

  // Стрит: 5 разных рангов подряд. Особый случай A-2-3-4-5 (старшая - пятёрка).
  bool allDifferent = ranks.toSet().length == 5;
  bool isStraight = false;
  int straightHigh = 0;
  if (allDifferent && ranks[0] - ranks[4] == 4) {
    isStraight = true;
    straightHigh = ranks[0];
  }
  if (allDifferent && ranks[0] == 14 && ranks[1] == 5 && ranks[2] == 4 && ranks[3] == 3 && ranks[4] == 2) {
    isStraight = true;
    straightHigh = 5;
  }

  // Сколько раз встречается каждый ранг.
  Map<int, int> counts = {};
  for (int rank in ranks) {
    counts[rank] = (counts[rank] ?? 0) + 1;
  }
  // Группы рангов: сначала по количеству, потом по старшинству.
  List<int> groups = counts.keys.toList();
  groups.sort((x, y) {
    int byCount = counts[y]!.compareTo(counts[x]!);
    if (byCount != 0) {
      return byCount;
    }
    return y.compareTo(x);
  });

  int category;
  List<int> kickers;
  String name;

  if (isStraight && isFlush) {
    category = 8;
    kickers = [straightHigh];
    if (straightHigh == 14) {
      name = 'Роял-флеш';
    } else {
      name = 'Стрит-флеш до ${rankNameOf[straightHigh]}';
    }
  } else if (counts[groups[0]] == 4) {
    category = 7;
    kickers = [groups[0], groups[1]];
    name = 'Каре ${rankNamePluralOf[groups[0]]}';
  } else if (counts[groups[0]] == 3 && counts[groups[1]] == 2) {
    category = 6;
    kickers = [groups[0], groups[1]];
    name = 'Фулл-хаус: ${rankNamePlural[groups[0]]} и ${rankNamePlural[groups[1]]}';
  } else if (isFlush) {
    category = 5;
    kickers = ranks;
    name = 'Флеш до ${rankNameOf[ranks[0]]}';
  } else if (isStraight) {
    category = 4;
    kickers = [straightHigh];
    name = 'Стрит до ${rankNameOf[straightHigh]}';
  } else if (counts[groups[0]] == 3) {
    category = 3;
    kickers = [groups[0], groups[1], groups[2]];
    name = 'Тройка ${rankNamePluralOf[groups[0]]}';
  } else if (counts[groups[0]] == 2 && counts[groups[1]] == 2) {
    category = 2;
    kickers = [groups[0], groups[1], groups[2]];
    name = 'Две пары: ${rankNamePlural[groups[0]]} и ${rankNamePlural[groups[1]]}';
  } else if (counts[groups[0]] == 2) {
    category = 1;
    kickers = [groups[0], groups[1], groups[2], groups[3]];
    name = 'Пара ${rankNamePluralOf[groups[0]]}';
  } else {
    category = 0;
    kickers = ranks;
    name = 'Старшая карта: ${rankNameSingle[ranks[0]]}';
  }

  // Упаковываем категорию и кикеры в одно число: по 4 бита на ранг.
  int score = category;
  for (int i = 0; i < 5; i++) {
    int kicker = 0;
    if (i < kickers.length) {
      kicker = kickers[i];
    }
    score = score * 16 + kicker;
  }

  // Карты самой комбинации: для пары - две карты пары, для стрита - все пять и т.д.
  List<PlayingCard> core;
  if (category == 8 || category == 6 || category == 5 || category == 4) {
    core = List<PlayingCard>.of(five);
  } else if (category == 7 || category == 3 || category == 1) {
    core = five.where((card) => card.rank == groups[0]).toList();
  } else if (category == 2) {
    core = five.where((card) => card.rank == groups[0] || card.rank == groups[1]).toList();
  } else {
    core = five.where((card) => card.rank == ranks[0]).take(1).toList();
  }
  return HandValue(score, name, category: category, cards: List<PlayingCard>.of(five), core: core);
}
