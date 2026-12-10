// claude.ai のカスタムコネクタ用の OAuth（認可サーバー）。
// 流れ: claude.ai → /authorize → このサーバーのログイン画面（Firebase に Google かメールでログイン）
//      → ログインの結果（Firebase の refresh token）を封筒に入れて認可コードにする → claude.ai がトークンに換える。
// トークンの中身は暗号化した「uid と Firebase の refresh token」。サーバーはデータベースを持たない。
// OAuth のエラー文は HTTP ヘッダー（WWW-Authenticate）に入ることがあるので英語にしている。
import crypto from 'node:crypto';
import express from 'express';
import { InvalidGrantError, InvalidTokenError, InvalidClientMetadataError } from '@modelcontextprotocol/sdk/server/auth/errors.js';
import { open, seal } from './seal.js';
import { API_KEY, AUTH_DOMAIN, PROJECT_ID, WEB_APP_ID, idTokenFor, lookupUser } from './firebase.js';

export const ACCESS_TTL = 60 * 60; // 1 時間
export const REFRESH_TTL = 90 * 24 * 60 * 60; // 90 日（使うたびに延びる）
const CODE_TTL = 5 * 60;
const PENDING_TTL = 15 * 60;

/** リダイレクト先として認める場所（既定は claude.ai と claude.com） */
function redirectAllowed(uri, { allowedHosts, allowLocalhost }) {
  let u;
  try {
    u = new URL(uri);
  } catch (_) {
    return false;
  }
  if (allowLocalhost && u.protocol === 'http:' && (u.hostname === 'localhost' || u.hostname === '127.0.0.1')) return true;
  if (u.protocol !== 'https:') return false;
  return allowedHosts.some((h) => u.hostname === h || u.hostname.endsWith('.' + h));
}

/** 使い終わった認可コード（同じコードを 2 回使わせない。再起動で消えても 5 分で期限が切れる） */
const usedCodes = new Map();
function markUsed(code, exp) {
  const now = Date.now() / 1000;
  for (const [k, v] of usedCodes) if (v < now) usedCodes.delete(k);
  const h = crypto.createHash('sha256').update(code).digest('hex');
  if (usedCodes.has(h)) return false;
  usedCodes.set(h, exp);
  return true;
}

export function createProvider(options) {
  const clientsStore = {
    async getClient(clientId) {
      const o = open('client', clientId);
      return o ? { ...o.data, client_id: clientId } : undefined;
    },
    async registerClient(client) {
      const uris = client.redirect_uris || [];
      if (!uris.length || !uris.every((u) => redirectAllowed(String(u), options))) {
        throw new InvalidClientMetadataError('redirect_uri is not allowed (this server only accepts claude.ai)');
      }
      const issuedAt = Math.floor(Date.now() / 1000);
      const info = { ...client, redirect_uris: uris.map(String), client_id_issued_at: issuedAt };
      return { ...info, client_id: seal('client', info) };
    },
  };

  const tokensFor = (clientId, uid, rt, scopes) => {
    const at = seal('access', { c: clientId.slice(0, 32), u: uid, r: rt, s: scopes }, ACCESS_TTL);
    const rft = seal('refresh', { c: clientId.slice(0, 32), u: uid, r: rt, s: scopes }, REFRESH_TTL);
    return { access_token: at, token_type: 'bearer', expires_in: ACCESS_TTL, refresh_token: rft, scope: (scopes || []).join(' ') };
  };

  return {
    clientsStore,

    async authorize(client, params, res) {
      const pending = seal(
        'pending',
        {
          c: client.client_id,
          ru: params.redirectUri,
          cc: params.codeChallenge,
          st: params.state ?? null,
          s: params.scopes || [],
        },
        PENDING_TTL,
      );
      res.set('Cache-Control', 'no-store');
      res.set('Content-Security-Policy', loginCsp());
      res.type('html').send(loginPage({ pending, clientName: client.client_name || 'Claude', allowEmail: options.allowEmailLogin }));
    },

    async challengeForAuthorizationCode(client, code) {
      const o = open('code', code);
      if (!o || o.data.c !== client.client_id) throw new InvalidGrantError('Invalid or expired authorization code');
      return o.data.cc;
    },

    async exchangeAuthorizationCode(client, code, _verifier, redirectUri) {
      const o = open('code', code);
      if (!o || o.data.c !== client.client_id) throw new InvalidGrantError('Invalid or expired authorization code');
      if (redirectUri && redirectUri !== o.data.ru) throw new InvalidGrantError('redirect_uri mismatch');
      if (!markUsed(code, o.exp)) throw new InvalidGrantError('Authorization code already used');
      return tokensFor(client.client_id, o.data.u, o.data.r, o.data.s);
    },

    async exchangeRefreshToken(client, refreshToken) {
      const o = open('refresh', refreshToken);
      if (!o || o.data.c !== client.client_id.slice(0, 32)) throw new InvalidGrantError('Invalid or expired refresh token');
      // Firebase 側のログインがまだ有効か確かめる（パスワード変更・ログインの取り消しで使えなくなる）
      try {
        const t = await idTokenFor(o.data.r);
        if (t.uid !== o.data.u) throw new Error('uid');
      } catch (_) {
        throw new InvalidGrantError('Firebase sign-in is no longer valid; reconnect the connector');
      }
      return tokensFor(client.client_id, o.data.u, o.data.r, o.data.s);
    },

    async verifyAccessToken(token) {
      const o = open('access', token);
      if (!o) throw new InvalidTokenError('Invalid or expired access token');
      return {
        token,
        clientId: o.data.c,
        scopes: o.data.s || [],
        expiresAt: o.exp,
        extra: { uid: o.data.u, firebaseRefreshToken: o.data.r },
      };
    },
  };
}

