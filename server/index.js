// スケジュール確認アプリの通知サーバー（Railway で常時動かす）
//
// しくみ:
//   - 通知を受け取る端末は users/{uid}/pushSubs/{id} に購読情報を書く
//   - このサーバーは、その人の予定・タスク・設定（users/{uid}/events・tasks・settings）をリアルタイムに見ておき、
//     1分ごとに「今鳴らす通知」を自分で組み立てて Web プッシュで送る（schedule.js。アプリを開かなくても届き続ける）
//   - 朝のまとめ（設定 digest）も、その人の時刻になったら送る
//   - 通知のボタン（完了にする・10分後に再通知）は POST /action で受け、署名を確かめてから動く（actions.js）
//   - 以前のアプリが書く users/{uid}/pushQueue/main も読み、同じ通知は 1 回だけ送る
//
// 環境変数:
//   FIREBASE_SERVICE_ACCOUNT  Firebase の「サービスアカウントの秘密鍵」JSON（中身をそのまま、または base64）
//   APP_URL                   通知を押したときに開く URL（省略時は GitHub Pages）
//   VAPID_SUBJECT             連絡先（mailto:... 省略可）
//   PUBLIC_URL                このサーバーの URL（通知のボタン用。Railway で「Generate Domain」すれば自動で分かる）
//   PORT                      状態確認用（Railway が自動で設定）

import crypto from 'node:crypto';
import http from 'node:http';
import admin from 'firebase-admin';
import webpush from 'web-push';
import { dueItems, payloadOf, windowStart } from './due.js';
import { digestDue, remindersBetween, safeZone } from './schedule.js';
import { SNOOZE_MS, actionsFor, signAction, verifyAction } from './actions.js';

const APP_URL = process.env.APP_URL || 'https://kami2news.github.io/schedule-check/';
const PUBLIC_URL = (
  process.env.PUBLIC_URL ||
  (process.env.RAILWAY_PUBLIC_DOMAIN ? `https://${process.env.RAILWAY_PUBLIC_DOMAIN}` : '')
).replace(/\/$/, '');

function serviceAccount() {
  const raw = (process.env.FIREBASE_SERVICE_ACCOUNT || '').trim();
  if (!raw) {
    console.error('FIREBASE_SERVICE_ACCOUNT が設定されていません');
    process.exit(1);
  }
  const text = raw.startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8');
  return JSON.parse(text);
}

admin.initializeApp({ credential: admin.credential.cert(serviceAccount()) });
const db = admin.firestore();

// ---- VAPID 鍵（初回に作って Firestore の非公開の場所に保存。公開鍵だけアプリに見せる） ----
async function setupVapid() {
  const privRef = db.collection('serverPrivate').doc('vapid');
  let pub = process.env.VAPID_PUBLIC_KEY;
  let priv = process.env.VAPID_PRIVATE_KEY;
  if (!pub || !priv) {
    const snap = await privRef.get();
    if (snap.exists) {
      ({ publicKey: pub, privateKey: priv } = snap.data());
    } else {
      const keys = webpush.generateVAPIDKeys();
      pub = keys.publicKey;
      priv = keys.privateKey;
      await privRef.set({ publicKey: pub, privateKey: priv, createdAt: new Date() });
      console.log('VAPID 鍵を新しく作りました');
    }
  }
  webpush.setVapidDetails(process.env.VAPID_SUBJECT || 'mailto:noreply@example.com', pub, priv);
  await db.collection('public').doc('push').set({ vapidPublicKey: pub, updatedAt: new Date() });
}

// ---- 通知のボタン用の署名の鍵（初回に作って非公開の場所に保存） ----
let actionSecret = null;
async function setupActionSecret() {
  const ref = db.collection('serverPrivate').doc('actions');
  const snap = await ref.get();
  if (snap.exists && snap.data().secret) {
    actionSecret = snap.data().secret;
  } else {
    actionSecret = crypto.randomBytes(32).toString('base64url');
    await ref.set({ secret: actionSecret, createdAt: new Date() });
  }
}

// ---- リアルタイムに持っておくデータ ----
const queues = new Map(); // uid -> items（以前のアプリが書く一覧）
const events = new Map(); // uid -> Map(id -> 予定)
const tasks = new Map(); // uid -> Map(id -> タスク)
const settings = new Map(); // uid -> 設定（tz・weekStartsSunday・digest）
const snoozes = new Map(); // uid -> Map(docId -> {ref, item})（10分後に再通知）
const subs = new Map(); // uid -> Map(docId -> {ref, sub})
const sent = new Map(); // `${k}|${at}` -> 送った時刻（重複防止）
let lastRun = null;
let stats = { sent: 0, failed: 0, removed: 0 };

