// Аккаунты: звания, бонус, покупка фишек за столом.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { Accounts, BONUS_INTERVAL_MS, levelInfo, levelThreshold, MAX_LEVEL, publicAccount } from '../accounts.js';
import { adminAction } from '../admin.js';
import { MemoryStore } from '../store.js';

test('звания: 10 рангов по 20 уровней, последний - 10 млн фишек (4000 часов бонусов)', () => {
  assert.equal(MAX_LEVEL, 200);
  assert.equal(levelThreshold(200), 10000000);
  assert.equal(levelInfo(0).level, 1);
  assert.equal(levelInfo(10000000).level, 200);
  assert.equal(levelInfo(10000000).rank, 9);
  assert.equal(levelInfo(10000000).step, 19);
  const r2 = levelInfo(levelThreshold(21));
  assert.equal(r2.rank, 1);
  assert.equal(r2.step, 0);
  for (let level = 2; level <= 200; level++) {
    assert.ok(levelThreshold(level) > levelThreshold(level - 1), `уровень ${level}`);
  }
});

test('счёт: покупка фишек, возврат, бонус раз в 4 часа', async () => {
  const accounts = new Accounts(new MemoryStore());
  const acc = await accounts.touch('tg1', 'Коля', '');
  assert.equal(acc.balance, 10000);
  let r = await accounts.buyIn('tg1', 'ABCD', 3000, 40);
  assert.equal(r.amount, 3000);
  assert.equal(r.account.balance, 7000);
  r = await accounts.buyIn('tg1', 'EFGH', 50000, 40);
  assert.equal(r.amount, 7000); // не больше, чем на счету
  r = await accounts.buyIn('tg1', 'XXXX', 1000, 40);
  assert.ok(r.error);
  await accounts.handResult('tg1', 'ABCD', { delta: 500, win: true });
  r = await accounts.cashOut('tg1', 'ABCD', 3500);
  assert.equal(r.account.balance, 3500);
  assert.equal(r.account.xp, 500);
  // Повторный возврат с того же стола ничего не даёт.
  r = await accounts.cashOut('tg1', 'ABCD', 3500);
  assert.equal(r.account.balance, 3500);
  // После проигрыша звание не падает.
  await accounts.handResult('tg1', 'EFGH', { delta: -2000, win: false });
  const now = await accounts.get('tg1');
  assert.equal(now.xp, 500);
  assert.equal(now.net, -1500);
  // Бонус: сразу нельзя, через 4 часа - можно.
  r = await accounts.claimBonus('tg1');
  assert.ok(r.error);
  await accounts.mutate('tg1', (a) => {
    a.bonusAt -= BONUS_INTERVAL_MS;
  });
  r = await accounts.claimBonus('tg1');
  assert.equal(r.claimed, 10000);
  assert.equal(publicAccount(r.account).bonusReady, false);
});

test('ID игроков, приписки-достижения, особые рамки недоступны без выдачи', async () => {
  const accounts = new Accounts(new MemoryStore());
  const a = await accounts.touch('tg1', 'Коля', '');
  const b = await accounts.touch('tg2', 'Петя', '');
  assert.equal(a.pid, 100001);
  assert.equal(b.pid, 100002);
  assert.equal((await accounts.touch('tg1', 'Коля', '')).pid, 100001); // ID не меняется
  assert.equal(await accounts.userIdByPid(100002), 'tg2');
  // Особые рамки и приписки закрыты.
  let r = await accounts.setProfile('tg1', { frame: 'gold' });
  assert.ok(r.error);
  r = await accounts.setProfile('tg1', { title: 'dron' });
  assert.ok(r.error);
  // Достижение «Новичок» - после первой раздачи; с ботами звание не растёт.
  r = await accounts.handResult('tg1', 'ABCD', { delta: 900, win: true, category: 7, withBots: true });
  const pub = publicAccount(r.account);
  assert.ok(pub.achievements.find((x) => x.id === 'novice').unlocked);
  assert.ok(pub.achievements.find((x) => x.id === 'quads').unlocked);
  assert.equal(r.account.xp, 0);
  assert.equal(r.account.net, 0);
  r = await accounts.setProfile('tg1', { title: 'quads' });
  assert.equal(publicAccount(r.account).titleText, 'Мастер Каре');
});

