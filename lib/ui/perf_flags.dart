// Флаги замеров плавности: /?bench=table&perf=hb:50,shadow:flat
// Без параметров в адресе всё работает как обычно.
final Map<String, String> benchParams = Uri.base.queryParameters;

String perfFlag(String name, String fallback) {
  String all = benchParams['perf'] ?? '';
  for (String part in all.split(',')) {
    List<String> kv = part.split(':');
    if (kv.length == 2 && kv[0] == name) {
      return kv[1];
    }
  }
  return fallback;
}
