// После сборки: CanvasKit (7 МБ) переезжает в папку с номером движка Flutter, например
// build/web/canvaskit-4d35714800b9/. Такой путь меняется только вместе с движком, поэтому
// телефон может хранить CanvasKit у себя и не переспрашивать сервер при каждом запуске
// (заголовки кэша - в vercel.json). Если что-то пошло не так, сборка остаётся как была.
import fs from 'node:fs';
import path from 'node:path';

const dir = process.argv[2] || 'build/web';
const bootstrapPath = path.join(dir, 'flutter_bootstrap.js');
const from = path.join(dir, 'canvaskit');

const bootstrap = fs.readFileSync(bootstrapPath, 'utf8');
const rev = (bootstrap.match(/"engineRevision":"([0-9a-f]{12,})"/) || [])[1];
const call = '_flutter.loader.load({';
if (!rev || !fs.existsSync(from) || bootstrap.split(call).length !== 2) {
  console.log('CanvasKit: оставляю как есть (не нашёл номер движка или вызов загрузчика)');
  process.exit(0);
}
const name = `canvaskit-${rev.slice(0, 12)}`;
fs.renameSync(from, path.join(dir, name));
fs.writeFileSync(bootstrapPath, bootstrap.replace(call, `${call}\n  config: { canvasKitBaseUrl: "${name}/" },`));
console.log(`CanvasKit: ${name}/`);
