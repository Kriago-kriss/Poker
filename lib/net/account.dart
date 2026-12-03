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

// Колода: сколько карт собрано (строка из 52 «0»/«1»), собрана ли, бесплатная ли.
class DeckInfo {
  final String id;
  final String name;
  final bool free;
  final int count;
  final bool built;
  final String cards;

  DeckInfo(this.id, this.name, this.free, this.count, this.built, this.cards);

  bool has(int index) => free || (index < cards.length && cards[index] == '1');
}

// Аккаунт игрока: фишки и доллары, бонусы, статистика, звание, аватарка и рамка,
// приписки, достижения, колоды и права администратора.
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
  final String titleColor;
  final int usd; // доллары в центах
  final int savings; // накопления в центах
  final double savingsFrac;
  final double savingsPerDay; // центов в день (примерно)
  final double savingsRate; // долларов с доллара в час
  final double savingsNextGain; // центов (с долями) в ближайшее начисление
  final int savingsNextMs; // через сколько мс ближайшее начисление (на момент загрузки)
  final List<int> dailyRewards;
  final int dailyDay; // какой день серии сегодня (0..6)
  final bool dailyClaimed;
  final List<DeckInfo> decks;
  final String deck; // колода, которая используется
  final List<String> avatars; // выданные аватарки из каталога
  final int newsSeen;
  final List<String> designs; // открытые секретные оформления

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
    this.titleColor = '',
    this.usd = 0,
    this.savings = 0,
    this.savingsFrac = 0,
    this.savingsPerDay = 0,
    this.savingsRate = 0.000042,
    this.savingsNextGain = 0,
    this.savingsNextMs = 0,
    this.dailyRewards = const [1000, 2000, 1000, 1500, 5000, 1000, 7000],
    this.dailyDay = 0,
    this.dailyClaimed = true,
    this.decks = const [],
    this.deck = 'classic',
    this.avatars = const [],
    this.newsSeen = 0,
    this.designs = const [],
  });

  // Накопления в центах с долями (начисления приходят в начале каждого часа).
  double savingsNow() {
    return savings + savingsFrac;
  }

  // Когда (по часам телефона) ближайшее начисление на накопления.
  DateTime savingsNextAt() {
    return fetchedAt.add(Duration(milliseconds: savingsNextMs));
  }

  DeckInfo? deckById(String id) {
    for (DeckInfo d in decks) {
      if (d.id == id) {
        return d;
      }
    }
    return null;
  }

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
    Map<String, dynamic> daily = (j['daily'] as Map<String, dynamic>?) ?? {};
    List<DeckInfo> decks = [];
    Object? rawDecks = j['decks'];
    if (rawDecks is List) {
      for (Object? item in rawDecks) {
        if (item is Map<String, dynamic>) {
          decks.add(DeckInfo(
            (item['id'] ?? '').toString(),
            (item['name'] ?? '').toString(),
            item['free'] == true,
            _int(item['count']),
            item['built'] == true,
            (item['cards'] ?? '').toString(),
          ));
        }
      }
    }
    Object? rawRewards = daily['rewards'];
    return AccountInfo(
      titleColor: (j['titleColor'] ?? '').toString(),
      usd: _int(j['usd']),
      savings: _int(j['savings']),
      savingsFrac: (j['savingsFrac'] is num) ? (j['savingsFrac'] as num).toDouble() : 0,
      savingsPerDay: (j['savingsPerDay'] is num) ? (j['savingsPerDay'] as num).toDouble() : 0,
      savingsRate: (j['savingsRate'] is num) ? (j['savingsRate'] as num).toDouble() : 0.000042,
      savingsNextGain: (j['savingsNextGain'] is num) ? (j['savingsNextGain'] as num).toDouble() : 0,
      savingsNextMs: (j['savingsNextAt'] is num && j['serverTime'] is num)
          ? max(0, (j['savingsNextAt'] as num).toInt() - (j['serverTime'] as num).toInt())
          : 0,
      dailyRewards: rawRewards is List ? rawRewards.map(_int).toList() : const [1000, 2000, 1000, 1500, 5000, 1000, 7000],
      dailyDay: _int(daily['day']),
      dailyClaimed: daily['claimed'] != false,
      decks: decks,
      deck: (j['deck'] ?? 'classic').toString(),
      avatars: _strings(j['avatars']),
      newsSeen: _int(j['newsSeen']),
      designs: _strings(j['designs']),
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
  final List<String> designs; // промокод открыл оформление
  final List<String> decks; // промокод дал колоды целиком

  AccountResult({
    required this.ok,
    required this.error,
    required this.claimed,
    required this.account,
    this.message = '',
    this.designs = const [],
    this.decks = const [],
  });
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
      designs: AccountInfo._strings(data['designs']),
      decks: AccountInfo._strings(data['decks']),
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


// Запрос к аккаунту, ответ целиком (витрина, новости, комнаты...). Обновляет currentAccount.
Future<Map<String, dynamic>> accountCall(String action, [Map<String, dynamic> extra = const {}]) async {
  Map<String, dynamic> body = _authBody(action, extra);
  String url = Uri.base.resolve('api/account').toString();
  String? text = await httpPostJson(url, jsonEncode(body));
  if (text == null) {
    return {'ok': false, 'error': 'Нет связи с сервером'};
  }
  try {
    Map<String, dynamic> data = jsonDecode(text) as Map<String, dynamic>;
    Object? acc = data['account'];
    if (acc is Map<String, dynamic>) {
      currentAccount.value = AccountInfo.fromJson(acc);
    }
    return data;
  } catch (e) {
    return {'ok': false, 'error': 'Ошибка сервера'};
  }
}

// ------------------------------------------------------------ каталог администратора

class TitleItem {
  final String id;
  final String text;
  final String color;

  TitleItem(this.id, this.text, this.color);
}

class FrameItem {
  final String id;
  final String name;
  final List<String> colors;
  final bool glow;
  final String emoji;
  final int count;
  final String image; // картинка поверх аватарки ('' - нет)

  FrameItem(this.id, this.name, this.colors, this.glow, this.emoji, this.count, this.image);
}

class AvatarItem {
  final String id;
  final String name;
  final bool free;
  final String url;

  AvatarItem(this.id, this.name, this.free, this.url);
}

class CatalogInfo {
  final List<TitleItem> titles;
  final List<FrameItem> frames;
  final List<AvatarItem> avatars;

  CatalogInfo(this.titles, this.frames, this.avatars);

  static CatalogInfo empty() => CatalogInfo([], [], []);

  factory CatalogInfo.fromJson(Map<String, dynamic> j) {
    List<TitleItem> titles = [];
    for (Object? t in (j['titles'] as List<dynamic>?) ?? const []) {
      Map<String, dynamic> m = t as Map<String, dynamic>;
      titles.add(TitleItem((m['id'] ?? '').toString(), (m['text'] ?? '').toString(), (m['color'] ?? 'gold').toString()));
    }
    List<FrameItem> frames = [];
    for (Object? f in (j['frames'] as List<dynamic>?) ?? const []) {
      Map<String, dynamic> m = f as Map<String, dynamic>;
      Map<String, dynamic> st = (m['style'] as Map<String, dynamic>?) ?? {};
      frames.add(FrameItem(
        (m['id'] ?? '').toString(),
        (m['name'] ?? '').toString(),
        jsonStrings(st['colors']),
        st['glow'] == true,
        (st['emoji'] ?? '').toString(),
        jsonInt(st['count']),
        (m['image'] ?? '').toString(),
      ));
    }
    List<AvatarItem> avatars = [];
    for (Object? a in (j['avatars'] as List<dynamic>?) ?? const []) {
      Map<String, dynamic> m = a as Map<String, dynamic>;
      avatars.add(AvatarItem((m['id'] ?? '').toString(), (m['name'] ?? '').toString(), m['free'] == true, (m['url'] ?? '').toString()));
    }
    return CatalogInfo(titles, frames, avatars);
  }

  TitleItem? title(String id) {
    for (TitleItem t in titles) {
      if (t.id == id) {
        return t;
      }
    }
    return null;
  }

  FrameItem? frame(String id) {
    for (FrameItem f in frames) {
      if (f.id == id) {
        return f;
      }
    }
    return null;
  }

  AvatarItem? avatar(String id) {
    for (AvatarItem a in avatars) {
      if (a.id == id) {
        return a;
      }
    }
    return null;
  }
}

final ValueNotifier<CatalogInfo> currentCatalog = ValueNotifier<CatalogInfo>(CatalogInfo.empty());

Future<void> loadCatalog() async {
  Map<String, dynamic> r = await accountCall('catalog');
  Object? cat = r['catalog'];
  if (cat is Map<String, dynamic>) {
    currentCatalog.value = CatalogInfo.fromJson(cat);
  }
}

// Доллары: центы -> «$1 234.21».
String formatUsd(num cents) {
  int c = cents.floor();
  bool negative = c < 0;
  c = c.abs();
  int whole = c ~/ 100;
  String frac = (c % 100).toString().padLeft(2, '0');
  String digits = whole.toString();
  StringBuffer b = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      b.write(' ');
    }
    b.write(digits[i]);
  }
  return '${negative ? '-' : ''}\$$b.$frac';
}
