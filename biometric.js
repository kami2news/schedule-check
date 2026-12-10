// アプリ（Dart）から呼ぶ、指紋・顔での解除（パスキー + PRF 拡張）。window.scheduleBio に置く。
// PRF: パスキーから毎回同じ秘密の値を出してもらう仕組み。その値を鍵にして、予定の鍵を包む。
// 指紋・顔のデータそのものは端末の外に出ない（ブラウザもアプリも受け取らない）。
(function () {
  'use strict';

  const toB64 = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf)));
  const fromB64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

  function prfOf(cred) {
    const ext = cred.getClientExtensionResults ? cred.getClientExtensionResults() : {};
    const prf = ext && ext.prf;
    return {
      enabled: !!(prf && (prf.enabled || prf.results)),
      secret: prf && prf.results && prf.results.first ? toB64(prf.results.first) : null,
    };
  }

  window.scheduleBio = {
    // この端末に指紋・顔の認証があるか
    available: async () => {
      try {
        return !!(window.PublicKeyCredential &&
          await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable());
      } catch (_) {
        return false;
      }
    },

    // パスキーを作る。{id, enabled, secret}（secret は作るときに返さない端末では null）
    register: async (saltB64) => {
      const cred = await navigator.credentials.create({
        publicKey: {
          rp: { name: 'スケジュール確認' },
          user: {
            id: crypto.getRandomValues(new Uint8Array(16)),
            name: 'この端末のロック',
            displayName: 'スケジュール確認（この端末のロック）',
          },
          challenge: crypto.getRandomValues(new Uint8Array(32)),
          pubKeyCredParams: [{ type: 'public-key', alg: -7 }, { type: 'public-key', alg: -257 }],
          authenticatorSelection: {
            authenticatorAttachment: 'platform',
            userVerification: 'required',
            residentKey: 'preferred',
          },
          timeout: 60000,
          extensions: { prf: { eval: { first: fromB64(saltB64) } } },
        },
      });
      const p = prfOf(cred);
      return JSON.stringify({ id: toB64(cred.rawId), enabled: p.enabled, secret: p.secret });
    },

    // 指紋・顔で認証して、秘密の値を返す（対応していなければ ''）
    secret: async (idB64, saltB64) => {
      const cred = await navigator.credentials.get({
        publicKey: {
          challenge: crypto.getRandomValues(new Uint8Array(32)),
          allowCredentials: [{ type: 'public-key', id: fromB64(idB64) }],
          userVerification: 'required',
          timeout: 60000,
          extensions: { prf: { eval: { first: fromB64(saltB64) } } },
        },
      });
      return prfOf(cred).secret || '';
    },
  };
})();
