import 'dart:math';

import 'package:flutter/material.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import 'card_widget.dart';
import 'design.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'shell.dart';
import 'widgets.dart';

// Вкладка «Магазин»: кейсы за доллары. В кейсах - карты колод, рамки, приписки, аватарки.
class ShopScreen extends StatefulWidget {
  final bool active;

  const ShopScreen({super.key, required this.active});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  List<Map<String, dynamic>> cases = [];
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    currentAccount.addListener(onAccount);
    load();
  }

  @override
  void didUpdateWidget(covariant ShopScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      load(quiet: true);
    }
  }

  @override
  void dispose() {
    currentAccount.removeListener(onAccount);
    super.dispose();
  }

  void onAccount() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        loading = true;
      });
    }
    loadCatalog();
    Map<String, dynamic> r = await accountCall('shop');
    if (!mounted) {
      return;
    }
    setState(() {
      loading = false;
      error = r['ok'] == true ? '' : (r['error'] ?? 'Ошибка').toString();
      cases = [for (Object? x in (r['cases'] as List<dynamic>?) ?? const []) x as Map<String, dynamic>];
    });
  }

  Future<void> openDetails(Map<String, dynamic> c) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (context) => CaseScreen(info: c)));
    load(quiet: true);
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? a = currentAccount.value;
    List<Widget> items = [
      Row(
        children: [
          Expanded(child: Text('Магазин', style: TextStyle(color: d.text, fontSize: 30, fontWeight: FontWeight.w900))),
          GestureDetector(
            onTap: () => shellTab.value = tabBank,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: const Color(0x337CE38B), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.attach_money_rounded, color: Color(0xFF7CE38B), size: 20),
                  Text(a == null ? '—' : formatUsd(a.usd).replaceFirst('\$', ''),
                      style: const TextStyle(color: Color(0xFF7CE38B), fontSize: 17, fontWeight: FontWeight.w900)),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text('Кейсы с карточками колод, рамками, приписками и аватарками.', style: TextStyle(color: d.textMuted, fontSize: 14)),
      const SizedBox(height: 16),
    ];
    if (loading && cases.isEmpty) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else if (error.isNotEmpty) {
      items.add(Text(error, style: TextStyle(color: d.text)));
    } else if (cases.isEmpty) {
      items.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Icon(Icons.inventory_2_outlined, size: 56, color: d.textMuted),
            const SizedBox(height: 10),
            Text('Скоро здесь появятся кейсы', style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w700)),
          ],
        ),
      ));
    } else {
      items.add(LayoutBuilder(builder: (context, constraints) {
        double w = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (int i = 0; i < cases.length; i++)
              Appear(
                delayMs: min(i, 8) * 50,
                child: SizedBox(width: w, child: CaseTile(info: cases[i], onTap: () => openDetails(cases[i]))),
              ),
          ],
        );
      }));
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ScreenBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: load,
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 24), children: items),
          ),
        ),
      ),
    );
  }
}

