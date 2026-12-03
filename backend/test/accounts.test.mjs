// Аккаунты: звания, бонус, покупка фишек за столом.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { Accounts, BONUS_INTERVAL_MS, DAILY_REWARDS, HOUR_MS, levelInfo, levelThreshold, MAX_LEVEL, moscowDay, publicAccount, SAVINGS_HOURLY_RATE } from '../accounts.js';
import { adminAction } from '../admin.js';
import { CARD_CODES } from '../decks.js';
import { News } from '../news.js';
import { Shop } from '../shop.js';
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


async function setup() {
  const store = new MemoryStore();
  const accounts = new Accounts(store);
  const services = { accounts, shop: new Shop(store, accounts), news: new News(store) };
  return { store, accounts, services, cat: await accounts.catalog() };
}

test('ID игроков, достижения, особые рамки и приписки закрыты без выдачи', async () => {
  const { accounts, cat } = await setup();
  const a = await accounts.touch('tg1', 'Коля', '');
  const b = await accounts.touch('tg2', 'Петя', '');
  assert.equal(a.pid, 100001);
  assert.equal(b.pid, 100002);
  assert.equal((await accounts.touch('tg1', 'Коля', '')).pid, 100001); // ID не меняется
  assert.equal(await accounts.userIdByPid(100002), 'tg2');
  let r = await accounts.setProfile('tg1', { frame: 'gold' });
  assert.ok(r.error);
  r = await accounts.setProfile('tg1', { title: 'dron' });
  assert.ok(r.error);
  // Достижение «Новичок» - после первой раздачи; с ботами звание не растёт.
  r = await accounts.handResult('tg1', 'ABCD', { delta: 900, win: true, category: 7, withBots: true });
  const pub = publicAccount(r.account, cat);
  assert.ok(pub.achievements.find((x) => x.id === 'novice').unlocked);
  assert.ok(pub.achievements.find((x) => x.id === 'quads').unlocked);
  assert.equal(r.account.xp, 0);
  r = await accounts.setProfile('tg1', { title: 'quads' });
  assert.equal(publicAccount(r.account, cat).titleText, 'Мастер Каре');
});

test('банк: обмен фишек и долларов, накопления капают по времени', async () => {
  const { accounts, cat } = await setup();
  await accounts.touch('tg1', 'Коля', '');
  let r = await accounts.bank('tg1', 'buy', 500); // $5.00 = 5000 фишек
  assert.equal(r.account.usd, 500);
  assert.equal(r.account.balance, 5000);
  r = await accounts.bank('tg1', 'buy', 600);
  assert.ok(r.error); // фишек не хватает
  r = await accounts.bank('tg1', 'sell', 123); // $1.23 -> 1230 фишек
  assert.equal(r.account.usd, 377);
  assert.equal(r.account.balance, 6230);
  // Накопления: каждый час 0.000042 $ с каждого доллара.
  await accounts.mutate('tg1', (acc) => {
    acc.usd = 100000;
  });
  r = await accounts.bank('tg1', 'deposit', 100000);
  assert.equal(r.account.savings, 100000);
  const hourPassed = (hours = 1) => accounts.mutate('tg1', (acc) => {
    acc.savingsAt -= hours * HOUR_MS;
  });
  // Положили посреди часа - в ближайшее начисление этих денег ещё нет.
  let pub = publicAccount(await accounts.get('tg1'), cat);
  assert.equal(pub.savingsNextGain, 0);
  assert.equal(pub.savingsRate, 0.000042);
  assert.ok(pub.savingsNextAt > Date.now() && pub.savingsNextAt <= Date.now() + HOUR_MS);
  await hourPassed();
  pub = publicAccount(await accounts.get('tg1'), cat);
  assert.equal(pub.savings, 100000);
  assert.ok(Math.abs(pub.savingsNextGain - 4.2) < 1e-9); // $1000 -> 0.042 $ в час
  // Пролежали весь час: +0.042 $ (4 цента и 0.2 цента в долях).
  await hourPassed();
  pub = publicAccount(await accounts.get('tg1'), cat);
  assert.equal(pub.savings, 100004);
  assert.ok(Math.abs(pub.savingsFrac - 0.2) < 1e-6);
  // Игрока не было сутки: 24 начисления, доход тоже приносит доход.
  await hourPassed(24);
  pub = publicAccount(await accounts.get('tg1'), cat);
  const r1 = 1 + SAVINGS_HOURLY_RATE;
  assert.equal(pub.savings, Math.floor((100004.2 + 100004 * SAVINGS_HOURLY_RATE) * r1 ** 23));
  assert.equal(pub.savings, 100105);
  // Сняли часть - в ближайший час доход только с остатка.
  r = await accounts.bank('tg1', 'withdraw', 5);
  pub = publicAccount(r.account, cat);
  assert.ok(Math.abs(pub.savingsNextGain - pub.savings * SAVINGS_HOURLY_RATE) < 1e-9);
  // Доложили - новые деньги начнут приносить доход со следующего полного часа.
  await accounts.mutate('tg1', (acc) => {
    acc.usd += 100000;
  });
  r = await accounts.bank('tg1', 'deposit', 100000);
  pub = publicAccount(r.account, cat);
  assert.ok(Math.abs(pub.savingsNextGain - (pub.savings - 100000) * SAVINGS_HOURLY_RATE) < 1e-9);
  r = await accounts.bank('tg1', 'withdraw', r.account.savings);
  assert.equal(r.account.savings, 0);
});

