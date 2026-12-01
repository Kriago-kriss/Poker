import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'server.dart';

// Найденный в Wi-Fi сети стол.
class FoundTable {
  final String ip;
  final String tableName;
  final int players;
  final int maxPlayers;
  final int smallBlind;
  final int bigBlind;

  FoundTable(this.ip, this.tableName, this.players, this.maxPlayers, this.smallBlind, this.bigBlind);
}

// IP-адреса этого телефона в локальных сетях (Wi-Fi, точка доступа).
Future<List<String>> myIpAddresses() async {
  List<String> result = [];
  try {
    List<NetworkInterface> interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (NetworkInterface item in interfaces) {
      for (InternetAddress address in item.addresses) {
        if (!address.isLoopback && !result.contains(address.address)) {
          result.add(address.address);
        }
      }
    }
  } catch (e) {
    // Не удалось получить адреса - вернём пустой список.
  }
  // Адреса домашних сетей (192.168.x.x) показываем первыми.
  result.sort((a, b) {
    bool aHome = a.startsWith('192.168.');
    bool bHome = b.startsWith('192.168.');
    if (aHome && !bHome) {
      return -1;
    }
    if (!aHome && bHome) {
      return 1;
    }
    return a.compareTo(b);
  });
  return result;
}

// Проверяем один адрес: есть ли там наш покерный стол.
Future<FoundTable?> checkHost(String ip) async {
  HttpClient client = HttpClient();
  client.connectionTimeout = const Duration(milliseconds: 800);
  try {
    HttpClientRequest request = await client.getUrl(Uri.parse('http://$ip:$pokerPort/info'));
    HttpClientResponse response = await request.close().timeout(const Duration(seconds: 2));
    String body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
    Map<String, dynamic> data = jsonDecode(body) as Map<String, dynamic>;
    if (data['app'] != 'poker_friends') {
      return null;
    }
    return FoundTable(
      ip,
      (data['tableName'] ?? 'Стол').toString(),
      (data['players'] ?? 0) as int,
      (data['maxPlayers'] ?? 8) as int,
      (data['smallBlind'] ?? 0) as int,
      (data['bigBlind'] ?? 0) as int,
    );
  } catch (e) {
    return null;
  } finally {
    client.close(force: true);
  }
}

// Перебираем все адреса в сети телефона (x.x.x.1 - x.x.x.254) и ищем столы.
// onFound вызывается сразу, как только стол найден.
Future<void> scanNetwork(void Function(FoundTable table) onFound) async {
  List<String> myIps = await myIpAddresses();
  List<String> candidates = [];
  for (String ip in myIps) {
    List<String> parts = ip.split('.');
    if (parts.length != 4) {
      continue;
    }
    String prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    for (int i = 1; i <= 254; i++) {
      String candidate = '$prefix.$i';
      if (!candidates.contains(candidate)) {
        candidates.add(candidate);
      }
    }
  }
  // Проверяем по 64 адреса одновременно.
  const int batchSize = 64;
  for (int start = 0; start < candidates.length; start += batchSize) {
    int end = start + batchSize;
    if (end > candidates.length) {
      end = candidates.length;
    }
    List<Future<FoundTable?>> futures = [];
    for (int i = start; i < end; i++) {
      futures.add(checkHost(candidates[i]));
    }
    List<FoundTable?> results = await Future.wait(futures);
    for (FoundTable? table in results) {
      if (table != null) {
        onFound(table);
      }
    }
  }
}
