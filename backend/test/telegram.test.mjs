// Проверка входа через Telegram: подпись initData.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { checkInitData, signInitData, userFromFields } from '../telegram.js';

const TOKEN = '123456:TEST';
const now = Date.now();
const user = JSON.stringify({ id: 777, first_name: 'Николай Длинноеимяпользователя', photo_url: 'https://t.me/i/userpic/320/x.svg' });

test('правильная подпись принимается, поддельная - нет', () => {
  const init = signInitData(TOKEN, { user, auth_date: String(Math.floor(now / 1000)), query_id: 'AAA' });
  const fields = checkInitData(init, TOKEN, now);
  assert.ok(fields);
  const u = userFromFields(fields);
  assert.equal(u.id, 777);
  assert.equal(Array.from(u.name).length, 16);
  assert.equal(checkInitData(init.replace('777', '778'), TOKEN, now), null);
  assert.equal(checkInitData(init, '123456:OTHER', now), null);
  assert.equal(checkInitData('', TOKEN, now), null);
});

test('старая подпись не принимается', () => {
  const init = signInitData(TOKEN, { user, auth_date: String(Math.floor(now / 1000) - 3 * 24 * 3600) });
  assert.equal(checkInitData(init, TOKEN, now), null);
});

test('поле signature: подпись по всем полям и без signature', () => {
  const authDate = String(Math.floor(now / 1000));
  // Подпись по всем полям, включая signature.
  const withSig = signInitData(TOKEN, { user, auth_date: authDate, signature: 'abc' });
  assert.ok(checkInitData(withSig, TOKEN, now));
  // Подпись без поля signature, а само поле передано.
  const fields = { user, auth_date: authDate };
  const dataCheck = Object.keys(fields).sort().map((k) => `${k}=${fields[k]}`).join('\n');
  const secret = createHmac('sha256', 'WebAppData').update(TOKEN).digest();
  const hash = createHmac('sha256', secret).update(dataCheck).digest('hex');
  const params = new URLSearchParams({ ...fields, signature: 'abc', hash });
  assert.ok(checkInitData(params.toString(), TOKEN, now));
});