test('награда за вход: 7 дней подряд, пропуск сбрасывает серию', async () => {
  const { accounts } = await setup();
  await accounts.touch('tg1', 'Коля', '');
  let r = await accounts.claimDaily('tg1');
  assert.equal(r.claimed, DAILY_REWARDS[0]);
  r = await accounts.claimDaily('tg1');
  assert.ok(r.already);
  const yesterday = (back) => moscowDay(Date.now() - back * 24 * 3600 * 1000);
  // Вчера был 3-й день - сегодня 4-й.
  await accounts.mutate('tg1', (acc) => {
    acc.daily = { day: 2, last: yesterday(1) };
  });
  r = await accounts.claimDaily('tg1');
  assert.equal(r.dailyDay, 3);
  assert.equal(r.claimed, 1500);
  // После 7-го дня - снова первый.
  await accounts.mutate('tg1', (acc) => {
    acc.daily = { day: 6, last: yesterday(1) };
  });
  r = await accounts.claimDaily('tg1');
  assert.equal(r.dailyDay, 0);
  // Пропустил день - серия заново.
  await accounts.mutate('tg1', (acc) => {
    acc.daily = { day: 4, last: yesterday(2) };
  });
  r = await accounts.claimDaily('tg1');
  assert.equal(r.dailyDay, 0);
});

test('промокоды: по числу, по времени, бессрочные; один раз на аккаунт', async () => {
  const { accounts, cat } = await setup();
  for (const id of ['tg1', 'tg2', 'tg3']) {
    await accounts.touch(id, id, '');
  }
  let r = await accounts.savePromo({ code: 'friends', mode: 'uses', uses: 2, chips: 5000, usd: 250, frames: ['gold', 'newyear', 'nope'], titles: ['dron'] });
  assert.ok(r.ok, r.error);
  r = await accounts.redeemPromo('tg1', 'FRIENDS');
  assert.equal(r.account.balance, 15000);
  assert.equal(r.account.usd, 250);
  assert.deepEqual(r.account.frames, ['gold', 'newyear']);
  r = await accounts.redeemPromo('tg1', 'friends');
  assert.ok(r.error);
  r = await accounts.redeemPromo('tg2', 'friends');
  assert.ok(!r.error);
  assert.equal((await accounts.listPromos()).length, 0); // кончился - удалился
  // Пересоздали тот же код - тот, кто уже вводил, второй раз не получит.
  await accounts.savePromo({ code: 'friends', mode: 'forever', chips: 1 });
  r = await accounts.redeemPromo('tg1', 'friends');
  assert.equal(r.error, 'Вы уже вводили этот промокод');
  r = await accounts.redeemPromo('tg3', 'friends');
  assert.ok(!r.error);
  // По времени: истёк - не работает и пропадает из списка.
  r = await accounts.savePromo({ code: 'soon', mode: 'until', until: Date.now() + 60000, chips: 10 });
  assert.ok(r.ok);
  await accounts.store.casDoc('poker:promo:SOON', (await accounts.store.getDoc('poker:promo:SOON')).v,
    JSON.stringify({ ...JSON.parse((await accounts.store.getDoc('poker:promo:SOON')).text), until: Date.now() - 1 }));
  r = await accounts.redeemPromo('tg3', 'soon');
  assert.equal(r.error, 'Промокод больше не действует');
  r = await accounts.setProfile('tg1', { frame: 'newyear', title: 'dron' });
  assert.equal(publicAccount(r.account, cat).titleText, 'Дрон');
});

