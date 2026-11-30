// 通知のボタン（「完了にする」「10分後に再通知」）用の合言葉。
// 通知の中身に「誰の・どの通知か」と署名を入れておき、押されたらサーバーが署名を確かめてから動く。
import crypto from 'node:crypto';

const b64u = (buf) => Buffer.from(buf).toString('base64url');

/** 署名つきの合言葉を作る。[data] は { u: uid, k, at, t, b, task? } */
export function signAction(secret, data, now = Date.now()) {
  const body = b64u(JSON.stringify({ ...data, exp: now + 7 * 86400000 }));
  const sig = b64u(crypto.createHmac('sha256', secret).update(body).digest());
  return `${body}.${sig}`;
}

/** 合言葉を確かめる。正しく期限内なら中身、そうでなければ null */
export function verifyAction(secret, token, now = Date.now()) {
  if (typeof token !== 'string') return null;
  const [body, sig] = token.split('.');
  if (!body || !sig) return null;
  const want = crypto.createHmac('sha256', secret).update(body).digest();
  const got = Buffer.from(sig, 'base64url');
  if (got.length !== want.length || !crypto.timingSafeEqual(got, want)) return null;
  try {
    const data = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
    if (typeof data.exp !== 'number' || data.exp < now) return null;
    if (typeof data.u !== 'string' || !data.u) return null;
    return data;
  } catch (_) {
    return null;
  }
}

/** 通知に付けるボタン。タスクは「完了にする」も、朝のまとめ・テストには付けない */
export function actionsFor(item) {
  if (item.digest || String(item.k).startsWith('test-')) return [];
  const list = [];
  if (item.task) list.push({ action: 'done', title: '完了にする' });
  list.push({ action: 'snooze', title: '10分後に再通知' });
  return list;
}

export const SNOOZE_MS = 10 * 60000;
