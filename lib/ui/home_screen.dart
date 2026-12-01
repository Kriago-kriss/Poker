import 'package:flutter/material.dart';

import '../storage.dart';
import 'create_table_screen.dart';
import 'find_table_screen.dart';

// Первый экран: имя игрока и две кнопки - создать стол или найти стол.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  SavedSettings? settings;
  final TextEditingController nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadSettings();
  }

  Future<void> loadSettings() async {
    SavedSettings loaded = await SavedSettings.load();
    if (!mounted) {
      return;
    }
    setState(() {
      settings = loaded;
      nameController.text = loaded.name;
    });
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  // Проверяем имя и сохраняем его. Возвращает false, если имя пустое.
  Future<bool> saveName() async {
    String name = nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала введите своё имя')),
      );
      return false;
    }
    settings!.name = name;
    await settings!.save();
    return true;
  }

  Future<void> openCreate() async {
    if (settings == null || !await saveName()) {
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => CreateTableScreen(settings: settings!),
    ));
  }

  Future<void> openFind() async {
    if (settings == null || !await saveName()) {
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => FindTableScreen(settings: settings!),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '♠ ♥ ♣ ♦',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 40, color: Color(0xFFE8C770)),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Покер с друзьями',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Техасский холдем по Wi-Fi',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: Colors.white70),
                ),
                const SizedBox(height: 40),
                TextField(
                  controller: nameController,
                  maxLength: 16,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Ваше имя',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: openCreate,
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Создать стол', style: TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: OutlinedButton.icon(
                    onPressed: openFind,
                    icon: const Icon(Icons.wifi_find),
                    label: const Text('Найти стол', style: TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Все телефоны должны быть в одной Wi-Fi сети '
                  '(или подключены к точке доступа одного из игроков). '
                  'Игра идёт на фишки, без денег.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.white54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