test('промокод с колодой: все 52 карты, потом собрать и включить', async () => {
  const { accounts, cat } = await setup();
  await accounts.touch('tg1', 'Коля', '');
  let r = await accounts.savePromo({ code: 'deck1', mode: 'uses', uses: 5, decks: ['stairs', 'classic', 'nope'] });
  assert.ok(r.ok, r.error);
  assert.deepEqual(r.promo.decks, ['stairs']); // «Классика» и так у всех, неизвестные отбрасываются
  assert.deepEqual((await accounts.listPromos()).find((p) => p.code === 'DECK1').decks, ['stairs']);
  r = await accounts.savePromo({ code: 'deck2', mode: 'forever', decks: ['classic'] });
  assert.match(r.error, /колоду/);
  r = await accounts.redeemPromo('tg1', 'deck1');
  assert.ok(!r.error, r.error);
  assert.deepEqual(r.decks, ['stairs']);
  assert.match(r.message, /колода «Бесконечная лестница»/);
  const deck = publicAccount(r.account, cat).decks.find((d) => d.id === 'stairs');
  assert.equal(deck.count, 52);
  assert.equal(deck.built, false);
  r = await accounts.deckAction('tg1', 'build', 'stairs');
  assert.ok(!r.error, r.error);
  r = await accounts.deckAction('tg1', 'use', 'stairs');
  assert.equal(r.account.deck, 'stairs');
});

test('секретное новогоднее оформление - только по промокоду', async () => {
  const { accounts, cat } = await setup();
  await accounts.touch('tg1', 'Коля', '');
  assert.deepEqual(publicAccount(await accounts.get('tg1'), cat).designs, []);
  // Одно оформление - уже награда; неизвестные отбрасываются.
  let r = await accounts.savePromo({ code: 'snow2027', mode: 'forever', designs: ['newyear', 'nope'] });
  assert.ok(r.ok, r.error);
  assert.deepEqual(r.promo.designs, ['newyear']);
  assert.deepEqual((await accounts.listPromos())[0].designs, ['newyear']);
  r = await accounts.savePromo({ code: 'empty1', mode: 'forever', designs: ['nope'] });
  assert.match(r.error, /оформление/);
  r = await accounts.redeemPromo('tg1', 'SNOW2027');
  assert.ok(!r.error, r.error);
  assert.deepEqual(r.designs, ['newyear']);
  assert.match(r.message, /новогоднее оформление/);
  assert.deepEqual(publicAccount(r.account, cat).designs, ['newyear']);
});

test('код администратора и действия админки', async () => {
  const code = 'test-admin-code-1234';
  process.env.ADMIN_CODE_SHA256 = createHash('sha256').update(code).digest('hex');
  const mod = await import(`../accounts.js?admin=${Date.now()}`);
  const store = new MemoryStore();
  const accounts = new mod.Accounts(store);
  const services = { accounts, shop: new Shop(store, accounts), news: new News(store) };
  await accounts.touch('tg1', 'Коля', '');
  await accounts.touch('tg2', 'Петя', '');
  let r = await accounts.redeemPromo('tg1', code);
  assert.ok(r.admin);
  assert.equal(r.account.isAdmin, true);
  delete process.env.ADMIN_CODE_SHA256;
  const pid = 100002;
  const act = (action, body = {}) => adminAction(services, action, { pid, ...body }, { id: 'tg1' });
  r = await act('chips', { amount: 7000 });
  assert.equal(r.user.balance, 17000);
  r = await act('usd', { cents: 12345 });
  assert.equal(r.user.usd, 12345);
  r = await act('level', { level: 25 });
  assert.equal(r.user.level.level, 25);
  r = await act('stats', { hands: 10, wins: 4, won: 3000, lost: 1000 });
  assert.equal(r.user.stats.net, 2000);
  // Свои приписки, рамки, аватарки.
  r = await act('titleSave', { text: 'Шулер', color: 'red' });
  const titleId = r.id;
  r = await act('titleSave', { id: 'dron', text: 'Дрон-бомбардировщик', color: 'fire' });
  assert.ok(r.catalog.titles.find((t) => t.id === 'dron').text === 'Дрон-бомбардировщик');
  r = await act('title', { title: titleId, give: true });
  assert.deepEqual(r.user.titles, [titleId]);
  r = await act('frameSave', { name: 'Огонь', colors: ['#FF5500', '#FFD000'], glow: true, emoji: '🔥', count: 6 });
  const frameId = r.id;
  r = await act('frame', { frame: frameId, give: true });
  assert.deepEqual(r.user.frames, [frameId]);
  r = await act('avatarSave', { name: 'Кот', free: false, image: 'data:image/png;base64,iVBORw0KGgo=' });
  const avatarId = r.id;
  r = await act('avatar', { avatar: avatarId, give: true });
  assert.deepEqual(r.user.avatars, [avatarId]);
  // Достижения: забрали - само не откроется, выдали - есть.
  r = await act('achievement', { achievement: 'quads', give: true });
  assert.ok(r.user.achievements.find((a) => a.id === 'quads').unlocked);
  r = await act('achievement', { achievement: 'novice', give: false });
  assert.ok(!r.user.achievements.find((a) => a.id === 'novice').unlocked);
  r = await act('stats', { hands: 11 });
  assert.ok(!r.user.achievements.find((a) => a.id === 'novice').unlocked);
  // Карты колоды.
  r = await act('cards', { deck: 'foxmoon', cards: 'all', give: true });
  assert.equal(r.user.decks.find((d) => d.id === 'foxmoon').count, 52);
  r = await act('cards', { deck: 'foxmoon', cards: ['As'], give: false });
  assert.equal(r.user.decks.find((d) => d.id === 'foxmoon').count, 51);
  // ID и удаление.
  r = await act('pid', { newPid: 100001 });
  assert.ok(r.error); // занят
  r = await act('pid', { newPid: 777 });
  assert.equal(r.user.pid, 777);
  r = await adminAction(services, 'deleteUser', { pid: 777 }, { id: 'tg1' });
  assert.ok(r.ok);
  assert.equal(await accounts.get('tg2'), null);
  r = await adminAction(services, 'deleteUser', { pid: 100001 }, { id: 'tg1' });
  assert.ok(r.error); // себя нельзя
  // Новости: есть новость о релизе, можно добавить и удалить.
  assert.equal((await services.news.list())[0].id, 'release-1-0');
  r = await adminAction(services, 'newsSave', { title: 'Турнир', text: 'В субботу' });
  assert.equal(r.items.length, 2);
  r = await adminAction(services, 'newsDelete', { id: r.items[0].id });
  assert.equal(r.items.length, 1);
});

