// スケジュール確認アプリの MCP サーバー（claude.ai のカスタムコネクタ用。Railway で動かす）
//
// しくみ:
//   - claude.ai がこのサーバーの /mcp につなぐと、まず OAuth でログインを求める
//   - ログイン画面で本人が Firebase（Google かメール）にログインすると、その人のログインのままで
//     Firestore の users/{uid}/events・tasks・calendars・settings を読み書きする（Firestore の REST API）
//   - 管理者の鍵（サービスアカウント）は持たないので、Firestore のルールで本人のデータにしか届かない
//   - データベースは持たない。トークンは TOKEN_SECRET で暗号化した封筒（seal.js）
//
// 環境変数:
//   TOKEN_SECRET          トークンを暗号化する秘密の文字列（32 文字以上。変えると全員の接続が切れる）
//   ALLOWED_EMAILS        使えるアカウントのメールアドレス（カンマ区切り。省略すると、アプリのアカウントなら誰でも自分のデータだけ使える）
//   PUBLIC_URL            このサーバーの URL（Railway の Generate Domain なら自動で分かる）
//   ALLOWED_REDIRECT_HOSTS  OAuth の戻り先として認めるホスト（既定 claude.ai,claude.com）
//   EMAIL_LOGIN           0 にするとログイン画面からメール＋パスワードのログインを外す
//   PORT                  Railway が自動で設定

import express from 'express';
import { mcpAuthRouter, getOAuthProtectedResourceMetadataUrl } from '@modelcontextprotocol/sdk/server/auth/router.js';
import { requireBearerAuth } from '@modelcontextprotocol/sdk/server/auth/middleware/bearerAuth.js';
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import { setSecret } from './seal.js';
import { createProvider, finishRouter } from './auth.js';
import { UserData, idTokenFor } from './firebase.js';
import { buildServer } from './tools.js';

export function createApp(env = process.env) {
  setSecret((env.TOKEN_SECRET || '').trim());
  const port = Number(env.PORT) || 8080;
  const base = (
    env.PUBLIC_URL ||
    (env.RAILWAY_PUBLIC_DOMAIN ? `https://${env.RAILWAY_PUBLIC_DOMAIN}` : `http://localhost:${port}`)
  ).replace(/\/$/, '');
  const baseUrl = new URL(base);
  const mcpUrl = new URL('/mcp', baseUrl);
  const options = {
    allowedHosts: (env.ALLOWED_REDIRECT_HOSTS || 'claude.ai,claude.com').split(',').map((s) => s.trim()).filter(Boolean),
    allowLocalhost: env.ALLOW_LOCALHOST_REDIRECT === '1',
    allowedEmails: (env.ALLOWED_EMAILS || '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
    allowEmailLogin: env.EMAIL_LOGIN !== '0',
  };
  const provider = createProvider(options);

  const app = express();
  app.set('trust proxy', 1);
  app.disable('x-powered-by');

  app.get('/', (_req, res) =>
    res.json({ ok: true, name: 'schedule-check MCP', mcp: mcpUrl.href, restrictedToEmails: options.allowedEmails.length > 0 }),
  );

  app.use(
    mcpAuthRouter({
      provider,
      issuerUrl: baseUrl,
      baseUrl,
      resourceServerUrl: mcpUrl,
      resourceName: 'スケジュール確認',
      scopesSupported: ['schedule'],
      clientRegistrationOptions: { clientIdGeneration: false, clientSecretExpirySeconds: 0 },
    }),
  );
  app.use(finishRouter(options));

  const bearer = requireBearerAuth({ verifier: provider, resourceMetadataUrl: getOAuthProtectedResourceMetadataUrl(mcpUrl) });

  app.post('/mcp', bearer, express.json({ limit: '1mb' }), async (req, res) => {
    const { uid, firebaseRefreshToken } = req.auth.extra;
    const data = new UserData(uid, async () => {
      const t = await idTokenFor(firebaseRefreshToken);
      if (t.uid !== uid) throw new Error('ログインの持ち主が一致しません');
      return t.token;
    });
    const server = buildServer(data);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
    res.on('close', () => {
      transport.close();
      server.close();
    });
    try {
      await server.connect(transport);
      await transport.handleRequest(req, res, req.body);
    } catch (e) {
      console.error('MCP のエラー:', e);
      if (!res.headersSent) res.status(500).json({ jsonrpc: '2.0', error: { code: -32603, message: 'サーバーのエラー' }, id: null });
    }
  });
  const notAllowed = (_req, res) =>
    res.status(405).set('Allow', 'POST').json({ jsonrpc: '2.0', error: { code: -32000, message: 'Method not allowed.' }, id: null });
  app.get('/mcp', notAllowed);
  app.delete('/mcp', notAllowed);

  return { app, port, base, mcpUrl, options };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const { app, port, mcpUrl, options } = createApp();
  app.listen(port, () => {
    console.log(`MCP サーバーを起動しました（コネクタの URL: ${mcpUrl.href}）`);
    if (!options.allowedEmails.length) console.log('ALLOWED_EMAILS が未設定です（アプリのアカウントなら誰でも、自分のデータだけ使えます）');
  });
}