String caseLimitText(Map<String, dynamic> c) {
  String mode = (c['mode'] ?? 'forever').toString();
  if (c['status'] == 'soldout') {
    return 'Sold out';
  }
  if (mode == 'until') {
    DateTime t = DateTime.fromMillisecondsSinceEpoch(jsonInt(c['until']));
    String two(int v) => v.toString().padLeft(2, '0');
    return 'до ${two(t.day)}.${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }
  if (mode == 'count') {
    int left = max(0, jsonInt(c['limit']) - jsonInt(c['opened']));
    return 'осталось $left из ${jsonInt(c['limit'])}';
  }
  return 'бессрочно';
}

// Рисунок кейса: сундук цвета кейса.
class CaseArt extends StatelessWidget {
  final Color color;
  final double size;

  const CaseArt({super.key, required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: size, height: size * 0.8, child: CustomPaint(painter: _CasePainter(color)));
  }
}

class _CasePainter extends CustomPainter {
  final Color color;

  _CasePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    double w = size.width;
    double h = size.height;
    Color dark = Color.lerp(color, Colors.black, 0.45)!;
    Color light = Color.lerp(color, Colors.white, 0.35)!;
    // Тень.
    canvas.drawOval(Rect.fromLTWH(w * 0.1, h * 0.86, w * 0.8, h * 0.12), Paint()..color = const Color(0x55000000));
    // Корпус.
    RRect body = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, h * 0.38, w * 0.8, h * 0.5), Radius.circular(w * 0.06));
    canvas.drawRRect(body, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color, dark]).createShader(body.outerRect));
    // Крышка.
    RRect lid = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.08, h * 0.16, w * 0.84, h * 0.26), Radius.circular(w * 0.08));
    canvas.drawRRect(lid, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [light, color]).createShader(lid.outerRect));
    // Золотые полосы и замок.
    Paint gold = Paint()..color = const Color(0xFFFFD86B);
    canvas.drawRect(Rect.fromLTWH(w * 0.22, h * 0.16, w * 0.07, h * 0.72), gold);
    canvas.drawRect(Rect.fromLTWH(w * 0.71, h * 0.16, w * 0.07, h * 0.72), gold);
    RRect lock = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.42, h * 0.34, w * 0.16, h * 0.2), Radius.circular(w * 0.03));
    canvas.drawRRect(lock, gold);
    canvas.drawCircle(Offset(w * 0.5, h * 0.43), w * 0.025, Paint()..color = dark);
    // Блик.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.13, h * 0.19, w * 0.3, h * 0.05), Radius.circular(w * 0.03)),
      Paint()..color = const Color(0x44FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _CasePainter oldDelegate) => oldDelegate.color != color;
}

class CaseTile extends StatelessWidget {
  final Map<String, dynamic> info;
  final VoidCallback onTap;