/**
 * ログイン画面からの「ログインできました」を受けて、認可コードを作り claude.ai へ戻す先を返す。
 * POST /oauth/finish { pending, refreshToken }
 */
export function finishRouter(options) {
  const r = express.Router();
  r.post('/oauth/finish', express.json({ limit: '16kb' }), async (req, res) => {
    res.set('Cache-Control', 'no-store');
    const p = open('pending', req.body?.pending);
    if (!p) return res.status(400).json({ error: 'ログインの受付時間（15分）が過ぎました。claude.ai からもう一度つないでください' });
    const rt = req.body?.refreshToken;
    if (typeof rt !== 'string' || rt.length < 20 || rt.length > 4000) return res.status(400).json({ error: 'ログインの情報が足りません' });
    let user;
    try {
      const t = await idTokenFor(rt);
      user = await lookupUser(t.token);
      if (user.uid !== t.uid) throw new Error('uid');
    } catch (e) {
      console.error('ログインの確認に失敗:', e.message);
      return res.status(401).json({ error: 'ログインを確かめられませんでした。もう一度試してください' });
    }
    if (options.allowedEmails.length) {
      if (!user.emailVerified || !options.allowedEmails.includes(user.email)) {
        return res.status(403).json({ error: 'このアカウントは、このコネクタを使えるアカウントとして登録されていません' });
      }
    }
    const code = seal('code', { c: p.data.c, ru: p.data.ru, cc: p.data.cc, u: user.uid, r: rt, s: p.data.s }, CODE_TTL);
    const back = new URL(p.data.ru);
    back.searchParams.set('code', code);
    if (p.data.st != null) back.searchParams.set('state', p.data.st);
    console.log(`コネクタを接続しました（uid ${user.uid.slice(0, 6)}…）`);
    res.json({ redirect: back.href });
  });
  return r;
}

// ---- ログイン画面 ----

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

const SDK = 'https://www.gstatic.com/firebasejs/11.10.0';

function loginCsp() {
  return [
    "default-src 'none'",
    `script-src 'self' 'unsafe-inline' https://www.gstatic.com https://apis.google.com`,
    "style-src 'unsafe-inline'",
    `connect-src 'self' https://*.googleapis.com https://${AUTH_DOMAIN}`,
    `frame-src https://${AUTH_DOMAIN} https://accounts.google.com https://apis.google.com`,
    "img-src 'self' data:",
    "base-uri 'none'",
    "form-action 'none'",
    "frame-ancestors 'none'",
  ].join('; ');
}

