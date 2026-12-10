// テスト用の小さな偽 Firebase（securetoken・accounts:lookup・Firestore REST の必要な部分だけ）。
// 本物と同じく、ID トークンの持ち主の users/{uid}/... 以外は 403 にする
import { decodeFields, encodeFields } from '../firebase.js';

export function installFakeFirebase({ users }) {
  const db = new Map(); // path -> fields
  const realFetch = globalThis.fetch;
  const calls = [];
  const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
  const uidOfToken = (h) => /^Bearer id:(.+)$/.exec(h || '')?.[1];

  globalThis.fetch = async (url, init = {}) => {
    const u = new URL(String(url));
    if (!u.hostname.endsWith('googleapis.com')) return realFetch(url, init);
    calls.push(`${init.method || 'GET'} ${u.pathname}`);
    const headers = Object.fromEntries(Object.entries(init.headers || {}).map(([k, v]) => [k.toLowerCase(), v]));
    if (u.hostname === 'securetoken.googleapis.com') {
      const rt = new URLSearchParams(String(init.body)).get('refresh_token');
      const user = Object.values(users).find((x) => x.refreshToken === rt);
      if (!user) return json(400, { error: { message: 'INVALID_REFRESH_TOKEN' } });
      return json(200, { id_token: `id:${user.uid}`, user_id: user.uid, expires_in: '3600', refresh_token: rt });
    }
    if (u.pathname.endsWith('accounts:lookup')) {
      const uid = /^id:(.+)$/.exec(JSON.parse(init.body).idToken)?.[1];
      const user = Object.values(users).find((x) => x.uid === uid);
      if (!user) return json(400, { error: { message: 'INVALID_ID_TOKEN' } });
      return json(200, { users: [{ localId: uid, email: user.email, emailVerified: true }] });
    }
    // Firestore
    const uid = uidOfToken(headers.authorization);
    if (!uid) return json(401, { error: { message: 'unauthenticated' } });
    const root = '/v1/projects/schedule-list-7f9d8/databases/(default)/documents';
    const p = decodeURIComponent(u.pathname);
    if (p === `${root}:commit`) {
      const body = JSON.parse(init.body);
      const paths = body.writes.map((w) => (w.update ? w.update.name : w.delete).split('/documents/')[1]);
      if (paths.some((x) => !x.startsWith(`users/${uid}/`))) return json(403, { error: { message: 'PERMISSION_DENIED' } });
      body.writes.forEach((w, i) => {
        if (w.update) {
          const fields = { ...w.update.fields };
          for (const t of w.updateTransforms || []) fields[t.fieldPath] = { timestampValue: new Date().toISOString() };
          db.set(paths[i], fields);
        } else db.delete(paths[i]);
      });
      return json(200, { writeResults: [] });
    }
    const rel = p.slice(root.length + 1);
    if (!rel.startsWith(`users/${uid}/`)) return json(403, { error: { message: 'PERMISSION_DENIED' } });
    const parts = rel.split('/');
    if (parts.length % 2 === 1) {
      const documents = [...db.entries()]
        .filter(([k]) => k.startsWith(rel + '/') && k.split('/').length === parts.length + 1)
        .map(([k, fields]) => ({ name: `projects/x/databases/(default)/documents/${k}`, fields }));
      return json(200, documents.length ? { documents } : {});
    }
    if (!db.has(rel)) return json(404, { error: { message: 'NOT_FOUND' } });
    return json(200, { name: rel, fields: db.get(rel) });
  };

  return {
    calls,
    put: (path, obj) => db.set(path, encodeFields(obj)),
    get: (path) => (db.has(path) ? decodeFields(db.get(path)) : null),
    keys: () => [...db.keys()],
    raw: (path) => db.get(path),
    restore: () => (globalThis.fetch = realFetch),
  };
}
