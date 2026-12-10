// claude.ai がつなぐのと同じ流れ（登録 → ログイン → トークン → ツール）を、偽 Firebase で通しで確かめる
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { installFakeFirebase } from './fake_firebase.js';
import { createApp } from '../index.js';

const users = {
  me: { uid: 'uidMe', email: 'me@example.com', refreshToken: 'rt-me-0123456789abcdef' },
  other: { uid: 'uidOther', email: 'other@example.com', refreshToken: 'rt-other-0123456789abcdef' },
};
let fb, srv, base;
const REDIRECT = 'https://claude.ai/api/mcp/auth_callback';

before(async () => {
  fb = installFakeFirebase({ users });
  fb.put('users/uidMe/settings/main', { weekStartsSunday: true, tz: 'Asia/Tokyo', remind: { timed: 10, allDay: null, deadline: 360 } });
  fb.put('users/uidMe/calendars/other', { id: 'other', name: '予定', color: 0xff038387, order: 0 });
  fb.put('users/uidMe/calendars/lecture', { id: 'lecture', name: '授業', color: 0xff4f6bed, order: 2 });
  fb.put('users/uidOther/events/secret', { id: 'secret', title: 'ほかの人の予定', date: '2026-12-10T00:00:00.000' });
  const { app } = createApp({ TOKEN_SECRET: crypto.randomBytes(32).toString('hex'), PORT: '0', PUBLIC_URL: 'http://localhost:1' });
  await new Promise((r) => (srv = app.listen(0, r)));
  base = `http://localhost:${srv.address().port}`;
});
after(() => {
  srv.close();
  fb.restore();
});

async function connect(user) {
  const reg = await fetch(`${base}/register`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'Claude', redirect_uris: [REDIRECT], token_endpoint_auth_method: 'none', grant_types: ['authorization_code', 'refresh_token'], response_types: ['code'] }),
  });
  assert.equal(reg.status, 201);
  const client = await reg.json();
  const verifier = crypto.randomBytes(32).toString('base64url');
  const challenge = crypto.createHash('sha256').update(verifier).digest('base64url');
  const q = new URLSearchParams({ response_type: 'code', client_id: client.client_id, redirect_uri: REDIRECT, code_challenge: challenge, code_challenge_method: 'S256', state: 'st1', scope: 'schedule' });
  const page = await fetch(`${base}/authorize?${q}`);
  assert.equal(page.status, 200);
  const html = await page.text();
  assert.match(html, /Google でログインしてつなぐ/);
  const pending = JSON.parse(/const pending = ("[^"]+");/.exec(html)[1]);
  const fin = await fetch(`${base}/oauth/finish`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ pending, refreshToken: user.refreshToken }) });
  assert.equal(fin.status, 200);
  const back = new URL((await fin.json()).redirect);
  assert.equal(back.origin + back.pathname, REDIRECT);
  assert.equal(back.searchParams.get('state'), 'st1');
  const tok = await fetch(`${base}/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'authorization_code', code: back.searchParams.get('code'), code_verifier: verifier, client_id: client.client_id, redirect_uri: REDIRECT }),
  });
  assert.equal(tok.status, 200);
  const tokens = await tok.json();
  // 同じ認可コードは 2 回使えない
  const again = await fetch(`${base}/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'authorization_code', code: back.searchParams.get('code'), code_verifier: verifier, client_id: client.client_id, redirect_uri: REDIRECT }),
  });
  assert.equal(again.status, 400);
  return { client, tokens };
}

let rpcId = 0;
async function rpc(token, method, params) {
  const res = await fetch(`${base}/mcp`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json', accept: 'application/json, text/event-stream' },
    body: JSON.stringify({ jsonrpc: '2.0', id: ++rpcId, method, params }),
  });
  assert.equal(res.status, 200, await res.clone().text());
  return (await res.json()).result;
}
const call = async (token, name, args = {}) => {
  const r = await rpc(token, 'tools/call', { name, arguments: args });
  return r.isError ? { error: r.content[0].text } : r.structuredContent;
};

test('claude.ai 以外の戻り先は登録できない', async () => {
  const reg = await fetch(`${base}/register`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'x', redirect_uris: ['https://evil.example/cb'], token_endpoint_auth_method: 'none' }),
  });
  assert.equal(reg.status, 400);
});

