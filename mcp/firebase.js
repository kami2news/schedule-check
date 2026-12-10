// 彩月さん本人のログイン（Firebase の ID トークン）で Firestore を読み書きする。
// サービスアカウント（管理者の鍵）は使わないので、Firestore のセキュリティルールがそのまま効き、
// このサーバーからは本人のデータ（users/{本人のuid}/...）にしか届かない。
import crypto from 'node:crypto';

export const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'schedule-list-7f9d8';
// ウェブアプリの API キー（lib/firebase_options.dart と同じ。公開してよい値）
export const API_KEY = process.env.FIREBASE_API_KEY || 'AIzaSyBM_tAWt_wQ3oztZL8tfkUqYdrk8FqgN6s';
export const AUTH_DOMAIN = process.env.FIREBASE_AUTH_DOMAIN || `${PROJECT_ID}.firebaseapp.com`;
export const WEB_APP_ID = process.env.FIREBASE_APP_ID || '1:919664126735:web:55fb558bec87252d36ec7a';

const DOCS = `https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const NAME_ROOT = `projects/${PROJECT_ID}/databases/(default)/documents`;

export class FirebaseError extends Error {
  constructor(message, status) {
    super(message);
    this.status = status;
  }
}

async function call(url, init) {
  const res = await fetch(url, init);
  const text = await res.text();
  let body = null;
  try {
    body = text ? JSON.parse(text) : {};
  } catch (_) {}
  if (!res.ok) {
    const msg = body?.error?.message || body?.error_description || text.slice(0, 200);
    throw new FirebaseError(`${res.status} ${msg}`, res.status);
  }
  return body ?? {};
}

// ---- ログイン ----

const idTokens = new Map(); // refresh token のハッシュ -> { token, uid, until }

/** Firebase の refresh token から ID トークンを得る（1 時間ほど使い回す） */
export async function idTokenFor(refreshToken) {
  const h = crypto.createHash('sha256').update(refreshToken).digest('hex');
  const hit = idTokens.get(h);
  if (hit && hit.until > Date.now()) return hit;
  const body = await call(`https://securetoken.googleapis.com/v1/token?key=${API_KEY}`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: refreshToken }),
  });
  const out = {
    token: body.id_token,
    uid: body.user_id,
    until: Date.now() + (Number(body.expires_in) || 3600) * 1000 - 5 * 60000,
  };
  if (idTokens.size > 500) idTokens.clear();
  idTokens.set(h, out);
  return out;
}

/** ID トークンの持ち主のメールアドレス（確認済みかどうかも） */
export async function lookupUser(idToken) {
  const body = await call(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${API_KEY}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ idToken }),
  });
  const u = body.users?.[0] || {};
  return { uid: u.localId, email: (u.email || '').toLowerCase(), emailVerified: u.emailVerified === true };
}

// ---- Firestore の値の形 ----

export function encodeValue(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') {
    return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  }
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(encodeValue) } };
  if (typeof v === 'object') return { mapValue: { fields: encodeFields(v) } };
  throw new Error(`保存できない値です: ${typeof v}`);
}

export function encodeFields(obj) {
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (v !== undefined) out[k] = encodeValue(v);
  }
  return out;
}

export function decodeValue(v) {
  if (!v || typeof v !== 'object') return null;
  if ('nullValue' in v) return null;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return Number(v.doubleValue);
  if ('stringValue' in v) return v.stringValue;
  if ('timestampValue' in v) return v.timestampValue;
  if ('arrayValue' in v) return (v.arrayValue.values || []).map(decodeValue);
  if ('mapValue' in v) return decodeFields(v.mapValue.fields || {});
  if ('referenceValue' in v) return v.referenceValue;
  if ('geoPointValue' in v) return v.geoPointValue;
  if ('bytesValue' in v) return v.bytesValue;
  return null;
}

export function decodeFields(fields) {
  const out = {};
  for (const [k, v] of Object.entries(fields || {})) out[k] = decodeValue(v);
  return out;
}

// ---- 本人のデータ ----

/**
 * users/{uid}/... だけを読み書きする窓口。
 * [auth] は ID トークンを返す関数（期限が来たら取り直す）
 */
export class UserData {
  constructor(uid, getIdToken) {
    this.uid = uid;
    this.getIdToken = getIdToken;
  }

  async headers() {
    const t = await this.getIdToken();
    return { authorization: `Bearer ${t}`, 'content-type': 'application/json' };
  }

  path(col, id) {
    const p = `users/${encodeURIComponent(this.uid)}/${col}`;
    return id == null ? p : `${p}/${encodeURIComponent(id)}`;
  }

  /** コレクションの中身をすべて（id を付けて） */
  async list(col) {
    const out = [];
    let pageToken = '';
    for (let i = 0; i < 50; i++) {
      const q = new URLSearchParams({ pageSize: '300' });
      if (pageToken) q.set('pageToken', pageToken);
      const body = await call(`${DOCS}/${this.path(col)}?${q}`, { headers: await this.headers() });
      for (const d of body.documents || []) {
        const data = decodeFields(d.fields);
        delete data.updatedAt;
        if (!data.id) data.id = decodeURIComponent(d.name.split('/').pop());
        out.push(data);
      }
      pageToken = body.nextPageToken || '';
      if (!pageToken) break;
    }
    return out;
  }

  /** 1 件（無ければ null） */
  async get(col, id) {
    try {
      const d = await call(`${DOCS}/${this.path(col, id)}`, { headers: await this.headers() });
      const data = decodeFields(d.fields);
      delete data.updatedAt;
      return data;
    } catch (e) {
      if (e instanceof FirebaseError && e.status === 404) return null;
      throw e;
    }
  }

  /**
   * まとめて書く（全部成功するか、全部失敗するか）。
   * [writes] は { put: [コレクション, 文書] } か { remove: [コレクション, id] } の並び。
   * put はアプリと同じく文書をまるごと置き換え、updatedAt にサーバーの時刻を入れる
   */
  async commit(writes) {
    if (!writes.length) return;
    const body = {
      writes: writes.map((w) => {
        if (w.put) {
          const [col, doc] = w.put;
          const { updatedAt, ...rest } = doc;
          return {
            update: { name: `${NAME_ROOT}/${this.path(col, doc.id).split('/').map(decodeURIComponent).join('/')}`, fields: encodeFields(rest) },
            updateTransforms: [{ fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME' }],
          };
        }
        const [col, id] = w.remove;
        return { delete: `${NAME_ROOT}/${this.path(col, id).split('/').map(decodeURIComponent).join('/')}` };
      }),
    };
    await call(`${DOCS}:commit`, { method: 'POST', headers: await this.headers(), body: JSON.stringify(body) });
  }
}
