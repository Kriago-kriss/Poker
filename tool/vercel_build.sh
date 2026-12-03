#!/usr/bin/env bash
# Сборка на Vercel: ставим Flutter, собираем веб-версию игры в build/web,
# а при выкладке в production настраиваем бота (кнопка «Играть», /start).
set -euo pipefail

# Flutter нужна программа unzip; в образе сборки Vercel её может не быть.
if ! command -v unzip >/dev/null 2>&1; then
  dnf install -y unzip >/dev/null
fi

FLUTTER_DIR="${HOME}/flutter-sdk"
if [ ! -x "${FLUTTER_DIR}/bin/flutter" ]; then
  git clone --depth 1 --branch "${FLUTTER_CHANNEL:-stable}" https://github.com/flutter/flutter.git "${FLUTTER_DIR}"
fi
export PATH="${FLUTTER_DIR}/bin:${PATH}"
export FLUTTER_SUPPRESS_ANALYTICS=true
flutter config --no-analytics >/dev/null 2>&1 || true
flutter --version

flutter pub get
# Всё нужное для запуска (CanvasKit) кладём рядом с игрой, без загрузки с серверов Google.
flutter build web --release --no-web-resources-cdn
# CanvasKit - в папку с номером движка: телефон кэширует его надолго (см. vercel.json).
node tool/version_canvaskit.mjs build/web
du -sh build/web

if [ "${VERCEL_ENV:-}" = "production" ]; then
  node backend/setup_cli.js || echo "Бота настроить не удалось - откройте /api/setup после выкладки"
fi
