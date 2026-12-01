import 'package:flutter/material.dart';

import '../game/table.dart';
import '../net/server.dart';
import '../storage.dart';
import 'design.dart';
import 'table_screen.dart';
import 'widgets.dart';

// Настройки нового стола. После «Открыть стол» этот телефон становится сервером.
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
    tableNameController.text = 'Стол друзей';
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
      tableName = 'Стол друзей';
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
    PokerDesign d = designOf(context);
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w700),
      decoration: InputDecoration(labelText: label),
    );
  }

  Widget timeChip(int seconds, String label) {
    PokerDesign d = designOf(context);
    bool selected = turnSeconds == seconds;
    return GestureDetector(
      onTap: () {
        setState(() {
          turnSeconds = seconds;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? d.accent : d.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? d.accent : d.surfaceBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? d.onAccent : d.text,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Новый стол')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: tableNameController,
                maxLength: 24,
                style: TextStyle(color: d.text, fontSize: 18, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(labelText: 'Название стола', counterText: ''),
              ),
              const SizedBox(height: 16),
              numberField(stackController, 'Фишек у каждого на старте'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: numberField(smallBlindController, 'Малый блайнд')),
                  const SizedBox(width: 12),
                  Expanded(child: numberField(bigBlindController, 'Большой блайнд')),
                ],
              ),
              const SizedBox(height: 22),
              Text('Время на ход', style: TextStyle(color: d.textMuted, fontSize: 15)),
              const SizedBox(height: 10),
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
              const SizedBox(height: 30),
              AccentButton(
                label: 'Открыть стол',
                icon: Icons.play_arrow_rounded,
                onPressed: starting ? null : openTable,
              ),
              const SizedBox(height: 16),
              Text(
                'Ваш телефон станет «столом»: друзья подключатся к нему по Wi-Fi. '
                'Не закрывайте приложение, пока идёт игра.',
                style: TextStyle(color: d.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