  const CaseTile({super.key, required this.info, required this.onTap});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color color = parseHexColor((info['color'] ?? '#7C4DFF').toString());
    bool soldOut = info['status'] == 'soldout';
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withAlpha(110), d.surface],
          ),
          border: Border.all(color: color.withAlpha(160), width: 1.5),
        ),
        padding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: Opacity(opacity: soldOut ? 0.45 : 1, child: CaseArt(color: color, size: 110))),
                const SizedBox(height: 6),
                Text(
                  (info['name'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: d.text, fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(caseLimitText(info), textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 12)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: soldOut ? const Color(0x33FFFFFF) : const Color(0xFF2FBF71),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    soldOut ? 'SOLD OUT' : formatUsd(jsonInt(info['price'])),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            if (soldOut)
              Positioned(
                top: 18,
                left: -26,
                child: Transform.rotate(
                  angle: -0.6,
                  child: Container(
                    width: 120,
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    color: const Color(0xFFE53935),
                    child: const Text('SOLD OUT', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Как выглядит предмет из кейса (в списке, на ленте рулетки и в результате).
class DropView extends StatelessWidget {
  final Map<String, dynamic> drop;
  final double size;

  const DropView({super.key, required this.drop, required this.size});

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? a = currentAccount.value;
    switch ((drop['kind'] ?? '').toString()) {
      case 'card':
        String code = (drop['card'] ?? '').toString();
        String deck = (drop['deck'] ?? 'classic').toString();
        return code.isEmpty ? CardBack(width: size * 0.62, skin: deck) : CardFace(code: code, width: size * 0.62, skin: deck);
      case 'frame':
        return AvatarView(spec: a?.avatar ?? 'icon:3', name: a?.name ?? '', size: size * 0.8, frame: (drop['id'] ?? 'none').toString());
      case 'title':
        return SizedBox(
          width: size * 1.3,
          child: Center(child: TitleChip(text: (drop['name'] ?? '').toString(), fontSize: size * 0.13, color: (drop['color'] ?? 'gold').toString())),
        );
      case 'avatar':
        return AvatarView(spec: (drop['url'] ?? '').toString(), name: (drop['name'] ?? '').toString(), size: size * 0.8);
      case 'chips':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.toll_rounded, color: const Color(0xFFFFC45C), size: size * 0.45),
            Text(formatChips(jsonInt(drop['amount'])), style: TextStyle(color: d.text, fontSize: size * 0.15, fontWeight: FontWeight.w900)),
          ],
        );
      case 'usd':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.attach_money_rounded, color: const Color(0xFF7CE38B), size: size * 0.45),
            Text(formatUsd(jsonInt(drop['cents'])), style: TextStyle(color: d.text, fontSize: size * 0.15, fontWeight: FontWeight.w900)),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

// Кейс: что внутри, шансы, гарант, открыть.
class CaseScreen extends StatefulWidget {
  final Map<String, dynamic> info;

  const CaseScreen({super.key, required this.info});

  @override
  State<CaseScreen> createState() => _CaseScreenState();
}

class _CaseScreenState extends State<CaseScreen> {
  late Map<String, dynamic> info = widget.info;
  bool opening = false;

  Future<void> open() async {
    setState(() {
      opening = true;
    });
    telegramHaptic('medium');
    Map<String, dynamic> r = await accountCall('open', {'caseId': info['id']});
    if (!mounted) {
      return;
    }
    if (r['ok'] != true || r['drop'] == null) {
      setState(() {
        opening = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((r['error'] ?? 'Ошибка').toString())));
      return;
    }
    Map<String, dynamic> drop = r['drop'] as Map<String, dynamic>;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => RouletteDialog(info: info, drop: drop),
    );
    // Обновим витрину (остаток, гарант).
    Map<String, dynamic> shop = await accountCall('shop');
    if (!mounted) {
      return;
    }
    for (Object? x in (shop['cases'] as List<dynamic>?) ?? const []) {
      Map<String, dynamic> c = x as Map<String, dynamic>;
      if (c['id'] == info['id']) {
        info = c;
      }
    }
    setState(() {
      opening = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Color color = parseHexColor((info['color'] ?? '#7C4DFF').toString());
    bool soldOut = info['status'] == 'soldout';
    int price = jsonInt(info['price']);
    AccountInfo? a = currentAccount.value;
    bool enough = a != null && a.usd >= price;
    List<dynamic> drops = (info['drops'] as List<dynamic>?) ?? const [];
    Object? pity = info['pity'];
    int cashback = jsonInt(info['cashback']);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text((info['name'] ?? '').toString())),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
            children: [
              Center(child: Appear(fromScale: 0.7, child: CaseArt(color: color, size: 190))),
              const SizedBox(height: 6),
              Text(caseLimitText(info), textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 14)),
              if (pity is int) ...[
                const SizedBox(height: 6),
                Text(
                  pity == 0 ? 'Гарант: в этом открытии точно новая карта!' : 'Гарант: новая карта не позже чем через ${pity + 1} откр.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFFC45C), fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ],
              if (cashback > 0)
                Text('Повторка — кешбэк ${formatUsd(cashback)}', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 13)),
              const SizedBox(height: 14),
              AccentButton(
                label: soldOut ? 'SOLD OUT' : (opening ? 'Открываем…' : 'Открыть за ${formatUsd(price)}'),
                icon: soldOut ? Icons.block_rounded : Icons.lock_open_rounded,
                onPressed: soldOut || opening || !enough ? null : open,
              ),
              if (!soldOut && !enough)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(
                    onPressed: () {
                      shellTab.value = tabBank;
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    child: Text('Не хватает долларов — обменять фишки в банке', style: TextStyle(color: d.accent2)),
                  ),
                ),
              const SizedBox(height: 20),
              Text('Что внутри', style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              for (Object? x in drops)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
                    child: Row(
                      children: [
                        SizedBox(width: 64, height: 64, child: Center(child: DropView(drop: x as Map<String, dynamic>, size: 64))),
                        const SizedBox(width: 12),
                        Expanded(child: Text((x['name'] ?? '').toString(), style: TextStyle(color: d.text, fontSize: 15, fontWeight: FontWeight.w700))),
                        Text(
                          '${((x['chance'] as num? ?? 0) * 100).toStringAsFixed(((x['chance'] as num? ?? 0) * 100) < 1 ? 2 : 1)}%',
                          style: TextStyle(color: d.textMuted, fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Рулетка: лента предметов крутится и останавливается на выпавшем.
class RouletteDialog extends StatefulWidget {
  final Map<String, dynamic> info;
  final Map<String, dynamic> drop;

  const RouletteDialog({super.key, required this.info, required this.drop});

  @override
  State<RouletteDialog> createState() => _RouletteDialogState();
}

class _RouletteDialogState extends State<RouletteDialog> with SingleTickerProviderStateMixin {
  static const double tile = 92;
  static const int winIndex = 36;
  late final AnimationController controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 5200));
  late final List<Map<String, dynamic>> strip;
  late final double jitter;
  bool done = false;
  int lastTick = -1;

  @override
  void initState() {
    super.initState();
    Random random = Random();
    List<Map<String, dynamic>> drops = [
      for (Object? x in (widget.info['drops'] as List<dynamic>?) ?? const []) x as Map<String, dynamic>,
    ];
    double total = drops.fold(0.0, (s, x) => s + ((x['weight'] as num?) ?? 1).toDouble());
    Map<String, dynamic> pick() {
      double r = random.nextDouble() * total;
      for (Map<String, dynamic> x in drops) {
        r -= ((x['weight'] as num?) ?? 1).toDouble();
        if (r < 0) {
          return x;
        }
      }
      return drops.isEmpty ? widget.drop : drops.last;
    }

    strip = [for (int i = 0; i < winIndex + 5; i++) i == winIndex ? widget.drop : pick()];
    jitter = (random.nextDouble() - 0.5) * tile * 0.7;
    controller.addListener(() {
      // Щелчки на каждом предмете.
      int tick = (controller.value * winIndex).floor();
      if (tick != lastTick) {
        lastTick = tick;
        telegramHaptic('light');
      }
    });
    controller.forward().whenComplete(() {
      if (mounted) {
        telegramHaptic('heavy');
        setState(() {
          done = true;
        });
      }
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    Map<String, dynamic> drop = widget.drop;
    bool isNew = drop['isNew'] == true;
    int cashback = jsonInt(drop['cashback']);
    String name = (drop['kind'] == 'card') ? '${drop['cardName'] ?? ''} · ${drop['name'] ?? ''}' : (drop['name'] ?? '').toString();
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: tile + 24,
              child: LayoutBuilder(builder: (context, constraints) {
                double center = constraints.maxWidth / 2;
                return ClipRect(
                  child: Stack(
                    children: [
                      AnimatedBuilder(
                        animation: controller,
                        builder: (context, child) {
                          double t = Curves.easeOutQuart.transform(controller.value);
                          double offset = t * (winIndex * tile + jitter * (1 - t * 0.0));
                          double x0 = center - tile / 2 - offset;
                          return Stack(
                            children: [
                              for (int i = 0; i < strip.length; i++)
                                if (x0 + i * tile > -tile && x0 + i * tile < constraints.maxWidth)
                                  Positioned(
                                    left: x0 + i * tile,
                                    top: 12,
                                    width: tile - 6,
                                    height: tile,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: d.background.withAlpha(200),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: d.surfaceBorder),
                                      ),
                                      child: Center(child: DropView(drop: i == winIndex && done ? drop : {...strip[i], 'card': ''}, size: tile * 0.9)),
                                    ),
                                  ),
                            ],
                          );
                        },
                      ),
                      // Указатель по центру.
                      Positioned(
                        left: center - 1.5,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 3, color: const Color(0xFFFFD54A)),
                      ),
                    ],
                  ),
                );
              }),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: !done
                  ? Padding(
                      key: const ValueKey<String>('spin'),
                      padding: const EdgeInsets.all(18),
                      child: Text('Крутим…', style: TextStyle(color: d.textMuted, fontSize: 16)),
                    )
                  : Padding(
                      key: const ValueKey<String>('result'),
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                      child: Column(
                        children: [
                          Appear(fromScale: 0.4, child: SizedBox(height: 140, child: Center(child: DropView(drop: drop, size: 150)))),
                          const SizedBox(height: 10),
                          Text(name, textAlign: TextAlign.center, style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text(
                            isNew ? (drop['forced'] == true ? 'Новая! (гарант)' : 'Новая!') : (cashback > 0 ? 'Повторка — кешбэк ${formatUsd(cashback)}' : 'Повторка'),
                            style: TextStyle(color: isNew ? const Color(0xFF7CE38B) : const Color(0xFFFFC45C), fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (done) TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Забрать')),
      ],
    );
  }
}