const uidOf = (ref) => ref.parent.parent.id;

// Firestore の監視は、エラーが起きると止まる。止まったら30秒後に張り直す。
// 戻り値は、最初の読み込みが終わったら解決する（読み込む前に送り漏らさないよう、待ってから送り始める）
function listen(name, onChange, reset) {
  return new Promise((resolve) => {
    db.collectionGroup(name).onSnapshot(
      (snap) => {
        snap.docChanges().forEach(onChange);
        resolve();
      },
      (e) => {
        console.error(`${name} の監視が止まりました（30秒後に再開）:`, e.message);
        resolve();
        setTimeout(() => {
          reset();
          listen(name, onChange, reset);
        }, 30000);
      },
    );
  });
}

/** users/{uid}/{name}/{id} を uid ごとの Map に持つ */
function mirror(store, map = (d) => d) {
  return [
    (ch) => {
      const uid = uidOf(ch.doc.ref);
      const m = store.get(uid) || new Map();
      if (ch.type === 'removed') m.delete(ch.doc.id);
      else m.set(ch.doc.id, map(ch.doc.data(), ch.doc));
      if (m.size) store.set(uid, m);
      else store.delete(uid);
    },
    () => store.clear(),
  ];
}

function watch() {
  const ready = [];
  ready.push(
    listen(
      'pushQueue',
      (ch) => {
        const uid = uidOf(ch.doc.ref);
        if (ch.type === 'removed') queues.delete(uid);
        else queues.set(uid, ch.doc.data().items || []);
      },
      () => queues.clear(),
    ),
  );

  ready.push(
    listen(
      'pushSubs',
      ...mirror(subs, (d, doc) => ({ ref: doc.ref, sub: { endpoint: d.endpoint, keys: d.keys } })),
    ),
  );
  ready.push(listen('events', ...mirror(events)));
  ready.push(listen('tasks', ...mirror(tasks)));
  ready.push(
    listen(
      'settings',
      (ch) => {
        if (ch.doc.id !== 'main') return;
        const uid = uidOf(ch.doc.ref);
        if (ch.type === 'removed') settings.delete(uid);
        else settings.set(uid, ch.doc.data());
      },
      () => settings.clear(),
    ),
  );
  ready.push(listen('pushSnooze', ...mirror(snoozes, (d, doc) => ({ ref: doc.ref, item: d }))));

  // アプリの「テスト通知」ボタン
  listen(
    'pushTest',
    (ch) => {
      if (ch.type === 'removed') return;
      const uid = uidOf(ch.doc.ref);
      const item = { k: `test-${Date.now()}`, t: 'テスト通知', b: '通知の設定ができています' };
      sendToUser(uid, item)
        .catch((e) => console.error('テスト通知に失敗:', e.message))
        .finally(() => ch.doc.ref.delete().catch(() => {}));
    },
    () => {},
  );
  return Promise.all(ready);
}

function actOf(uid, item) {
  if (!PUBLIC_URL || !actionSecret) return null;
  const actions = actionsFor(item);
  if (!actions.length) return null;
  const token = signAction(actionSecret, {
    u: uid,
    k: item.k,
    at: item.at,
    t: item.t,
    b: item.b,
    ...(item.task ? { task: item.task } : {}),
  });
  return { actions, endpoint: `${PUBLIC_URL}/action`, token };
}

async function sendToUser(uid, item) {
  const m = subs.get(uid);
  if (!m) return;
  const payload = payloadOf(item, APP_URL, actOf(uid, item));
  await Promise.all(
    [...m.values()].map(async ({ ref, sub }) => {
      try {
        await webpush.sendNotification(sub, payload, { TTL: 3600, urgency: 'high' });
        stats.sent++;
      } catch (e) {
        // 端末側で購読が消えている（アプリ削除・許可の取り消しなど）
        if (e.statusCode === 404 || e.statusCode === 410) {
          await ref.delete().catch(() => {});
          stats.removed++;
        } else {
          stats.failed++;
          console.error(`送信に失敗 (${e.statusCode || ''}):`, e.body || e.message);
        }
      }
    }),
  );
}

