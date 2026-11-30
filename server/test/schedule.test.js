import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
  dayOf,
  digestDue,
  digestFor,
  fmtDate,
  localDay,
  remindersBetween,
  safeZone,
  wallToMs,
} from '../schedule.js';
import { actionsFor, signAction, verifyAction } from '../actions.js';
import { payloadOf } from '../due.js';

const fx = JSON.parse(
  fs.readFileSync(new URL('../../test/fixtures/push_parity.json', import.meta.url), 'utf8'),
);

test('アプリと同じ通知を組み立てる（共通データ）', () => {
  const items = remindersBetween(fx.events, fx.tasks, Date.parse(fx.from + 'Z'), Date.parse(fx.to + 'Z'), {
    tz: 'UTC',
  });
  const got = items.map((i) => ({ k: i.k, at: new Date(i.at).toISOString().slice(0, 16), t: i.t, b: i.b }));
  assert.deepEqual(got, fx.expected);
  // 完了済み・通知なしは入らない
  assert.ok(!got.some((i) => i.k.startsWith('t:t3') || i.k.startsWith('e:noremind')));
});

test('日本時間: 9:00 の予定の 10 分前は UTC 23:50（前日）', () => {
  const day = dayOf('2026-12-02T00:00:00.000');
  assert.equal(new Date(wallToMs(day, 9 * 60, 'Asia/Tokyo')).toISOString(), '2026-12-02T00:00:00.000Z');
  const e = { id: 'x', title: '授業', date: '2026-12-02T00:00:00.000', startMin: 540, endMin: 630, reminder: 10 };
  const [r] = remindersBetween([e], [], Date.parse('2026-12-01T23:00:00Z'), Date.parse('2026-12-02T01:00:00Z'), {
    tz: 'Asia/Tokyo',
  });
  assert.equal(new Date(r.at).toISOString(), '2026-12-01T23:50:00.000Z');
  assert.equal(r.b, '今日 12/2（水） 9:00〜10:30');
  assert.equal(localDay(r.at, 'Asia/Tokyo'), day);
  assert.equal(safeZone('Not/AZone'), 'Asia/Tokyo');
});

test('アプリを開かなくても、ずっと先の繰り返しの回も通知する（30日の制限なし）', () => {
  const e = { id: 'w', title: '毎週の授業', date: '2026-04-06T00:00:00.000', startMin: 540, endMin: 630, weekly: true, reminder: 0 };
  const from = Date.parse('2027-03-01T00:00:00Z');
  const items = remindersBetween([e], [], from, from + 7 * 86400000, { tz: 'UTC' });
  assert.equal(items.length, 1);
  assert.equal(items[0].k, 'e:w@2027-03-01');
});

test('朝のまとめ: 予定（日をまたぐものも）と締め切りを時刻順に。何もなければ送らない', () => {
  const day = dayOf('2026-12-04T00:00:00.000');
  const d = digestFor(fx.events, fx.tasks, day);
  // 12/4（金）: 前の晩からの夜勤の続きと、13:00 の締め切り（隔週のバイトは火・木なので無い）
  assert.equal(d.t, `今日の予定 ${fmtDate(day)}（予定 1件・締め切り 1件）`);
  assert.deepEqual(d.b.split('\n'), ['（続き） 夜勤', '締め切り 13:00 レポート提出']);
  const d2 = digestFor(fx.events, fx.tasks, dayOf('2026-12-03T00:00:00.000'));
  assert.deepEqual(d2.b.split('\n'), ['17:00〜22:00 バイト', '22:00〜翌5:00 夜勤']);
  assert.equal(digestFor([], [], day), null);

  const settings = { digest: { on: true, min: 420 }, tz: 'Asia/Tokyo' };
  const at = wallToMs(day, 420, 'Asia/Tokyo');
  const due = digestDue(settings, fx.events, fx.tasks, at - 60000, at, { tz: 'Asia/Tokyo' });
  assert.equal(due.k, 'd:2026-12-04');
  assert.equal(due.digest, true);
  assert.equal(digestDue(settings, fx.events, fx.tasks, at, at + 60000, { tz: 'Asia/Tokyo' }), null);
  assert.equal(digestDue({ digest: { on: false, min: 420 } }, fx.events, fx.tasks, at - 60000, at), null);
});

test('通知のボタン: 署名を確かめ、書き換え・期限切れは断る', () => {
  const secret = 'test-secret';
  const tok = signAction(secret, { u: 'uid1', k: 't:t1@x', at: 1, t: 'A', b: '', task: 't1' }, 1000);
  assert.equal(verifyAction(secret, tok, 2000).task, 't1');
  assert.equal(verifyAction('other', tok, 2000), null);
  const [body, sig] = tok.split('.');
  const forged = Buffer.from(JSON.stringify({ u: 'uid2', exp: 9e15 })).toString('base64url');
  assert.equal(verifyAction(secret, `${forged}.${sig}`, 2000), null);
  assert.equal(verifyAction(secret, tok, 1000 + 8 * 86400000), null);
  assert.equal(verifyAction(secret, body, 2000), null);

  assert.deepEqual(actionsFor({ k: 't:1', task: 't1' }).map((a) => a.action), ['done', 'snooze']);
  assert.deepEqual(actionsFor({ k: 'e:1' }).map((a) => a.action), ['snooze']);
  assert.deepEqual(actionsFor({ k: 'd:1', digest: true }), []);

  const p = JSON.parse(payloadOf({ k: 'e:1', t: 'A', b: 'B' }, 'https://app/', {
    actions: actionsFor({ k: 'e:1' }),
    endpoint: 'https://srv/action',
    token: 'x.y',
  }));
  assert.equal(p.actions[0].action, 'snooze');
  assert.deepEqual(p.act, { endpoint: 'https://srv/action', token: 'x.y' });
});
