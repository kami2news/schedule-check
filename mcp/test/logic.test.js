import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createEvent, deleteEvent, occurrencesBetween, updateEvent, normalizeDeadline, repeatLabel } from '../logic.js';
import { dayOf } from '../schedule.js';

const ctx = { calendars: [{ id: 'other', name: '予定' }, { id: 'shift', name: 'シフト' }], sunday: true, defaults: { timed: null, allDay: null, deadline: null } };
const days = (events, a, b) => occurrencesBetween(events, dayOf(a), dayOf(b)).map(({ e, day }) => `${new Date(day * 864e5).toISOString().slice(5, 10)} ${e.title}`);
function apply(events, writes) {
  const m = new Map(events.map((e) => [e.id, e]));
  for (const w of writes) {
    if (w.put && w.put[0] === 'events') m.set(w.put[1].id, w.put[1]);
    if (w.remove && w.remove[0] === 'events') m.delete(w.remove[1]);
  }
  return [...m.values()];
}

test('schedule.js は通知サーバーと同じもの', () => {
  const a = fs.readFileSync(new URL('../schedule.js', import.meta.url), 'utf8');
  const b = fs.readFileSync(new URL('../../server/schedule.js', import.meta.url), 'utf8');
  assert.equal(a, b, 'server/schedule.js を変えたら mcp/schedule.js にもコピーしてください');
});

test('夜勤は翌日に終わる・24:00 終わりも翌日', () => {
  const { event } = createEvent({ title: '夜勤', date: '2026-12-10', start: '22:00', end: '6:00', calendar: 'シフト' }, ctx);
  assert.equal(event.endOffset, 1);
  assert.equal(event.calendar, 'shift');
  const { event: e2 } = createEvent({ title: 'x', date: '2026-12-10', start: '20:00', end: '24:00' }, ctx);
  assert.equal(e2.endOffset, 1);
  assert.equal(e2.endMin, 0);
  const { event: e3 } = createEvent({ title: '合宿', date: '2026-12-10', endDate: '2026-12-12' }, ctx);
  assert.equal(e3.endOffset, 2);
  assert.equal(e3.startMin, null);
  assert.deepEqual(days([e3], '2026-12-09', '2026-12-13'), ['12-10 合宿']);
});

test('この回以降を変える: 元は前日で終わり、新しい繰り返しが続く（曜日を変えると除外日もずれる）', () => {
  let events = [];
  const { event: s, writes } = createEvent({ title: 'ゼミ', date: '2026-12-01', start: '13:00', end: '14:30', repeat: { weekdays: [2] } }, ctx);
  events = apply(events, writes);
  events = apply(events, deleteEvent(events, [], s.id, 'this', '2026-12-22', ctx).writes);
  const r = updateEvent(events, [], s.id, { date: '2026-12-17', repeat: { weekdays: [4] } }, 'following', '2026-12-15', ctx);
  events = apply(events, r.writes);
  assert.equal(r.series.repeatUntil, '2026-12-14T00:00:00.000');
  assert.equal(r.event.seriesId, s.id);
  assert.deepEqual(r.event.exdates, ['2026-12-24T00:00:00.000']);
  assert.deepEqual(days(events, '2026-12-01', '2026-12-31'), ['12-01 ゼミ', '12-08 ゼミ', '12-17 ゼミ', '12-31 ゼミ']);
  assert.equal(repeatLabel(r.event), '毎週木曜');
});

test('すべて消すと切り出した回もいっしょに消え、未完了の関連タスクも消える', () => {
  let events = [];
  const { event: s, writes } = createEvent({ title: '授業', date: '2026-12-07', start: '9:00', end: '10:40', repeat: { freq: 'weekly' } }, ctx);
  events = apply(events, writes);
  const one = updateEvent(events, [], s.id, { start: '11:00', end: '12:40' }, 'this', '2026-12-14', ctx);
  events = apply(events, one.writes);
  const tasks = [
    { id: 't1', title: '課題', eventId: one.event.id, done: false },
    { id: 't2', title: '済んだ課題', eventId: s.id, done: true },
  ];
  const r = deleteEvent(events, tasks, s.id, 'all', null, ctx);
  assert.deepEqual(r.writes.map((w) => (w.remove || w.put).join(':')).sort(), [`events:${one.event.id}`, `events:${s.id}`, 'tasks:t1'].sort());
});

test('この回のみ: その回のタスクは切り出した予定へ付け替える', () => {
  const { event: s } = createEvent({ title: '授業', date: '2026-12-07', start: '9:00', repeat: {} }, ctx);
  const tasks = [{ id: 'a', title: '小テスト', eventId: s.id, eventDate: '2026-12-14T00:00:00.000' }];
  const r = updateEvent([s], tasks, s.id, { title: '授業（補講）' }, 'this', '2026-12-14', ctx);
  const moved = r.writes.find((w) => w.put?.[0] === 'tasks').put[1];
  assert.equal(moved.eventId, r.event.id);
  assert.equal(moved.eventDate, null);
  assert.throws(() => updateEvent([s], [], s.id, {}, 'this', '2026-12-15', ctx), /回ではありません/);
});

test('締め切りのそろえ方はアプリと同じ', () => {
  const d = dayOf('2026-12-20');
  assert.deepEqual(normalizeDeadline(d, 0), [d - 1, null]);
  assert.deepEqual(normalizeDeadline(d, 23 * 60 + 59), [d, null]);
  assert.deepEqual(normalizeDeadline(d, 24 * 60), [d, null]);
  assert.deepEqual(normalizeDeadline(d, 12 * 60), [d, 720]);
});