/** その人に今 (from, now] に送る通知 */
function itemsFor(uid, from, now) {
  const s = settings.get(uid) || {};
  const opt = { tz: safeZone(s.tz), sunday: s.weekStartsSunday !== false };
  const evs = [...(events.get(uid)?.values() || [])];
  const tks = [...(tasks.get(uid)?.values() || [])];
  const list = [
    ...remindersBetween(evs, tks, from, now, opt),
    ...dueItems(queues.get(uid), from, now),
  ];
  const d = digestDue(s, evs, tks, from, now, opt);
  if (d) list.push(d);
  return list;
}

async function tick() {
  const now = Date.now();
  const from = windowStart(lastRun, now);
  for (const uid of subs.keys()) {
    for (const item of itemsFor(uid, from, now)) {
      const key = `${item.k}|${item.at}`;
      if (sent.has(key)) continue; // 同じ通知（新旧の一覧の重なりなど）は 1 回だけ
      sent.set(key, now);
      await sendToUser(uid, item);
    }
    // 10分後に再通知: 時刻が来たら送って消す
    for (const [id, { ref, item }] of snoozes.get(uid) || []) {
      if (typeof item.at !== 'number' || item.at > now) continue;
      snoozes.get(uid)?.delete(id);
      await ref.delete().catch(() => {});
      await sendToUser(uid, item);
    }
  }
  lastRun = now;
  // 1日より古い送信記録は捨てる
  for (const [k, t] of sent) if (now - t > 86400000) sent.delete(k);
  await db.collection('serverPrivate').doc('state').set({ lastRun: now }, { merge: true });
}

// ---- 通知のボタンが押された（Service Worker から届く） ----
async function handleAction(text) {
  let req;
  try {
    req = JSON.parse(text);
  } catch (_) {
    return 400;
  }
  const data = verifyAction(actionSecret, req && req.token);
  if (!data) return 403;
  const userRef = db.collection('users').doc(data.u);
  if (req.action === 'done' && data.task) {
    await userRef
      .collection('tasks')
      .doc(data.task)
      .update({ done: true, updatedAt: admin.firestore.FieldValue.serverTimestamp() })
      .catch(() => {});
    return 200;
  }
  if (req.action === 'snooze') {
    const at = Date.now() + SNOOZE_MS;
    const base = String(data.k).replace(/^s:/, '');
    await userRef.collection('pushSnooze').add({
      k: `s:${base}`,
      at,
      t: data.t || '通知',
      b: data.b || '',
      ...(data.task ? { task: data.task } : {}),
      createdAt: new Date(),
    });
    return 200;
  }
  return 400;
}

function loop() {
  // 毎分 0 秒の少し後に動かす
  const wait = 60000 - (Date.now() % 60000) + 1000;
  setTimeout(async () => {
    try {
      await tick();
    } catch (e) {
      console.error('確認に失敗:', e.message);
    }
    loop();
  }, wait);
}

// 状態確認用（予定の中身は出さない）と、通知のボタンの受け口
http
  .createServer((req, res) => {
    const cors = {
      'access-control-allow-origin': '*',
      'access-control-allow-methods': 'GET, POST, OPTIONS',
      'access-control-allow-headers': 'content-type',
    };
    if (req.method === 'OPTIONS') {
      res.writeHead(204, cors);
      res.end();
      return;
    }
    if (req.method === 'POST' && req.url === '/action') {
      let text = '';
      req.on('data', (c) => {
        text += c;
        if (text.length > 8192) req.destroy();
      });
      req.on('end', async () => {
        const code = await handleAction(text).catch((e) => {
          console.error('ボタンの処理に失敗:', e.message);
          return 500;
        });
        res.writeHead(code, { ...cors, 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: code === 200 }));
      });
      return;
    }
    res.writeHead(200, { ...cors, 'content-type': 'application/json; charset=utf-8' });
    res.end(
      JSON.stringify({
        ok: true,
        users: subs.size,
        withEvents: events.size,
        actions: Boolean(PUBLIC_URL),
        lastRun: lastRun && new Date(lastRun).toISOString(),
        ...stats,
      }),
    );
  })
  .listen(process.env.PORT || 8080);

process.on('unhandledRejection', (e) => console.error('処理されなかったエラー:', e));

const state = await db.collection('serverPrivate').doc('state').get();
lastRun = state.exists ? state.data().lastRun : null;
await setupVapid();
await setupActionSecret();
await watch();
loop();
console.log(
  `通知サーバーを起動しました（通知のボタン: ${PUBLIC_URL ? PUBLIC_URL : 'なし。Generate Domain すると使えます'}）`,
);
