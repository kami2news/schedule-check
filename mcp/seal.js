// 小さな「封筒」: 中身を AES-256-GCM で暗号化して文字列にする（サーバーの秘密鍵 TOKEN_SECRET でだけ開ける）。
// コネクタのトークン・認可コード・クライアント登録をすべてこの形で持つので、サーバーはデータベースを持たない。
import crypto from 'node:crypto';

let key = null;

/** 秘密鍵を決める（環境変数 TOKEN_SECRET。32 文字以上のランダムな文字列） */
export function setSecret(secret) {
  if (typeof secret !== 'string' || secret.length < 32) {
    throw new Error('TOKEN_SECRET は 32 文字以上のランダムな文字列にしてください');
  }
  key = crypto.createHash('sha256').update('schedule-check-mcp:' + secret).digest();
}

/** [kind] は用途（code / access / refresh / client / pending）。用途が違う封筒は開けない */
export function seal(kind, data, ttlSec) {
  if (!key) throw new Error('TOKEN_SECRET が設定されていません');
  const body = { k: kind, d: data };
  if (ttlSec) body.x = Math.floor(Date.now() / 1000) + ttlSec;
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv('aes-256-gcm', key, iv);
  c.setAAD(Buffer.from(kind));
  const enc = Buffer.concat([c.update(JSON.stringify(body), 'utf8'), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), enc]).toString('base64url');
}

/** 開けなければ（偽物・期限切れ・用途違い）null */
export function open(kind, token) {
  if (!key || typeof token !== 'string' || token.length < 40) return null;
  try {
    const buf = Buffer.from(token, 'base64url');
    const d = crypto.createDecipheriv('aes-256-gcm', key, buf.subarray(0, 12));
    d.setAAD(Buffer.from(kind));
    d.setAuthTag(buf.subarray(12, 28));
    const body = JSON.parse(Buffer.concat([d.update(buf.subarray(28)), d.final()]).toString('utf8'));
    if (body.k !== kind) return null;
    if (body.x && body.x < Date.now() / 1000) return null;
    return { data: body.d, exp: body.x };
  } catch (_) {
    return null;
  }
}
