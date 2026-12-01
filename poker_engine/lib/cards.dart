import 'dart:math';

// Карта: ранг от 2 до 14 (11 - валет, 12 - дама, 13 - король, 14 - туз)
// и масть от 0 до 3 (0 - пики, 1 - червы, 2 - бубны, 3 - трефы).
class PlayingCard {
  final int rank;
  final int suit;

  const PlayingCard(this.rank, this.suit);

  // Короткий код карты для передачи по сети, например "Ah" или "Td".
  String get code {
    return rankCodes[rank] + suitCodes[suit];
  }

  static PlayingCard fromCode(String code) {
    int rank = rankCodes.indexOf(code.substring(0, 1));
    int suit = suitCodes.indexOf(code.substring(1, 2));
    return PlayingCard(rank, suit);
  }
}

// Индекс в списке = ранг карты. Первые два элемента пустые.
const List<String> rankCodes = [
  '', '', '2', '3', '4', '5', '6', '7', '8', '9', 'T', 'J', 'Q', 'K', 'A'
];

// Как ранг показывается на карте.
const List<String> rankLabels = [
  '', '', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'
];

const List<String> suitCodes = ['s', 'h', 'd', 'c'];

const List<String> suitSymbols = ['♠', '♥', '♦', '♣'];

// Новая перемешанная колода из 52 карт.
List<PlayingCard> newShuffledDeck(Random random) {
  List<PlayingCard> deck = [];
  for (int suit = 0; suit < 4; suit++) {
    for (int rank = 2; rank <= 14; rank++) {
      deck.add(PlayingCard(rank, suit));
    }
  }
  deck.shuffle(random);
  return deck;
}
