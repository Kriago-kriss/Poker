import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/discovery.dart';
import '../net/invite_code.dart';
import '../storage.dart';
import 'design.dart';
import 'table_screen.dart';
import 'widgets.dart';

// «Войти по коду»: ввод кода приглашения, список столов рядом и вход по IP.
class FindTableScreen extends StatefulWidget {
  final SavedSettings settings;

  const FindTableScreen({super.key, required this.settings});

  @override
  State<FindTableScreen> createState() => _FindTableScreenState();
}

class _FindTableScreenState extends State<FindTableScreen> {
  List<FoundTable> tables = [];
  bool scanning = false;
  bool joining = false;
  List<String> myIps = [];
  final TextEditingController codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    startScan();
  }

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> startScan() async {
    if (scanning) {
      return;
    }
    setState(() {
      scanning = true;
      tables = [];
    });
    List<String> ips = await myIpAddresses();
    if (!mounted) {
      return;
    }
    setState(() {
      myIps = ips;
    });
    await scanNetwork((FoundTable table) {
      if (!mounted) {
        return;
      }
      setState(() {
        tables.add(table);
      });
    });
    if (!mounted) {
      return;
    }
    setState(() {
      scanning = false;
    });
  }

  Future<void> join(String ip) async {
    widget.settings.lastIp = ip;
    await widget.settings.save();
    if (!mounted) {
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) => TableScreen(
        host: ip,
        playerId: widget.settings.playerId,
        name: widget.settings.name,
        hostToken: '',
        server: null,
      ),
    ));
  }

  Future<void> joinByCode() async {
    String code = codeController.text.trim().toUpperCase();
    if (decodeInviteCode(code) == null) {
      showMessage('Неверный код. Код состоит из 4 символов, например K7M4');
      return;
    }
    setState(() {
      joining = true;
    });
    String? ip = await findHostByCode(code);
    if (!mounted) {
      return;
    }
    setState(() {
      joining = false;
    });
    if (ip == null) {
      showMessage('Стол с кодом $code не найден. Проверьте, что вы в одной Wi-Fi сети с хозяином.');
      return;
    }
    join(ip);
  }

  Future<void> askIp() async {
    TextEditingController ipController = TextEditingController(text: widget.settings.lastIp);
    String? ip = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Вход по IP'),
          content: TextField(
            controller: ipController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '192.168.1.5'),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(ipController.text.trim());
              },
              child: const Text('Войти'),
            ),
          ],
        );
      },
    );
    ipController.dispose();
    if (ip == null || ip.isEmpty) {
      return;
    }
    if (ip.split('.').length != 4) {
      showMessage('Введите IP в виде 192.168.1.5');
      return;
    }
    FoundTable? table = await checkHost(ip);
    if (!mounted) {
      return;
    }
    if (table == null) {
      showMessage('По адресу $ip стол не найден');
      return;
    }
    join(ip);
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    List<Widget> items = [];

    // Ввод кода.
    items.add(Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        children: [
          Text('Код приглашения', style: TextStyle(color: d.textMuted, fontSize: 16)),
          const SizedBox(height: 6),
          TextField(
            controller: codeController,
            maxLength: 4,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseFormatter()],
            style: TextStyle(color: d.text, fontSize: 48, fontWeight: FontWeight.w900, letterSpacing: 8),
            decoration: const InputDecoration(
              hintText: 'K7M4',
              counterText: '',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onSubmitted: (value) {
              joinByCode();
            },
          ),
        ],
      ),
    ));
    items.add(const SizedBox(height: 12));
    items.add(AccentButton(
      label: joining ? 'Ищем стол…' : 'Войти',
      icon: Icons.login_rounded,
      onPressed: joining ? null : joinByCode,
    ));
    items.add(const SizedBox(height: 22));
    items.add(const SpadeDivider());
    items.add(const SizedBox(height: 14));

    // Столы рядом.
    items.add(Row(
      children: [
        Expanded(
          child: Text(
            'Столы рядом',
            style: TextStyle(color: d.text, fontSize: 19, fontWeight: FontWeight.w800),
          ),
        ),
        if (scanning)
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: d.accent),
          )
        else
          IconButton(
            onPressed: startScan,
            icon: Icon(Icons.refresh, color: d.accent2),
            tooltip: 'Искать снова',
          ),
      ],
    ));
    items.add(const SizedBox(height: 8));
    for (FoundTable table in tables) {
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              join(table.ip);
            },
            child: Panel(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  PlayerAvatar(name: table.tableName, colorIndex: table.ip.hashCode, size: 46),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          table.tableName,
                          style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Игроки ${table.players}/${table.maxPlayers} · блайнды ${table.smallBlind}/${table.bigBlind}',
                          style: TextStyle(color: d.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: d.accent2),
                ],
              ),
            ),
          ),
        ),
      ));
    }
    if (!scanning && tables.isEmpty) {
      items.add(Text(
        'Рядом столов не найдено. Попросите у хозяина код — он написан у него на экране. '
        'Все должны быть в одной Wi-Fi сети.',
        style: TextStyle(color: d.textMuted),
      ));
    }
    if (scanning && tables.isEmpty) {
      items.add(Text('Ищем столы в сети…', style: TextStyle(color: d.textMuted)));
    }
    items.add(const SizedBox(height: 14));
    items.add(Center(
      child: TextButton(
        onPressed: askIp,
        child: Text('Войти по IP-адресу', style: TextStyle(color: d.accent2)),
      ),
    ));
    if (myIps.isNotEmpty) {
      items.add(Center(
        child: Text(
          'Ваш IP: ${myIps.join(', ')}',
          style: TextStyle(color: d.textMuted, fontSize: 12),
        ),
      ));
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Войти по коду')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: items,
          ),
        ),
      ),
    );
  }
}

// Делает буквы кода заглавными прямо при вводе.
class UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
