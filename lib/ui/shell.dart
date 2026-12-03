import 'package:flutter/material.dart';

import '../platform/bridge.dart';
import 'bank_screen.dart';
import 'card_widget.dart' show imageDeckFrames;
import 'decks_screen.dart';
import 'design.dart';
import 'home_screen.dart';
import 'rooms_screen.dart';
import 'shop_screen.dart';

// Какая вкладка открыта (другие экраны могут переключить, например «Банк» из главной).
final ValueNotifier<int> shellTab = ValueNotifier<int>(0);

const int tabHome = 0;
const int tabRooms = 1;
const int tabShop = 2;
const int tabBank = 3;
const int tabDecks = 4;

// Главный экран с вкладками внизу: Игра, Комнаты, Магазин, Банк, Колоды.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  // Вкладку создаём, когда её первый раз открыли.
  final Set<int> opened = {tabHome};

  @override
  void initState() {
    super.initState();
    shellTab.addListener(onTab);
    // Пока игрок на главной, заранее загружаем картинки колод: вкладка «Колоды» откроется без рывка.
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (!mounted) {
        return;
      }
      for (String deck in imageDeckFrames.keys) {
        for (String name in ['back', 'Kh', 'As', 'Ah', 'Kd']) {
          precacheImage(AssetImage('assets/decks/$deck/$name.webp'), context);
        }
      }
    });
  }

  @override
  void dispose() {
    shellTab.removeListener(onTab);
    super.dispose();
  }

  void onTab() {
    if (mounted) {
      setState(() {
        opened.add(shellTab.value);
      });
    }
  }

  // Готовые вкладки: при переключении пересобираются только две - старая и новая,
  // остальные остаются теми же виджетами и не перестраиваются.
  final Map<int, Widget> built = {};
  final Map<int, bool> builtActive = {};

  Widget tab(int index) {
    bool active = shellTab.value == index;
    Widget? ready = built[index];
    if (ready != null && builtActive[index] == active) {
      return ready;
    }
    if (!opened.contains(index)) {
      return const SizedBox.shrink();
    }
    // Скрытые вкладки не анимируются и не перерисовываются.
    Widget made = TickerMode(enabled: active, child: RepaintBoundary(child: page(index)));
    built[index] = made;
    builtActive[index] = active;
    return made;
  }

  Widget page(int index) {
    switch (index) {
      case tabRooms:
        return RoomsScreen(active: shellTab.value == tabRooms);
      case tabShop:
        return ShopScreen(active: shellTab.value == tabShop);
      case tabBank:
        return BankScreen(active: shellTab.value == tabBank);
      case tabDecks:
        return DecksScreen(active: shellTab.value == tabDecks);
      default:
        return const HomeScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    int index = shellTab.value;
    Color selected = d.goldFrame ? d.accentLight : (d.lightActionBar ? const Color(0xFFD9443A) : d.accent);
    bool light = d.lightActionBar;
    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          for (int i = 0; i < 5; i++) tab(i),
        ],
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: light ? Colors.white : d.surface,
          indicatorColor: selected.withAlpha(light ? 30 : 45),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            bool on = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              color: on ? selected : (light ? const Color(0xFF7A8696) : d.textMuted),
            );
          }),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            bool on = states.contains(WidgetState.selected);
            return IconThemeData(color: on ? selected : (light ? const Color(0xFF7A8696) : d.textMuted));
          }),
        ),
        child: NavigationBar(
          height: 64,
          // Вкладка открывается сразу, без долгой анимации подсветки.
          animationDuration: const Duration(milliseconds: 120),
          selectedIndex: index,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (int i) {
            telegramHaptic('light');
            shellTab.value = i;
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.style_outlined), selectedIcon: Icon(Icons.style_rounded), label: 'Игра'),
            NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Комнаты'),
            NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront_rounded), label: 'Магазин'),
            NavigationDestination(icon: Icon(Icons.account_balance_outlined), selectedIcon: Icon(Icons.account_balance_rounded), label: 'Банк'),
            NavigationDestination(icon: Icon(Icons.collections_bookmark_outlined), selectedIcon: Icon(Icons.collections_bookmark_rounded), label: 'Колоды'),
          ],
        ),
      ),
    );
  }
}
