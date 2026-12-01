import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../platform/bridge.dart';
import 'client.dart';

// Достижение (приписка, которая открывается сама).
class AchievementInfo {
  final String id;
  final String text;
  final String desc;
  final int goal;
  final int value;
  final bool unlocked;

  AchievementInfo(this.id, this.text, this.desc, this.goal, this.value, this.unlocked);
}

// Аккаунт игрока: фишки на счету, бонус, статистика, звание, аватарка и рамка,
// приписки, достижения и права администратора.
class AccountInfo {
  final String id;
  final int pid; // ID игрока, который видят все
  final String name;
  final bool isAdmin;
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
  final String customPhoto; // своё фото из галереи
  final String frame;
  final List<String> frames; // выданные особые рамки
  final String title; // выбранная приписка
  final String titleText;
  final List<String> titles; // выданные особые приписки
  final List<AchievementInfo> achievements;

  AccountInfo({
    required this.id,
    required this.pid,
    required this.name,
    required this.isAdmin,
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
    required this.customPhoto,
    required this.frame,
    required this.frames,
    required this.title,
    required this.titleText,
    required this.titles,
    required this.achievements,
  });

  static List<String> _strings(Object? value) {
    if (value is List) {
      return value.map((Object? e) => e.toString()).toList();
    }
    return <String>[];
  }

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
    List<AchievementInfo> achievements = [];
    Object? rawAch = j['achievements'];
    if (rawAch is List) {
      for (Object? item in rawAch) {
        if (item is Map<String, dynamic>) {
          achievements.add(AchievementInfo(
            (item['id'] ?? '').toString(),
            (item['text'] ?? '').toString(),
            (item['desc'] ?? '').toString(),
            _int(item['goal']),
            _int(item['value']),
            item['unlocked'] == true,
          ));
        }
      }
    }
    return AccountInfo(
      id: (j['id'] ?? '').toString(),
      pid: _int(j['pid']),
      name: (j['name'] ?? '').toString(),
      isAdmin: j['isAdmin'] == true,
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
      customPhoto: (j['customPhoto'] ?? '').toString(),
      frame: (j['frame'] ?? 'none').toString(),
      frames: _strings(j['frames']),
      title: (j['title'] ?? '').toString(),
      titleText: (j['titleText'] ?? '').toString(),
      titles: _strings(j['titles']),
      achievements: achievements,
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
  final String message;
  final AccountInfo? account;

  AccountResult({required this.ok, required this.error, required this.claimed, required this.account, this.message = ''});
}

// Последний известный аккаунт - экраны перерисовываются, когда он меняется.
final ValueNotifier<AccountInfo?> currentAccount = ValueNotifier<AccountInfo?>(null);

Map<String, dynamic> _authBody(String action, Map<String, dynamic> extra) {
  Map<String, dynamic> hello = helloMessage();
  hello.remove('type');
  return {'auth': hello, 'action': action, ...extra};
}

// Запрос к серверу: action = 'get' | 'bonus' | 'profile' | 'photo' | 'promo'.
Future<AccountResult> accountRequest(String action, [Map<String, dynamic> extra = const {}]) async {
  Map<String, dynamic> body = _authBody(action, extra);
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
      message: (data['message'] ?? '').toString(),
      account: account,
    );
  } catch (e) {
    return AccountResult(ok: false, error: 'Ошибка сервера', claimed: 0, account: null);
  }
}

// Запрос админки. Возвращает ответ сервера целиком ('ok', 'error' и данные).
Future<Map<String, dynamic>> adminRequest(String action, [Map<String, dynamic> extra = const {}]) async {
  Map<String, dynamic> body = _authBody(action, extra);
  String url = Uri.base.resolve('api/admin').toString();
  String? text = await httpPostJson(url, jsonEncode(body));
  if (text == null) {
    return {'ok': false, 'error': 'Нет связи с сервером'};
  }
  try {
    return jsonDecode(text) as Map<String, dynamic>;
  } catch (e) {
    return {'ok': false, 'error': 'Ошибка сервера'};
  }
}

int jsonInt(Object? value) => AccountInfo._int(value);

List<String> jsonStrings(Object? value) => AccountInfo._strings(value);
