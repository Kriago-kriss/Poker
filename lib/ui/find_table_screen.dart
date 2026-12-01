import 'package:flutter/material.dart';

import '../net/discovery.dart';
import '../storage.dart';
import 'table_screen.dart';

// Поиск столов в Wi-Fi сети и подключение по IP вручную.
class FindTableScreen extends StatefulWidget {
  final SavedSettings settings;

  const FindTableScreen({super.key, required this.settings});

  @override
  State<FindTableScreen> createState() => _FindTableScreenState();
}

class _FindTableScreenState extends State<FindTableScreen> {
  List<FoundTable> tables = [];
  bool scanning = false;
  List<String> myIps = [];
  final TextEditingController ipController = TextEditingController();

  @override
  void initState() {
    super.initState();
    ipController.text = widget.settings.lastIp;
    startScan();
  }

  @override
  void dispose() {
    ipController.dispose();
    super.dispose();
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

  Future<void> joinByIp() async {
    String ip = ipController.text.trim();
    if (ip.split('.').length != 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите IP в виде 192.168.1.5')),
      );
      return;
    }
    // Сначала проверяем, что там правда есть стол.
    FoundTable? table = await checkHost(ip);
    if (!mounted) {
      return;
    }
    if (table == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('По адресу $ip стол не найден')),
      );
      return;
    }
    join(ip);
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> items = [];

    if (scanning) {
      items.add(const ListTile(
        leading: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
        title: Text('Ищем столы в сети…'),
      ));
    }
    for (FoundTable table in tables) {
      items.add(Card(
        child: ListTile(
          leading: const Icon(Icons.casino, size: 36, color: Color(0xFFE8C770)),
          title: Text(table.tableName, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
            'Игроков: ${table.players} из ${table.maxPlayers} · '
            'блайнды ${table.smallBlind}/${table.bigBlind}\n${table.ip}',
          ),
          isThreeLine: true,
          trailing: const Icon(Icons.arrow_forward),
          onTap: () {
            join(table.ip);
          },
        ),
      ));
    }
    if (!scanning && tables.isEmpty) {
      items.add(const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Столов не найдено.\n\n'
          '• Проверьте, что вы в той же Wi-Fi сети, что и хозяин стола.\n'
          '• Хозяин должен уже открыть стол.\n'
          '• Или введите IP, который показан у хозяина на экране.',
          style: TextStyle(color: Colors.white70),
        ),
      ));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Найти стол'),
        actions: [
          IconButton(
            onPressed: scanning ? null : startScan,
            icon: const Icon(Icons.refresh),
            tooltip: 'Искать снова',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: items,
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              color: const Color(0xFF15261D),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: ipController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'IP хозяина стола',
                            hintText: '192.168.1.5',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: joinByIp,
                        child: const Text('Войти'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    myIps.isEmpty ? 'Нет подключения к сети' : 'Ваш IP: ${myIps.join(', ')}',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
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