export function loginPage({ pending, clientName, allowEmail }) {
  const config = { apiKey: API_KEY, authDomain: AUTH_DOMAIN, projectId: PROJECT_ID, appId: WEB_APP_ID };
  return `<!doctype html>
<html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>スケジュール確認 ‐ ${esc(clientName)} とつなぐ</title>
<style>
  :root{--brand:#1b2a4a;--fg:#242424;--sub:#616161;--line:#e0e0e0;--bg:#fafafa;--err:#c50f1f}
  *{box-sizing:border-box}body{margin:0;font-family:"Segoe UI","Hiragino Sans","Noto Sans JP",sans-serif;background:var(--bg);color:var(--fg);font-size:14px;line-height:1.6}
  main{max-width:420px;margin:48px auto;padding:24px;background:#fff;border:1px solid var(--line);border-radius:8px}
  h1{font-size:20px;font-weight:600;margin:0 0 8px}p{margin:0 0 12px;color:var(--sub)}
  ul{margin:0 0 16px;padding-left:20px;color:var(--fg)}
  button{width:100%;height:32px;border-radius:4px;border:1px solid var(--line);background:#fff;font:inherit;font-weight:600;cursor:pointer;margin-top:8px}
  button.primary{background:var(--brand);border-color:var(--brand);color:#fff}
  button:disabled{opacity:.5;cursor:default}
  input{width:100%;height:32px;border:1px solid var(--line);border-radius:4px;padding:0 8px;font:inherit;margin-top:8px}
  details{margin-top:16px}summary{cursor:pointer;color:var(--sub)}
  #msg{min-height:20px;margin-top:12px}#msg.err{color:var(--err)}
</style></head><body><main>
<h1>${esc(clientName)} とつなぐ</h1>
<p>スケジュール確認アプリのアカウントでログインすると、${esc(clientName)} があなたの予定とタスクを</p>
<ul><li>読む</li><li>作る・変える・消す</li></ul>
<p>ことができるようになります。見られるのは、ログインしたアカウントのデータだけです。やめるときは claude.ai でコネクタを外します。</p>
<button class="primary" id="google" type="button">Google でログインしてつなぐ</button>
${
  allowEmail
    ? `<details><summary>メールアドレスとパスワードでログイン</summary>
<input id="email" type="email" autocomplete="username" placeholder="メールアドレス">
<input id="pw" type="password" autocomplete="current-password" placeholder="パスワード">
<button id="emailBtn" type="button">ログインしてつなぐ</button></details>`
    : ''
}
<div id="msg" role="status"></div>
</main>
<script type="module">
import { initializeApp } from '${SDK}/firebase-app.js';
import { getAuth, initializeAuth, inMemoryPersistence, browserPopupRedirectResolver, GoogleAuthProvider, signInWithPopup, signInWithEmailAndPassword, signOut } from '${SDK}/firebase-auth.js';
const app = initializeApp(${JSON.stringify(config)});
// この画面ではログインを残さない（ブラウザには保存しない）
const auth = initializeAuth(app, { persistence: inMemoryPersistence, popupRedirectResolver: browserPopupRedirectResolver });
const pending = ${JSON.stringify(pending)};
const msg = document.getElementById('msg');
const say = (t, err) => { msg.textContent = t; msg.className = err ? 'err' : ''; };
const buttons = () => document.querySelectorAll('button');
async function finish(cred) {
  say('つないでいます…');
  const res = await fetch('/oauth/finish', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ pending, refreshToken: cred.user.refreshToken }) });
  const body = await res.json().catch(() => ({}));
  await signOut(auth).catch(() => {});
  if (!res.ok || !body.redirect) throw new Error(body.error || 'つなげませんでした');
  say('つながりました。claude.ai に戻ります…');
  location.replace(body.redirect);
}
async function attempt(fn) {
  buttons().forEach((b) => (b.disabled = true));
  try { await finish(await fn()); }
  catch (e) {
    const code = e && e.code ? e.code : '';
    say(code === 'auth/unauthorized-domain'
      ? 'このサーバーのドメインが Firebase の「承認済みドメイン」に入っていません（設定の手順を確認してください）'
      : code === 'auth/popup-closed-by-user' ? 'ログインの画面が閉じられました'
      : code === 'auth/invalid-credential' || code === 'auth/wrong-password' ? 'メールアドレスかパスワードが違います'
      : (e && e.message) || 'ログインできませんでした', true);
    buttons().forEach((b) => (b.disabled = false));
  }
}
document.getElementById('google').onclick = () => attempt(() => signInWithPopup(auth, new GoogleAuthProvider()));
const eb = document.getElementById('emailBtn');
if (eb) eb.onclick = () => attempt(() => signInWithEmailAndPassword(auth, document.getElementById('email').value.trim(), document.getElementById('pw').value));
</script></body></html>`;
}
