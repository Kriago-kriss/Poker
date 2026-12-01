import 'dart:io';

// Отдаём файлы собранной игры (Flutter web). Если рядом лежит сжатая копия .gz,
// отдаём её - так игра скачивается в 3-4 раза быстрее.

const Map<String, String> contentTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'application/javascript',
  'mjs': 'application/javascript',
  'wasm': 'application/wasm',
  'json': 'application/json',
  'css': 'text/css',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
  'txt': 'text/plain; charset=utf-8',
};

Future<void> serveWebFile(HttpRequest request, String webDir) async {
  HttpResponse response = request.response;
  String path = Uri.decodeComponent(request.uri.path);
  if (path.contains('..')) {
    response.statusCode = HttpStatus.forbidden;
    await response.close();
    return;
  }
  if (path == '/' || path.isEmpty) {
    path = '/index.html';
  }
  File file = File('$webDir$path');
  if (!await file.exists()) {
    // Неизвестный адрес без расширения - это страница приложения.
    String last = path.split('/').last;
    if (last.contains('.')) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    path = '/index.html';
    file = File('$webDir$path');
    if (!await file.exists()) {
      response.statusCode = HttpStatus.notFound;
      response.write('Игра ещё не собрана');
      await response.close();
      return;
    }
  }

  // Браузер уже скачивал этот файл и он не изменился - отвечаем 304.
  DateTime modified = (await file.lastModified()).toUtc();
  DateTime? since = request.headers.ifModifiedSince;
  if (since != null && !modified.isAfter(since.add(const Duration(seconds: 1)))) {
    response.statusCode = HttpStatus.notModified;
    await response.close();
    return;
  }

  String extension = path.split('.').last.toLowerCase();
  response.headers.set('Content-Type', contentTypes[extension] ?? 'application/octet-stream');
  response.headers.set('Cache-Control', 'no-cache');
  response.headers.set('Vary', 'Accept-Encoding');
  response.headers.set('Last-Modified', HttpDate.format(modified));

  String acceptEncoding = request.headers.value('accept-encoding') ?? '';
  File gzipped = File('${file.path}.gz');
  if (acceptEncoding.contains('gzip') && await gzipped.exists()) {
    response.headers.set('Content-Encoding', 'gzip');
    response.headers.contentLength = await gzipped.length();
    await response.addStream(gzipped.openRead());
  } else {
    response.headers.contentLength = await file.length();
    await response.addStream(file.openRead());
  }
  await response.close();
}
