import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'storage.dart';
import 'ui/design.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Игра только в вертикальной ориентации.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Сразу включаем дизайн, который игрок выбрал в прошлый раз.
  SavedSettings settings = await SavedSettings.load();
  currentDesign.value = designById(settings.design);
  runApp(const PokerApp());
}

class PokerApp extends StatelessWidget {
  const PokerApp({super.key});

  @override
  Widget build(BuildContext context) {
    // При смене дизайна приложение перерисовывается с новой темой.
    return ValueListenableBuilder<PokerDesign>(
      valueListenable: currentDesign,
      builder: (BuildContext context, PokerDesign design, Widget? child) {
        return MaterialApp(
          title: 'Покер с друзьями',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(design),
          home: const HomeScreen(),
        );
      },
    );
  }
}
