import 'package:flutter/material.dart';

import 'net/account.dart';
import 'platform/bridge.dart';
import 'storage.dart';
import 'ui/bench.dart';
import 'ui/design.dart';
import 'ui/shell.dart';

// Навигатор нужен кнопке «Назад» в шапке Telegram.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

String colorToHex(Color color) {
  int rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0')}';
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Сразу включаем дизайн, который игрок выбрал в прошлый раз.
  SavedSettings settings = SavedSettings.load();
  currentDesign.value = designById(settings.design);
  // Секретный дизайн остаётся, только если он открыт у этого аккаунта.
  currentAccount.addListener(() {
    AccountInfo? account = currentAccount.value;
    PokerDesign design = currentDesign.value;
    if (account != null && design.secret && !account.designs.contains(design.id)) {
      currentDesign.value = neonDesign;
      SavedSettings saved = SavedSettings.load();
      saved.design = neonDesign.id;
      saved.save();
    }
  });

  // Telegram: на весь экран, цвет шапки под дизайн, кнопка «Назад».
  telegramSetup();
  telegramSetColors(colorToHex(currentDesign.value.background));
  currentDesign.addListener(() {
    telegramSetColors(colorToHex(currentDesign.value.background));
  });
  telegramOnBackButton(() {
    navigatorKey.currentState?.maybePop();
  });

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
          navigatorKey: navigatorKey,
          navigatorObservers: [BackButtonObserver()],
          home: benchMode ? const BenchApp() : const MainShell(),
        );
      },
    );
  }
}

// Показывает кнопку «Назад» в шапке Telegram, когда есть куда возвращаться.
class BackButtonObserver extends NavigatorObserver {
  void refresh() {
    WidgetsBinding.instance.addPostFrameCallback((Duration time) {
      NavigatorState? nav = navigatorKey.currentState;
      telegramSetBackButton(nav != null && nav.canPop());
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    refresh();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    refresh();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    refresh();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    refresh();
  }
}
