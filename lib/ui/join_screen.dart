import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'table_screen.dart';
import 'widgets.dart';

// Символы кода стола (как на сервере).
const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

// «Войти по коду»: 4 символа с экрана друга, например K7M4.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final TextEditingController codeController = TextEditingController();

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  void join() {
    String code = codeController.text.trim().toUpperCase();
    bool ok = code.length == 4;
    for (int i = 0; i < code.length; i++) {
      if (!codeAlphabet.contains(code[i])) {
        ok = false;
      }
    }
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Код стола — 4 символа, например K7M4')),
      );
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) => TableScreen(enter: {'type': 'join', 'code': code}),
    ));
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Войти по коду')),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Panel(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  children: [
                    Text('Код приглашения', style: TextStyle(color: d.textMuted, fontSize: 16)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: codeController,
                      autofocus: true,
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
                        join();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              AccentButton(label: 'Войти', icon: Icons.login_rounded, onPressed: join),
              const SizedBox(height: 20),
              Text(
                'Код показан у создателя стола. Ещё проще — попросите друга нажать '
                '«Пригласить» и откройте присланную ссылку.',
                textAlign: TextAlign.center,
                style: TextStyle(color: d.textMuted),
              ),
            ],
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
