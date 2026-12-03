import 'dart:math';

import 'package:flutter/material.dart';

import 'package:poker_engine/cards.dart';
import '../net/account.dart';
import '../platform/bridge.dart';
import 'card_widget.dart';
import 'design.dart';
import 'motion.dart';
import 'shell.dart';
import 'widgets.dart';

// Порядок карт в коллекции - как на сервере: пики, червы, бубны, трефы; от двойки до туза.
const String deckRanks = '23456789TJQKA';
const String deckSuits = 'shdc';

String cardCodeAt(int index) => '${deckRanks[index % 13]}${deckSuits[index ~/ 13]}';

const Map<String, String> deckDescriptions = {
  'classic': 'Обычная колода в четыре цвета. Есть у всех.',
  'foxmoon': 'Пятьдесят две героини под луной и золотые лисы на рубашке.',
  'neon': 'Ретро-неон восьмидесятых: светящиеся масти и закат на рубашке.',
  'imperial': 'Чёрный бархат, золото и короны.',
  'stairs': 'Знакомые лица на картинках, золото на тёмном дереве и бесконечная лестница со всевидящим глазом на рубашке.',
  'viim': 'Своя колода группы ВИИМ: знакомые лица на ретро-картинках казино, у каждой масти своя сцена, на рубашке - фишка с пиками.',
};

// Вкладка «Колоды»: собрать колоду из 52 карт, выбрать, какой играть, рассмотреть карты.
class DecksScreen extends StatefulWidget {
  final bool active;

  const DecksScreen({super.key, required this.active});

  @override
  State<DecksScreen> createState() => _DecksScreenState();
}

class _DecksScreenState extends State<DecksScreen> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    currentAccount.addListener(onAccount);
  }

  @override
  void didUpdateWidget(covariant DecksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      accountRequest('get');
    }
  }

  @override
  void dispose() {
    currentAccount.removeListener(onAccount);
    super.dispose();
  }

  void onAccount() {
    // Скрытая вкладка не перестраивается: обновится сама, когда её откроют.
    if (mounted && TickerMode.of(context)) {
      setState(() {});
    }
  }

  Future<void> deckAction(String op, DeckInfo deck) async {
    setState(() {
      busy = true;
    });
    Map<String, dynamic> r = await accountCall('deck', {'op': op, 'deck': deck.id});
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
    });
    if (r['ok'] == true) {
      telegramHaptic(op == 'build' ? 'heavy' : 'medium');
      if (op == 'build') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Колода «${deck.name}» собрана! Теперь её можно использовать.')));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((r['error'] ?? 'Ошибка').toString())));
    }
  }

  void openDeck(DeckInfo deck) {
    Navigator.of(context).push(MaterialPageRoute(builder: (context) => DeckDetailScreen(deckId: deck.id)));
  }

  Widget deckCard(PokerDesign d, AccountInfo a, DeckInfo deck, int i) {
    bool inUse = a.deck == deck.id;
    Color accent = d.goldFrame ? d.accentLight : (d.lightActionBar ? const Color(0xFFFFD54A) : d.accent);
    Widget button;
    if (inUse) {
      button = Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: accent.withAlpha(40), borderRadius: BorderRadius.circular(14), border: Border.all(color: accent)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle_rounded, color: accent, size: 20),
            const SizedBox(width: 6),
            Text('Используется', style: TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.w800)),
          ],
        ),
      );
    } else if (deck.built) {
      button = AccentButton(label: 'Использовать', height: 46, fontSize: 16, onPressed: busy ? null : () => deckAction('use', deck));
    } else if (deck.count >= 52) {
      button = AccentButton(label: 'Собрать', icon: Icons.auto_awesome_rounded, height: 46, fontSize: 16, onPressed: busy ? null : () => deckAction('build', deck));
    } else {
      button = SecondaryButton(label: 'Карты из кейсов', icon: Icons.storefront_rounded, height: 46, fontSize: 15, onPressed: () => shellTab.value = tabShop);
    }
    return Appear(
      delayMs: i * 60,
      child: GestureDetector(
        onTap: () => openDeck(deck),
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: d.surface.withAlpha(d.goldFrame ? 140 : 255),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: inUse ? accent : d.surfaceBorder, width: inUse ? 2.5 : 1),
            boxShadow: inUse ? [BoxShadow(color: accent.withAlpha(70), blurRadius: 18)] : null,
          ),
          child: Row(
            children: [
              SizedBox(width: 118, height: 112, child: DeckFan(skin: deck.id, owned: deck)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(deck.name, style: TextStyle(color: d.text, fontSize: 19, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(deckDescriptions[deck.id] ?? '', style: TextStyle(color: d.textMuted, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    if (!deck.free) ...[
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: deck.count / 52,
                                minHeight: 7,
                                color: deck.count >= 52 ? const Color(0xFF7CE38B) : accent,
                                backgroundColor: const Color(0x33FFFFFF),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('${deck.count}/52', style: TextStyle(color: d.text, fontSize: 13, fontWeight: FontWeight.w800)),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    button,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? a = currentAccount.value;
    List<Widget> items = [
      const TabTitle(
        title: 'Колоды',
        subtitle: 'Выбейте в кейсах все 52 карты колоды, нажмите «Собрать», потом «Использовать». '
            'За столом играют колодой победителя последней раздачи.',
      ),
      const SizedBox(height: 16),
    ];
    if (a == null || a.decks.isEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else {
      for (int i = 0; i < a.decks.length; i++) {
        items.add(deckCard(d, a, a.decks[i], i));
      }
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ScreenBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => accountRequest('get'),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 24), children: items),
          ),
        ),
      ),
    );
  }
}

// Веер из трёх карт колоды и рубашки.
class DeckFan extends StatelessWidget {
  final String skin;
  final DeckInfo? owned;

  const DeckFan({super.key, required this.skin, this.owned});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: 4, top: 10, child: Transform.rotate(angle: -0.22, child: CardBack(width: 58, skin: skin))),
        Positioned(left: 26, top: 4, child: Transform.rotate(angle: -0.05, child: CardFace(code: 'Kh', width: 58, skin: skin))),
        Positioned(left: 50, top: 8, child: Transform.rotate(angle: 0.16, child: CardFace(code: 'As', width: 58, skin: skin))),
      ],
    );
  }
}

