// Аккаунты: звания, бонус, покупка фишек за столом.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Accounts, BONUS_INTERVAL_MS, levelInfo, levelThreshold, MAX_LEVEL, publicAccount } from '../accounts.js';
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
  await accounts.handResult('tg1', 'ABCD', 500, true, 3500);
  r = await accounts.cashOut('tg1', 'ABCD', 3500);
  assert.equal(r.account.balance, 3500);
  assert.equal(r.account.xp, 500);
  // Повторный возврат с того же стола ничего не даёт.
  r = await accounts.cashOut('tg1', 'ABCD', 3500);
  assert.equal(r.account.balance, 3500);
  // После проигрыша звание не падает.
  await accounts.handResult('tg1', 'EFGH', -2000, false, 5000);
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
