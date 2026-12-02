import 'package:flutter/material.dart';

import '../net/account.dart';
import 'design.dart';
import 'profile_art.dart';
import 'table_screen.dart';
import 'widgets.dart';

// Настройки нового стола. Стол создаётся на сервере, а друзья входят по его коду.
class CreateTableScreen extends StatefulWidget {
  final bool publicDefault; // открыли из вкладки «Комнаты»

  const CreateTableScreen({super.key, this.publicDefault = false});

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  final TextEditingController tableNameController = TextEditingController();
  final TextEditingController stackController = TextEditingController(text: '1000');
  final TextEditingController smallBlindController = TextEditingController(text: '10');
  final TextEditingController bigBlindController = TextEditingController(text: '20');
  int turnSeconds = 30;
  bool isPublic = false;

  @override
  void initState() {
    super.initState();
    isPublic = widget.publicDefault;
    tableNameController.text = isPublic ? 'Открытый стол' : 'Стол друзей';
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

  void openTable() {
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
    // Заменяем этот экран на экран стола - он и создаст стол на сервере.
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) => TableScreen(enter: {
        'type': 'create',
        'tableName': tableName,
        'smallBlind': smallBlind,
        'bigBlind': bigBlind,
        'startStack': stack,
        'turnSeconds': turnSeconds,
        'public': isPublic,
      }),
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
              if (currentAccount.value != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                  child: Text(
                    'Фишки за стол берутся с вашего счёта (на счету ${formatChips(currentAccount.value!.balance)}), '
                    'а когда вы выходите — возвращаются на счёт. У друзей так же.',
                    style: TextStyle(color: d.textMuted, fontSize: 13),
                  ),
                ),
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
              const SizedBox(height: 18),
              Panel(
                padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                child: Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isPublic,
                    activeThumbColor: d.goldFrame ? d.accentLight : d.accent,
                    title: Text('Публичная комната', style: TextStyle(color: d.text, fontSize: 17, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      isPublic ? 'Стол виден всем во вкладке «Комнаты» — зайти может любой.' : 'Частный стол: зайти можно только по коду или приглашению.',
                      style: TextStyle(color: d.textMuted, fontSize: 13),
                    ),
                    onChanged: (bool v) {
                      setState(() {
                        isPublic = v;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 24),
              AccentButton(
                label: 'Открыть стол',
                icon: Icons.play_arrow_rounded,
                onPressed: openTable,
              ),
              const SizedBox(height: 16),
              Text(
                'После создания стола появится код и кнопка «Пригласить» — '
                'отправьте приглашение друзьям в Telegram.',
                style: TextStyle(color: d.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
