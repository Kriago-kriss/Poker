// Настройка бота из командной строки (запускается при сборке на Vercel).
// Нужны переменные BOT_TOKEN и адрес игры (PUBLIC_URL или VERCEL_PROJECT_PRODUCTION_URL).
import { storeFromEnv } from './store.js';
import { botTokenFromEnv, publicUrlFromEnv, setupBot } from './telegram.js';

const token = botTokenFromEnv();
if (token === '') {
  console.log('BOT_TOKEN не задан - бота не настраиваю');
  process.exit(0);
}
const publicUrl = publicUrlFromEnv();
const report = await setupBot(token, publicUrl);
console.log(`Бот: @${report.bot || '?'}, адрес игры: ${publicUrl || 'не задан'}, ` +
  `webhook: ${report.webhook}, кнопка «Играть»: ${report.menuButton}, команды: ${report.commands}`);
if (report.bot) {
  try {
    const store = storeFromEnv();
    await store.set('poker:bot:username', report.bot, 6 * 3600 * 1000);
    await store.close();
  } catch (e) {
    console.log(`База недоступна при сборке: ${e.message}`);
  }
}
process.exit(0);