test('промокоды: использования, самоудаление, код администратора', async () => {
  const store = new MemoryStore();
  const accounts = new Accounts(store);
  await accounts.touch('tg1', 'Коля', '');
  await accounts.touch('tg2', 'Петя', '');
  await accounts.touch('tg3', 'Вася', '');
  let r = await accounts.savePromo({ code: 'friends', uses: 2, chips: 5000, frames: ['gold', 'newyear', 'nope'], titles: ['dron'] });
  assert.ok(r.ok, r.error);
  assert.deepEqual(r.promo.frames, ['gold', 'newyear']);
  r = await accounts.redeemPromo('tg1', 'FRIENDS');
  assert.equal(r.account.balance, 15000);
  assert.deepEqual(r.account.frames, ['gold', 'newyear']);
  assert.deepEqual(r.account.titles, ['dron']);
  r = await accounts.redeemPromo('tg1', 'friends');
  assert.ok(r.error); // второй раз нельзя
  r = await accounts.redeemPromo('tg2', 'friends');
  assert.ok(!r.error);
  // Использования кончились - промокод удалился.
  assert.equal((await accounts.listPromos()).length, 0);
  r = await accounts.redeemPromo('tg3', 'friends');
  assert.equal(r.error, 'Такого промокода нет');
  // Выданная рамка и приписка ставятся.
  r = await accounts.setProfile('tg1', { frame: 'newyear', title: 'dron' });
  assert.ok(!r.error, r.error);
  assert.equal(publicAccount(r.account).titleText, 'Дрон');
  // Неверный код администратора - просто «нет промокода».
  r = await accounts.redeemPromo('tg3', 'not-the-admin-code');
  assert.ok(r.error);
  assert.equal((await accounts.get('tg3')).isAdmin, false);
});

test('код администратора и действия админки', async () => {
  const code = 'test-admin-code-1234';
  process.env.ADMIN_CODE_SHA256 = createHash('sha256').update(code).digest('hex');
  const mod = await import(`../accounts.js?admin=${Date.now()}`);
  const accounts = new mod.Accounts(new MemoryStore());
  await accounts.touch('tg1', 'Коля', '');
  await accounts.touch('tg2', 'Петя', '');
  let r = await accounts.redeemPromo('tg1', code);
  assert.ok(r.admin);
  assert.equal(r.account.isAdmin, true);
  delete process.env.ADMIN_CODE_SHA256;
  const pid = 100002;
  r = await adminAction(accounts, 'chips', { pid, amount: 7000 });
  assert.equal(r.user.balance, 17000);
  r = await adminAction(accounts, 'chips', { pid, amount: -50000 });
  assert.equal(r.user.balance, 0);
  r = await adminAction(accounts, 'level', { pid, level: 25 });
  assert.equal(r.user.level.level, 25);
  r = await adminAction(accounts, 'stats', { pid, hands: 10, wins: 4, won: 3000, lost: 1000 });
  assert.equal(r.user.stats.net, 2000);
  assert.equal(r.user.level.level, 25); // звание меняется отдельно
  r = await adminAction(accounts, 'frame', { pid, frame: 'halloween', give: true });
  assert.deepEqual(r.user.frames, ['halloween']);
  r = await adminAction(accounts, 'title', { pid, title: 'alko', give: true });
  assert.deepEqual(r.user.titles, ['alko']);
  r = await adminAction(accounts, 'title', { pid, title: 'alko', give: false });
  assert.deepEqual(r.user.titles, []);
  r = await adminAction(accounts, 'users', { query: 'пет' });
  assert.equal(r.users.length, 1);
  assert.equal(r.users[0].pid, pid);
  r = await adminAction(accounts, 'promoSave', { code: 'NY2027', uses: 5, chips: 0, frames: ['newyear'], titles: [] });
  assert.ok(r.ok);
  r = await adminAction(accounts, 'promos', {});
  assert.equal(r.promos.length, 1);
  r = await adminAction(accounts, 'promoDelete', { code: 'NY2027' });
  assert.equal(r.promos.length, 0);
  r = await adminAction(accounts, 'user', { pid: 999 });
  assert.ok(r.error);
});
