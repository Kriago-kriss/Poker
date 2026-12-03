import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/account.dart';
import '../platform/bridge.dart';
import 'design.dart';
import 'motion.dart';
import 'profile_art.dart';
import 'widgets.dart';

// Доллары из строки «12.34» или «12,34» -> центы.
int? parseUsdCents(String text) {
  String t = text.trim().replaceAll(' ', '').replaceAll(' ', '').replaceAll(',', '.').replaceAll('\$', '');
  if (t.isEmpty) {
    return null;
  }
  double? v = double.tryParse(t);
  if (v == null || v <= 0) {
    return null;
  }
  return (v * 100).round();
}

// Доллары с точностью до миллионных: центы с долями -> «$0.0042».
String preciseUsd(double cents) {
  String text = (cents / 100).toStringAsFixed(6);
  // Лишние нули в конце не нужны, но два знака после точки оставляем.
  while (text.endsWith('0') && text.indexOf('.') < text.length - 3) {
    text = text.substring(0, text.length - 1);
  }
  return '\$$text';
}

// Вкладка «Банк»: обмен фишек на доллары и обратно, накопления с доходом каждый час.
class BankScreen extends StatefulWidget {
  final bool active;

  const BankScreen({super.key, required this.active});

  @override
  State<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends State<BankScreen> {
  final TextEditingController exchange = TextEditingController();
  final TextEditingController saving = TextEditingController();
  bool buyMode = true; // фишки -> доллары
  bool busy = false;
  Timer? ticker;
  int refreshedAt = 0;

  @override
  void initState() {
    super.initState();
    currentAccount.addListener(onAccount);
    exchange.addListener(onAccount);
    accountRequest('get');
    // Отсчёт до начисления; пришло время - забираем новые накопления.
    ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !widget.active || !TickerMode.of(context)) {
        return;
      }
      AccountInfo? a = currentAccount.value;
      if (a != null && a.savings > 0 && DateTime.now().isAfter(a.savingsNextAt().add(const Duration(seconds: 2)))) {
        int lastRefresh = refreshedAt;
        int nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastRefresh > 15000) {
          refreshedAt = nowMs;
          accountRequest('get');
        }
      }
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant BankScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      accountRequest('get');
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    currentAccount.removeListener(onAccount);
    exchange.dispose();
    saving.dispose();
    super.dispose();
  }

  void onAccount() {
    // Скрытая вкладка не перестраивается: обновится сама, когда её откроют.
    if (mounted && TickerMode.of(context)) {
      setState(() {});
    }
  }

  Future<void> run(String op, int? cents, {String done = ''}) async {
    if (cents == null || cents <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Введите сумму в долларах, например 12.50')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
    });
    Map<String, dynamic> r = await accountCall('bank', {'op': op, 'cents': cents});
    if (!mounted) {
      return;
    }
    setState(() {
      busy = false;
    });
    if (r['ok'] == true) {
      telegramHaptic('medium');
      exchange.clear();
      saving.clear();
      if (done.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((r['error'] ?? 'Ошибка').toString())));
    }
  }

  void setAmount(TextEditingController c, int cents) {
    c.text = (cents / 100).toStringAsFixed(2);
  }

  Widget quick(PokerDesign d, String label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SecondaryButton(label: label, height: 38, fontSize: 14, onPressed: onTap),
      ),
    );
  }

  Widget balanceRow(PokerDesign d, IconData icon, Color color, String label, String value, {String sub = ''}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: color.withAlpha(40), shape: BoxShape.circle),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: d.textMuted, fontSize: 13)),
                Text(value, style: TextStyle(color: d.text, fontSize: 22, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()])),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(color: const Color(0xFF7CE38B), fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    AccountInfo? a = currentAccount.value;
    List<Widget> items = [
      const TabTitle(title: 'Банк', subtitle: '1 \$ = 1000 фишек. Доллары нужны для кейсов в магазине.'),
      const SizedBox(height: 14),
    ];
    if (a == null) {
      items.add(Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: d.accent))));
    } else {
      double savingsNow = a.savingsNow();
      // Шесть знаков после запятой: начисления - миллионные доли доллара.
      String savingsText = '${formatUsd(savingsNow)}${((savingsNow - savingsNow.floor()) * 10000).floor().toString().padLeft(4, '0')}';
      String savingsSub = '';
      if (a.savings > 0) {
        Duration left = a.savingsNextAt().difference(DateTime.now());
        int minutes = max(0, (left.inSeconds / 60).ceil());
        String when = minutes <= 0 ? 'сейчас' : (minutes == 1 ? 'через минуту' : 'через $minutes мин');
        savingsSub = a.savingsNextGain > 0
            ? '+${preciseUsd(a.savingsNextGain)} $when'
            : 'Доход пойдёт, когда деньги пролежат полный час';
      }
      int? cents = parseUsdCents(exchange.text);
      String preview = '';
      if (cents != null) {
        preview = buyMode ? '= ${formatChips(cents * 10)} фишек' : '= ${formatChips(cents * 10)} фишек на счёт';
      }
      items.add(Appear(
        child: Panel(
          child: Column(
            children: [
              balanceRow(d, Icons.toll_rounded, const Color(0xFFFFC45C), 'Фишки', formatChips(a.balance)),
              balanceRow(d, Icons.attach_money_rounded, const Color(0xFF7CE38B), 'Доллары', formatUsd(a.usd)),
              balanceRow(
                d,
                Icons.savings_rounded,
                const Color(0xFF9BE7FF),
                'Накопления',
                savingsText,
                sub: savingsSub,
              ),
            ],
          ),
        ),
      ));
      items.add(const SizedBox(height: 14));
      // Обмен.
      items.add(Appear(
        delayMs: 60,
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Обмен', style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Фишки → \$'), icon: Icon(Icons.south_east_rounded)),
                  ButtonSegment(value: false, label: Text('\$ → фишки'), icon: Icon(Icons.north_west_rounded)),
                ],
                selected: {buyMode},
                onSelectionChanged: (Set<bool> v) {
                  setState(() {
                    buyMode = v.first;
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: exchange,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  labelText: buyMode ? 'Сколько долларов купить' : 'Сколько долларов продать',
                  prefixText: '\$ ',
                  helperText: preview.isEmpty ? null : preview,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  quick(d, '1 \$', () => setAmount(exchange, 100)),
                  quick(d, '10 \$', () => setAmount(exchange, 1000)),
                  quick(d, '100 \$', () => setAmount(exchange, 10000)),
                  quick(d, 'Всё', () => setAmount(exchange, buyMode ? a.balance ~/ 10 : a.usd)),
                ],
              ),
              const SizedBox(height: 12),
              AccentButton(
                label: busy ? '…' : (buyMode ? 'Купить доллары' : 'Продать доллары'),
                height: 52,
                fontSize: 17,
                onPressed: busy ? null : () => run(buyMode ? 'buy' : 'sell', parseUsdCents(exchange.text), done: 'Готово'),
              ),
            ],
          ),
        ),
      ));
      items.add(const SizedBox(height: 14));
      // Накопления.
      items.add(Appear(
        delayMs: 120,
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Накопления', style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'В начале каждого часа с каждого доллара на накоплениях капает ${a.savingsRate.toStringAsFixed(6)} \$ — даже когда вы не в игре. '
                'Доход ложится на накопления и тоже приносит доход. Положенные деньги начинают приносить доход '
                'после первого полного часа. Снять можно в любой момент.',
                style: TextStyle(color: d.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: saving,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w800),
                decoration: const InputDecoration(labelText: 'Сумма', prefixText: '\$ '),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  quick(d, 'Все \$', () => setAmount(saving, a.usd)),
                  quick(d, 'Все накопления', () => setAmount(saving, savingsNow.floor())),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AccentButton(
                      label: 'Положить',
                      height: 50,
                      fontSize: 16,
                      onPressed: busy ? null : () => run('deposit', parseUsdCents(saving.text), done: 'Положено на накопления'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Снять',
                      height: 50,
                      fontSize: 16,
                      onPressed: busy ? null : () => run('withdraw', parseUsdCents(saving.text), done: 'Снято с накоплений'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ));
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