// Все 52 карты колоды: собранные - лицом, остальные - тенью.
class DeckDetailScreen extends StatelessWidget {
  final String deckId;

  const DeckDetailScreen({super.key, required this.deckId});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return ValueListenableBuilder<AccountInfo?>(
      valueListenable: currentAccount,
      builder: (context, a, child) {
        DeckInfo? deck = a?.deckById(deckId);
        String name = deck?.name ?? deckNames[deckId] ?? deckId;
        List<int> ownedIdx = [for (int i = 0; i < 52; i++) if (deck == null || deck.has(i)) i];
        // Показываем по мастям, от туза вниз.
        List<int> order = [for (int s = 0; s < 4; s++) for (int r = 12; r >= 0; r--) s * 13 + r];
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(title: Text(name)),
          body: ScreenBackground(
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                children: [
                  Center(child: SizedBox(width: 150, height: 120, child: DeckFan(skin: deckId))),
                  const SizedBox(height: 8),
                  Text(
                    deck == null || deck.free ? 'Все 52 карты' : 'Собрано ${deck.count} из 52',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  Text('Нажмите на карту, чтобы рассмотреть её поближе', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 13)),
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (context, constraints) {
                    double w = (constraints.maxWidth - 6 * 5) / 6;
                    return Wrap(
                      spacing: 5,
                      runSpacing: 6,
                      children: [
                        for (int idx in order)
                          GestureDetector(
                            onTap: ownedIdx.contains(idx)
                                ? () {
                                    Navigator.of(context).push(PageRouteBuilder<void>(
                                      opaque: false,
                                      barrierColor: const Color(0xDD000000),
                                      pageBuilder: (context, a1, a2) => CardViewer(skin: deckId, codes: [for (int i in order) if (ownedIdx.contains(i)) cardCodeAt(i)], start: cardCodeAt(idx)),
                                      transitionsBuilder: (context, anim, a2, child) => FadeTransition(opacity: anim, child: child),
                                    ));
                                  }
                                : null,
                            child: ownedIdx.contains(idx)
                                ? CardFace(code: cardCodeAt(idx), width: w, skin: deckId)
                                : Container(
                                    width: w,
                                    height: w * 1.4,
                                    decoration: BoxDecoration(
                                      color: const Color(0x22000000),
                                      borderRadius: BorderRadius.circular(w * 0.1),
                                      border: Border.all(color: const Color(0x33FFFFFF)),
                                    ),
                                    child: Center(
                                      child: Text(
                                        '${rankLabels[PlayingCard.fromCode(cardCodeAt(idx)).rank]}${suitSymbols[PlayingCard.fromCode(cardCodeAt(idx)).suit]}',
                                        style: const TextStyle(color: Color(0x55FFFFFF), fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                          ),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// Карта крупно: пальцем - покрутить, двумя - приблизить, двойное нажатие - перевернуть.
class CardViewer extends StatefulWidget {
  final String skin;
  final List<String> codes;
  final String start;

  const CardViewer({super.key, required this.skin, required this.codes, required this.start});

  @override
  State<CardViewer> createState() => _CardViewerState();
}

class _CardViewerState extends State<CardViewer> with TickerProviderStateMixin {
  late int index = max(0, widget.codes.indexOf(widget.start));
  double rotX = 0;
  double rotY = 0;
  double scale = 1;
  double baseScale = 1;
  bool back = false;
  late final AnimationController spring = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late final AnimationController flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  double fromX = 0;
  double fromY = 0;

  @override
  void initState() {
    super.initState();
    spring.addListener(() {
      double t = Curves.elasticOut.transform(spring.value);
      setState(() {
        rotX = fromX * (1 - t);
        rotY = fromY * (1 - t);
      });
    });
    flip.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    spring.dispose();
    flip.dispose();
    super.dispose();
  }

  void go(int delta) {
    int next = index + delta;
    if (next < 0 || next >= widget.codes.length) {
      return;
    }
    telegramHaptic('light');
    setState(() {
      index = next;
      back = false;
      flip.value = 0;
      scale = 1;
      rotX = 0;
      rotY = 0;
    });
  }

  void toggleFlip() {
    telegramHaptic('light');
    if (back) {
      flip.reverse();
    } else {
      flip.forward();
    }
    back = !back;
  }

  @override
  Widget build(BuildContext context) {
    Size screen = MediaQuery.of(context).size;
    double cardW = min(screen.width * 0.72, (screen.height - 220) / 1.4);
    String code = widget.codes[index];
    double flipAngle = flip.value * pi;
    bool showBack = flipAngle > pi / 2;
    PlayingCard card = PlayingCard.fromCode(code);
    // Блик бежит по карте, когда её крутят.
    Alignment glare = Alignment((rotY * 2).clamp(-1.0, 1.0), (-rotX * 2).clamp(-1.0, 1.0));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 30)),
                Expanded(
                  child: Text(
                    '${rankNames[card.rank - 2]} ${suitNamesGenitive[card.suit]}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text('${index + 1}/${widget.codes.length}', style: const TextStyle(color: Colors.white70, fontSize: 15)),
                ),
              ],
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: toggleFlip,
                onScaleStart: (details) {
                  spring.stop();
                  baseScale = scale;
                },
                onScaleUpdate: (details) {
                  setState(() {
                    if (details.pointerCount >= 2) {
                      scale = (baseScale * details.scale).clamp(0.8, 3.0);
                    } else {
                      rotY = (rotY + details.focalPointDelta.dx / 180).clamp(-0.9, 0.9);
                      rotX = (rotX - details.focalPointDelta.dy / 180).clamp(-0.9, 0.9);
                    }
                  });
                },
                onScaleEnd: (details) {
                  fromX = rotX;
                  fromY = rotY;
                  spring.forward(from: 0);
                },
                child: Center(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateX(rotX)
                      ..rotateY(rotY + flipAngle)
                      ..scaleByDouble(scale, scale, 1, 1),
                    child: Stack(
                      children: [
                        showBack
                            ? Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()..rotateY(pi),
                                child: CardBack(width: cardW, skin: widget.skin),
                              )
                            : CardFace(code: code, width: cardW, skin: widget.skin),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(cardW * 0.1),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: glare,
                                    radius: 0.9,
                                    colors: const [Color(0x40FFFFFF), Color(0x00FFFFFF)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Text('Двойное нажатие — перевернуть · двумя пальцами — приблизить', style: TextStyle(color: Colors.white60, fontSize: 12)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Row(
                children: [
                  Visibility(
                    visible: index > 0,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: IconButton.filledTonal(onPressed: () => go(-1), icon: const Icon(Icons.chevron_left_rounded, size: 32)),
                  ),
                  const Spacer(),
                  IconButton.filledTonal(onPressed: toggleFlip, icon: const Icon(Icons.flip_rounded, size: 26)),
                  const Spacer(),
                  Visibility(
                    visible: index < widget.codes.length - 1,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: IconButton.filledTonal(onPressed: () => go(1), icon: const Icon(Icons.chevron_right_rounded, size: 32)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const List<String> rankNames = ['Двойка', 'Тройка', 'Четвёрка', 'Пятёрка', 'Шестёрка', 'Семёрка', 'Восьмёрка', 'Девятка', 'Десятка', 'Валет', 'Дама', 'Король', 'Туз'];
const List<String> suitNamesGenitive = ['пик', 'червей', 'бубен', 'треф'];
