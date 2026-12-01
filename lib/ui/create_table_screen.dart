import 'package:flutter/material.dart';

import '../game/table.dart';
import '../net/server.dart';
import '../storage.dart';
import 'table_screen.dart';

// Настройки нового стола. После "Открыть стол" этот телефон становится сервером.
class CreateTableScreen extends StatefulWidget {
  final SavedSettings settings;

  const CreateTableScreen({super.key, required this.settings});

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  final TextEditingController tableNameController = TextEditingController();
  final TextEditingController stackController = TextEditingController(text: '1000');
  final TextEditingController smallBlindController = TextEditingController(text: '10');
  final TextEditingController bigBlindController = TextEditingController(text: '20');
  int turnSeconds = 30;
  bool starting = false;

  @override
  void initState() {
    super.initState();
    tableNameController.text = 'Стол ${widget.settings.name}';
  }

  @override
  void dispose() {
    tableNameController.dispose();
    stackController.dispose();
    smallBlindController.dispose();
    bigBlindController.dispose();
    super.dispose();
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> openTable() async {
    String tableName = tableNameController.text.trim();
    int stack = int.tryParse(stackController.text.trim()) ?? 0;
    int smallBlind = int.tryParse(smallBlindController.text.trim()) ?? 0;
    int bigBlind = int.tryParse(bigBlindController.text.trim()) ?? 0;
    if (tableName.isEmpty) {
      tableName = 'Покер';
    }
    if (smallBlind <= 0 || bigBlind < smallBlind) {
      showMessage('Большой блайнд должен быть не меньше малого');
      return;
    }
    if (stack < bigBlind * 2) {
      showMessage('Стартовый стек должен быть хотя бы в 2 раза больше большого блайнда');
      return;
    }

    setState(() {
      starting = true;
    });
    PokerTable table = PokerTable(
      smallBlind: smallBlind,
      bigBlind: bigBlind,
      startStack: stack,
      turnSeconds: turnSeconds,
    );
    String hostToken = randomId();
    PokerServer server = PokerServer(tableName: tableName, hostToken: hostToken, table: table);
    try {
      await server.start();
    } catch (e) {
      setState(() {
        starting = false;
      });
      showMessage('Не удалось открыть стол: $e');
      return;
    }
    if (!mounted) {
      await server.stop();
      return;
    }
    // Заменяем этот экран на экран стола.
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) => TableScreen(
        host: '127.0.0.1',
        playerId: widget.settings.playerId,
        name: widget.settings.name,
        hostToken: hostToken,
        server: server,
      ),
    ));
  }

  Widget numberField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget timeChip(int seconds, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: turnSeconds == seconds,
      onSelected: (selected) {
        setState(() {
          turnSeconds = seconds;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новый стол')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextField(
              controller: tableNameController,
              maxLength: 24,
              decoration: const InputDecoration(
                labelText: 'Название стола',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            numberField(stackController, 'Стартовый стек (фишки каждому)'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: numberField(smallBlindController, 'Малый блайнд')),
                const SizedBox(width: 12),
                Expanded(child: numberField(bigBlindController, 'Большой блайнд')),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Время на ход', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                timeChip(15, '15 сек'),
                timeChip(30, '30 сек'),
                timeChip(60, '1 мин'),
                timeChip(0, 'Без лимита'),
              ],
            ),
            const SizedBox(height: 28),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: starting ? null : openTable,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Открыть стол', style: TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Ваш телефон станет «столом»: друзья подключатся к нему по Wi-Fi. '
              'Не закрывайте приложение, пока идёт игра.',
              style: TextStyle(color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }
}
