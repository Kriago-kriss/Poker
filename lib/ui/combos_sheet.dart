import 'package:flutter/material.dart';

import 'card_widget.dart';
import 'design.dart';
import 'motion.dart';

// Подсказка: все комбинации покера от сильной к слабой, с примерами.
class _Combo {
  final int category; // как в hand_eval: 8 - стрит-флеш ... 0 - старшая карта; 9 - роял-флеш
  final String name;
  final String text;
  final List<String> example;
  final int core; // сколько первых карт примера составляют комбинацию

  const _Combo(this.category, this.name, this.text, this.example, this.core);
}

const List<_Combo> _combos = [
  _Combo(9, 'Роял-флеш', 'Туз, король, дама, валет и десятка одной масти', ['As', 'Ks', 'Qs', 'Js', 'Ts'], 5),
  _Combo(8, 'Стрит-флеш', 'Пять карт подряд одной масти', ['9h', '8h', '7h', '6h', '5h'], 5),
  _Combo(7, 'Каре', 'Четыре карты одного ранга', ['Qs', 'Qh', 'Qd', 'Qc', '7s'], 4),
  _Combo(6, 'Фулл-хаус', 'Тройка и пара', ['Ks', 'Kh', 'Kd', '4c', '4s'], 5),
  _Combo(5, 'Флеш', 'Пять карт одной масти, не подряд', ['Ad', 'Jd', '8d', '6d', '2d'], 5),
  _Combo(4, 'Стрит', 'Пять карт подряд, масти любые. Туз может быть и единицей: A-2-3-4-5', ['Tc', '9d', '8s', '7h', '6c'], 5),
  _Combo(3, 'Тройка', 'Три карты одного ранга', ['8s', '8h', '8d', 'Kc', '3s'], 3),
  _Combo(2, 'Две пары', 'Две пары разных рангов', ['Js', 'Jd', '5c', '5h', 'As'], 4),
  _Combo(1, 'Пара', 'Две карты одного ранга', ['Ah', 'Ad', '9c', '6s', '2h'], 2),
  _Combo(0, 'Старшая карта', 'Ничего не собрано — решает самая старшая карта', ['Ac', 'Jd', '8h', '5s', '3c'], 1),
];

// category - текущая комбинация игрока (или -1), royal - если это роял-флеш.
void showCombosSheet(BuildContext context, {int category = -1, bool royal = false}) {
  int current = royal ? 9 : category;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      PokerDesign d = designOf(sheetContext);
      Color mark = d.goldFrame ? d.accentLight : d.accent;
      List<Widget> rows = [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'Из 7 карт (2 ваших + 5 на столе) берутся лучшие 5. Сильнее — выше. '
            'При одинаковой комбинации побеждает старшая карта.',
            style: TextStyle(color: d.textMuted, fontSize: 14),
          ),
        ),
      ];
      for (int i = 0; i < _combos.length; i++) {
        _Combo c = _combos[i];
        bool isCurrent = c.category == current;
        rows.add(Appear(
          delayMs: 30 * i,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: isCurrent ? mark.withAlpha(36) : (d.goldFrame ? const Color(0x33000000) : d.background),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isCurrent ? mark : d.surfaceBorder, width: isCurrent ? 2 : 1),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(color: d.textMuted, fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(c.name, style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800)),
                          if (isCurrent) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: mark, borderRadius: BorderRadius.circular(8)),
                              child: Text('у вас', style: TextStyle(color: d.onAccent, fontSize: 12, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(c.text, style: TextStyle(color: d.textMuted, fontSize: 13)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (int k = 0; k < c.example.length; k++)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: CardFace(
                                code: c.example[k],
                                width: 34,
                                highlight: k < c.core ? mark : null,
                                dimmed: k >= c.core,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
      }
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Комбинации', style: TextStyle(color: d.text, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: rows,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