test('トークンが無いと /mcp は 401', async () => {
  const res = await fetch(`${base}/mcp`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' });
  assert.equal(res.status, 401);
  assert.match(res.headers.get('www-authenticate'), /resource_metadata=/);
});

test('つないで、予定とタスクを読み書きできる（本人のデータだけ）', async () => {
  const { client, tokens } = await connect(users.me);
  const at = tokens.access_token;
  await rpc(at, 'initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 't', version: '1' } });
  const list = await rpc(at, 'tools/list', {});
  assert.deepEqual(list.tools.map((t) => t.name).sort(), [
    'create_event', 'create_task', 'delete_event', 'delete_task', 'get_event', 'list_calendars', 'list_events', 'list_tasks', 'update_event', 'update_task',
  ]);

  const cals = await call(at, 'list_calendars');
  assert.deepEqual(cals.calendars.map((c) => c.name), ['予定', '授業']);
  assert.equal(cals.timeZone, 'Asia/Tokyo');

  // 毎週の授業
  const made = await call(at, 'create_event', { title: '気象学', date: '2026-12-07', start: '9:00', end: '10:40', calendar: '授業', repeat: { freq: 'weekly', weekdays: ['月'] }, repeatUntil: '2027-01-25' });
  assert.equal(made.created.repeat, '毎週月曜');
  assert.deepEqual(made.created.reminders, [10]); // 既定の通知
  const saved = fb.get(`users/uidMe/events/${made.created.id}`);
  assert.equal(saved.date, '2026-12-07T00:00:00.000');
  assert.equal(saved.calendar, 'lecture');
  assert.equal(saved.startMin, 540);
  assert.equal(fb.raw(`users/uidMe/events/${made.created.id}`).startMin.integerValue, '540');
  assert.ok(fb.raw(`users/uidMe/events/${made.created.id}`).updatedAt.timestampValue);

  // この回のみ変更 → 単発の予定が切り出される
  const one = await call(at, 'update_event', { id: made.created.id, scope: 'this', occurrenceDate: '2026-12-14', start: '13:00', end: '14:40', place: '5号館' });
  assert.equal(one.updated.date, '2026-12-14');
  assert.equal(one.updated.start, '13:00');
  const ev = await call(at, 'list_events', { from: '2026-12-07', to: '2026-12-21' });
  assert.deepEqual(ev.events.map((e) => `${e.date} ${e.time}`), ['2026-12-07 9:00〜10:40', '2026-12-14 13:00〜14:40', '2026-12-21 9:00〜10:40']);

  // 休講（この回だけ消す）
  await call(at, 'delete_event', { id: made.created.id, scope: 'this', occurrenceDate: '2026-12-21' });
  const ev2 = await call(at, 'list_events', { from: '2026-12-20', to: '2026-12-28' });
  assert.deepEqual(ev2.events.map((e) => e.date), ['2026-12-28']);

  // 繰り返しは scope が必須
  const noScope = await call(at, 'update_event', { id: made.created.id, title: 'x' });
  assert.match(noScope.error, /scope/);

  // 締め切り: 0:00 は前日の終日、既定の通知が付く
  const t = await call(at, 'create_task', { title: 'レポート提出', due: '2026-12-20', dueTime: '0:00' });
  assert.equal(t.created.due, '2026-12-19');
  assert.equal(t.created.dueTime, undefined);
  assert.deepEqual(t.created.reminders, [360]);
  const t2 = await call(at, 'create_task', { title: 'ES', due: '2026-12-20', dueTime: '12:00' });
  assert.equal(t2.created.dueTime, '12:00');
  await call(at, 'update_task', { id: t.created.id, done: true });
  const open = await call(at, 'list_tasks');
  assert.deepEqual(open.tasks.map((x) => x.title), ['ES']);

  // ほかの人のデータは見えない・書けない
  const all = await call(at, 'list_events', { from: '2026-12-01', to: '2026-12-31' });
  assert.ok(!all.events.some((e) => e.title === 'ほかの人の予定'));
  assert.ok(fb.keys().filter((k) => k.startsWith('users/uidOther/')).length === 1);
  assert.ok(fb.keys().every((k) => k.startsWith('users/uidMe/') || k === 'users/uidOther/events/secret'));

  // リフレッシュ
  const ref = await fetch(`${base}/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: tokens.refresh_token, client_id: client.client_id }),
  });
  assert.equal(ref.status, 200);
  const at2 = (await ref.json()).access_token;
  assert.equal((await call(at2, 'list_tasks')).count, 1);

  // 偽のトークンは通らない
  const bad = await fetch(`${base}/mcp`, { method: 'POST', headers: { authorization: `Bearer ${at.slice(0, -4)}AAAA`, 'content-type': 'application/json' }, body: '{}' });
  assert.equal(bad.status, 401);
});

test('ALLOWED_EMAILS に無いアカウントはつなげない', async () => {
  const { app } = createApp({ TOKEN_SECRET: crypto.randomBytes(32).toString('hex'), PUBLIC_URL: 'http://localhost:1', ALLOWED_EMAILS: 'me@example.com' });
  const s = await new Promise((r) => { const x = app.listen(0, () => r(x)); });
  const b = `http://localhost:${s.address().port}`;
  try {
    const client = await (await fetch(`${b}/register`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ redirect_uris: [REDIRECT], token_endpoint_auth_method: 'none' }) })).json();
    const q = new URLSearchParams({ response_type: 'code', client_id: client.client_id, redirect_uri: REDIRECT, code_challenge: 'x'.repeat(43), code_challenge_method: 'S256' });
    const pending = JSON.parse(/const pending = ("[^"]+");/.exec(await (await fetch(`${b}/authorize?${q}`)).text())[1]);
    const no = await fetch(`${b}/oauth/finish`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ pending, refreshToken: users.other.refreshToken }) });
    assert.equal(no.status, 403);
    const yes = await fetch(`${b}/oauth/finish`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ pending, refreshToken: users.me.refreshToken }) });
    assert.equal(yes.status, 200);
  } finally {
    s.close();
  }
});
