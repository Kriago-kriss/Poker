import 'discovery.dart';

// Код приглашения из 4 символов, например K7M4.
// В нём спрятаны две последние части IP-адреса хозяина (192.168.[a].[b])
// и контрольная сумма. Первые две части гость берёт из своего адреса в той же Wi-Fi сети.

const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

int checksum(int a, int b) {
  return (a * 7 + b * 3 + 5) % 16;
}

String inviteCodeFromIp(String ip) {
  List<String> parts = ip.split('.');
  if (parts.length != 4) {
    return '----';
  }
  int a = int.tryParse(parts[2]) ?? 0;
  int b = int.tryParse(parts[3]) ?? 0;
  int value = a * 4096 + b * 16 + checksum(a, b); // 20 бит
  String code = '';
  for (int i = 0; i < 4; i++) {
    code = codeAlphabet[value % 32] + code;
    value = value ~/ 32;
  }
  return code;
}

// Возвращает [a, b] или null, если код с ошибкой.
List<int>? decodeInviteCode(String text) {
  String code = text.trim().toUpperCase();
  if (code.length != 4) {
    return null;
  }
  int value = 0;
  for (int i = 0; i < 4; i++) {
    int index = codeAlphabet.indexOf(code[i]);
    if (index < 0) {
      return null;
    }
    value = value * 32 + index;
  }
  int check = value % 16;
  int b = (value ~/ 16) % 256;
  int a = (value ~/ 4096) % 256;
  if (checksum(a, b) != check) {
    return null;
  }
  return [a, b];
}

// Ищем стол по коду. Возвращает IP хозяина или null.
Future<String?> findHostByCode(String code) async {
  List<int>? tail = decodeInviteCode(code);
  if (tail == null) {
    return null;
  }
  List<String> myIps = await myIpAddresses();
  for (String ip in myIps) {
    List<String> parts = ip.split('.');
    if (parts.length != 4) {
      continue;
    }
    String candidate = '${parts[0]}.${parts[1]}.${tail[0]}.${tail[1]}';
    FoundTable? table = await checkHost(candidate);
    if (table != null) {
      return candidate;
    }
  }
  return null;
}