test('кейсы: цена в долларах, гарант новой карты, кешбэк, sold out и перезапуск', async () => {
  const { accounts, services } = await setup();
  await accounts.touch('tg1', 'Коля', '');
  const shop = services.shop;
  let r = await shop.saveCase({ name: 'Лисий', price: 100, cashback: 25, mode: 'count', limit: 40,
    drops: [{ kind: 'card', deck: 'foxmoon', weight: 1 }, { kind: 'chips', amount: 100, weight: 999 }] });
  assert.ok(r.ok, r.error);
  const id = r.id;
  r = await shop.open('tg1', id);
  assert.ok(r.error); // нет долларов
  await accounts.mutate('tg1', (acc) => {
    acc.usd = 10000;
  });
  // Почти всегда выпадают фишки, но каждое 10-е открытие - точно новая карта.
  let cards = 0;
  for (let i = 0; i < 30; i++) {
    r = await shop.open('tg1', id);
    assert.ok(!r.error, r.error);
    if (r.drop.kind === 'card') {
      assert.ok(r.drop.isNew);
      cards++;
    }
  }
  assert.ok(cards >= 3, `новых карт: ${cards}`);
  let acc = await accounts.get('tg1');
  assert.equal(acc.usd, 10000 - 30 * 100);
  // Повторка - кешбэк.
  await accounts.mutate('tg1', (a) => {
    a.cards.foxmoon = '1'.repeat(52);
    a.pity = {};
  });
  r = await shop.saveCase({ id, name: 'Лисий', price: 100, cashback: 25, mode: 'count', limit: 40,
    drops: [{ kind: 'card', deck: 'foxmoon', weight: 1 }] });
  const before = (await accounts.get('tg1')).usd;
  r = await shop.open('tg1', id);
  assert.equal(r.drop.isNew, false);
  assert.equal(r.drop.cashback, 25);
  assert.equal((await accounts.get('tg1')).usd, before - 100 + 25);
  // Лимит открытий: 31 из 40 - ещё 9, потом sold out.
  for (let i = 0; i < 9; i++) {
    assert.ok(!(await shop.open('tg1', id)).error);
  }
  r = await shop.open('tg1', id);
  assert.equal(r.error, 'Sold out');
  let list = await shop.showcase(await accounts.get('tg1'), await accounts.catalog());
  assert.equal(list[0].status, 'soldout');
  r = await shop.relaunch(id, { mode: 'forever' });
  list = await shop.showcase(await accounts.get('tg1'), await accounts.catalog());
  assert.equal(list[0].status, 'active');
  // Колоду можно собрать и использовать.
  r = await accounts.deckAction('tg1', 'build', 'foxmoon');
  assert.ok(r.built);
  r = await accounts.deckAction('tg1', 'use', 'foxmoon');
  assert.equal(r.account.deck, 'foxmoon');
  assert.equal(CARD_CODES.length, 52);
});
