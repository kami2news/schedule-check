// 共通のテストデータ（test/fixtures/push_parity.json）の「期待する通知」を作り直す。
// 使い方: node server/test/make_parity.mjs  （入力の events・tasks を変えたときだけ）
import fs from 'node:fs';
import { remindersBetween, isoDay } from '../schedule.js';

const path = new URL('../../test/fixtures/push_parity.json', import.meta.url);
const fx = JSON.parse(fs.readFileSync(path, 'utf8'));
const from = Date.parse(fx.from + 'Z');
const to = Date.parse(fx.to + 'Z');
const items = remindersBetween(fx.events, fx.tasks, from, to, { tz: 'UTC', sunday: true });
fx.expected = items.map((i) => ({ k: i.k, at: new Date(i.at).toISOString().slice(0, 16), t: i.t, b: i.b }));
fs.writeFileSync(path, JSON.stringify(fx, null, 2) + '\n');
console.log(`${fx.expected.length} 件`);
