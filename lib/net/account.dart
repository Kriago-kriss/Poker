import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../platform/bridge.dart';
import 'client.dart';

// Аккаунт игрока: фишки на счету, бонус, статистика, звание, аватарка и рамка.
class AccountInfo {
  final String id;
  final String name;
  final int balance; // фишки на счету
  final int atTables; // фишки, которые сейчас за столами
  final int bonusAmount;
  final bool bonusReady;
  final int bonusInMs;
  final DateTime fetchedAt;
  final int hands;
  final int wins;
  final int won;
  final int lost;
  final int net;
  final int level; // 1..200
  final int rank; // 0..9 - цвет звания
  final int step; // 0..19 - само звание
  final int xp;
  final int levelXp;
  final int? nextXp;
  final String avatar; // ссылка на фото или 'icon:N'
  final String avatarChoice; // '' / 'tg' / 'icon:N'
  final bool hasPhoto;
  final String frame;

  AccountInfo({
    required this.id,
    required this.name,
    required this.balance,
    required this.atTables,
    required this.bonusAmount,
    required this.bonusReady,
    required this.bonusInMs,
    required this.fetchedAt,
    required this.hands,
    required this.wins,
    required this.won,
    required this.lost,
    required this.net,
    required this.level,
    required this.rank,
    required this.step,
    required this.xp,
    required this.levelXp,
    required this.nextXp,
    required this.avatar,
    required this.avatarChoice,
    required this.hasPhoto,
    required this.frame,
  });

  static int _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is double) {
      return value.round();
    }
    return 0;
  }

  factory AccountInfo.fromJson(Map<String, dynamic> j) {
    Map<String, dynamic> stats = (j['stats'] as Map<String, dynamic>?) ?? {};
    Map<String, dynamic> level = (j['level'] as Map<String, dynamic>?) ?? {};
    Object? next = level['nextXp'];
    return AccountInfo(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      balance: _int(j['balance']),
      atTables: _int(j['atTables']),
      bonusAmount: _int(j['bonusAmount']),
      bonusReady: j['bonusReady'] == true,
      bonusInMs: _int(j['bonusInMs']),
      fetchedAt: DateTime.now(),
      hands: _int(stats['hands']),
      wins: _int(stats['wins']),
      won: _int(stats['won']),
      lost: _int(stats['lost']),
      net: _int(stats['net']),
      level: max(1, _int(level['level'])),
      rank: _int(level['rank']),
      step: _int(level['step']),
      xp: _int(level['xp']),
      levelXp: _int(level['levelXp']),
      nextXp: next == null ? null : _int(next),
      avatar: (j['avatar'] ?? '').toString(),
      avatarChoice: (j['avatarChoice'] ?? '').toString(),
      hasPhoto: j['hasPhoto'] == true,
      frame: (j['frame'] ?? 'none').toString(),
    );
  }

  // Сколько осталось до бонуса (с учётом времени, прошедшего после загрузки).
  Duration bonusLeft() {
    int passed = DateTime.now().difference(fetchedAt).inMilliseconds;
    return Duration(milliseconds: max(0, bonusInMs - passed));
  }

  bool bonusAvailable() {
    return bonusReady || bonusLeft() == Duration.zero;
  }

  // Доля пути до следующего уровня (0..1).
  double levelProgress() {
    if (nextXp == null) {
      return 1;
    }
    int span = nextXp! - levelXp;
    if (span <= 0) {
      return 1;
    }
    return ((xp - levelXp) / span).clamp(0.0, 1.0);
  }
}

class AccountResult {
  final bool ok;
  final String error;
  final int claimed;
  final AccountInfo? account;

  AccountResult({required this.ok, required this.error, required this.claimed, required this.account});
}

// Последний известный аккаунт - экраны перерисовываются, когда он меняется.
final ValueNotifier<AccountInfo?> currentAccount = ValueNotifier<AccountInfo?>(null);

// Запрос к серверу: action = 'get' | 'bonus' | 'profile'.
Future<AccountResult> accountRequest(String action, [Map<String, dynamic> extra = const {}]) async {
  Map<String, dynamic> hello = helloMessage();
  hello.remove('type');
  Map<String, dynamic> body = {'auth': hello, 'action': action, ...extra};
  String url = Uri.base.resolve('api/account').toString();
  String? text = await httpPostJson(url, jsonEncode(body));
  if (text == null) {
    return AccountResult(ok: false, error: 'Нет связи с сервером', claimed: 0, account: null);
  }
  try {
    Map<String, dynamic> data = jsonDecode(text) as Map<String, dynamic>;
    AccountInfo? account;
    Object? raw = data['account'];
    if (raw is Map<String, dynamic>) {
      account = AccountInfo.fromJson(raw);
      currentAccount.value = account;
    }
    return AccountResult(
      ok: data['ok'] == true,
      error: (data['error'] ?? '').toString(),
      claimed: AccountInfo._int(data['claimed']),
      account: account,
    );
  } catch (e) {
    return AccountResult(ok: false, error: 'Ошибка сервера', claimed: 0, account: null);
  }
}
