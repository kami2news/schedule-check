// 予定・タスクから「いつ・何を」通知するかを、サーバー側で組み立てる。
// アプリ（lib/models.dart の Recurrence・Event.occursOn、lib/reminders.dart）と同じ計算をする。
// 同じ結果になることは、共通のテストデータ（test/fixtures/push_parity.json）で両方から確かめている。
//
// 日付は「暦の日」を 1970-01-01 からの日数（整数）で持ち、時刻はタイムゾーン（IANA 名）で UTC に直す。

export const WEEKDAYS = ['月', '火', '水', '木', '金', '土', '日'];
const DAY = 86400000;

// ---- 暦の日 ----

/** '2026-12-01T00:00:00.000' などの先頭 10 文字 → 日数 */
export function dayOf(s) {
  if (typeof s !== 'string' || s.length < 10) return null;
  const [y, m, d] = s.slice(0, 10).split('-').map(Number);
  if (!y || !m || !d) return null;
  return Date.UTC(y, m - 1, d) / DAY;
}

export const isoDay = (n) => new Date(n * DAY).toISOString().slice(0, 10);

function ymd(n) {
  const t = new Date(n * DAY);
  return { y: t.getUTCFullYear(), m: t.getUTCMonth() + 1, d: t.getUTCDate() };
}

/** 曜日（1=月〜7=日。Dart の DateTime.weekday と同じ） */
export const weekday = (n) => ((((n + 3) % 7) + 7) % 7) + 1;

export const fmtMin = (m) => `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}`;

/** 「12/1（火）」 */
export function fmtDate(n) {
  const { m, d } = ymd(n);
  return `${m}/${d}（${WEEKDAYS[weekday(n) - 1]}）`;
}

function startOfWeek(n, sunday) {
  const wd = weekday(n);
  return n - (sunday ? wd % 7 : wd - 1);
}

// ---- タイムゾーン ----

const formats = new Map();

/** 使えるタイムゾーン名か（使えなければ日本時間） */
export function safeZone(tz) {
  try {
    if (typeof tz === 'string' && tz) {
      new Intl.DateTimeFormat('en-US', { timeZone: tz });
      return tz;
    }
  } catch (_) {}
  return 'Asia/Tokyo';
}

function partsOf(ms, tz) {
  let f = formats.get(tz);
  if (!f) {
    f = new Intl.DateTimeFormat('en-US', {
      timeZone: tz,
      hourCycle: 'h23',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
    formats.set(tz, f);
  }
  const o = {};
  for (const p of f.formatToParts(new Date(ms))) o[p.type] = p.value;
  return o;
}

function offsetOf(ms, tz) {
  const o = partsOf(ms, tz);
  const asUtc = Date.UTC(+o.year, +o.month - 1, +o.day, +o.hour % 24, +o.minute, +o.second);
  return asUtc - Math.floor(ms / 1000) * 1000;
}

/** その土地の [day] の [min] 分（0:00 からの分）→ UTC のミリ秒 */
export function wallToMs(day, min, tz) {
  const guess = day * DAY + min * 60000;
  const off = offsetOf(guess, tz);
  let t = guess - off;
  const off2 = offsetOf(t, tz);
  if (off2 !== off) t = guess - off2; // 夏時間の切り替わり
  return t;
}

/** UTC のミリ秒 → その土地での暦の日 */
export function localDay(ms, tz) {
  const o = partsOf(ms, tz);
  return Date.UTC(+o.year, +o.month - 1, +o.day) / DAY;
}

// ---- 繰り返し（lib/models.dart の Recurrence） ----

/** 予定の繰り返しの決まり。繰り返さなければ null */
export function recurrenceOf(e) {
  const r = e.repeat;
  if (r && typeof r === 'object') {
    return {
      freq: ['daily', 'weekly', 'monthly'].includes(r.freq) ? r.freq : 'weekly',
      interval: Number.isFinite(r.interval) && r.interval >= 1 ? Math.floor(r.interval) : 1,
      weekdays: Array.isArray(r.weekdays) ? r.weekdays.map(Number) : [],
      monthlyBy: r.monthlyBy === 'weekday' ? 'weekday' : 'date',
    };
  }
  // 以前のデータ: weekly: true だけ
  return e.weekly === true ? { freq: 'weekly', interval: 1, weekdays: [], monthlyBy: 'date' } : null;
}

const nth = (n) => Math.floor((ymd(n).d - 1) / 7) + 1;
const isLastWeekdayOfMonth = (n) => ymd(n + 7).m !== ymd(n).m;

/** [first]（初回）から見て、[x] が繰り返しに当たるか */
export function matches(r, first, x, sunday = true) {
  if (x < first) return false;
  const n = r.interval < 1 ? 1 : r.interval;
  switch (r.freq) {
    case 'daily':
      if (r.weekdays.length && !r.weekdays.includes(weekday(x))) return false;
      return (x - first) % n === 0;
    case 'weekly': {
      const days = r.weekdays.length ? r.weekdays : [weekday(first)];
      if (!days.includes(weekday(x))) return false;
      const weeks = Math.trunc((startOfWeek(x, sunday) - startOfWeek(first, sunday)) / 7);
      return weeks % n === 0;
    }
    case 'monthly': {
      const f = ymd(first);
      const t = ymd(x);
      const months = (t.y - f.y) * 12 + t.m - f.m;
      if (months % n !== 0) return false;
      if (r.monthlyBy === 'date') return t.d === f.d;
      if (weekday(x) !== weekday(first)) return false;
      const k = nth(first);
      if (k >= 5) return isLastWeekdayOfMonth(x); // 第5週は「最終○曜日」
      return nth(x) === k;
    }
    default:
      return false;
  }
}

/** 予定が [d] の日にあるか（lib/models.dart の Event.occursOn） */
export function occursOn(e, d, sunday = true) {
  const first = dayOf(e.date);
  if (first == null) return false;
  const r = recurrenceOf(e);
  if (!r) return d === first;
  if (!matches(r, first, d, sunday)) return false;
  const until = e.repeatUntil ? dayOf(e.repeatUntil) : null;
  if (until != null && d > until) return false;
  if (Array.isArray(e.exdates) && e.exdates.some((x) => dayOf(x) === d)) return false;
  return true;
}

/** 「9:00〜10:30」「終日」など（lib/models.dart の Event.timeLabel） */
export function timeLabel(e) {
  const endOffset = e.endOffset || 0;
  if (e.startMin == null) return endOffset > 0 ? `終日（${endOffset + 1}日間）` : '終日';
  if (e.endMin == null) return fmtMin(e.startMin);
  const next = endOffset === 0 ? '' : endOffset === 1 ? '翌' : `${endOffset}日後 `;
  return `${fmtMin(e.startMin)}〜${next}${fmtMin(e.endMin)}`;
}

function relDay(d, today) {
  if (d === today) return `今日 ${fmtDate(d)}`;
  if (d === today + 1) return `明日 ${fmtDate(d)}`;
  return fmtDate(d);
}

// ---- 通知（lib/reminders.dart の remindersBetween） ----

/** すべての通知（1 つ目 reminder + 2 つ目以降 moreReminders。重なりは除く。1 つ目が無ければ空） */
export function remindersOf(x) {
  if (!x || typeof x.reminder !== 'number') return [];
  const out = [x.reminder];
  for (const m of Array.isArray(x.moreReminders) ? x.moreReminders : []) {
    if (typeof m === 'number' && !out.includes(m)) out.push(m);
  }
  return out;
}

/**
 * (from, to] に鳴らす通知を時刻順に返す。
 * 各要素: { k: 識別子, at: UTC ミリ秒, t: タイトル, b: 本文, task?: タスクの id }
 */
export function remindersBetween(events, tasks, from, to, { tz = 'Asia/Tokyo', sunday = true } = {}) {
  const out = [];
  const inRange = (t) => t > from && t <= to;

  for (const e of events || []) {
    if (!e || !e.id) continue;
    // 1 件に何回も知らせる: 2 つ目以降は識別子の後ろに「~分」を付ける（1 つ目は以前と同じ）
    remindersOf(e).forEach((r, ri) => {
    const suffix = ri === 0 ? '' : `~${r}`;
    let day = localDay(from + r * 60000, tz) - 1;
    const last = localDay(to + r * 60000, tz);
    for (let i = 0; day <= last && i < 400; i++, day++) {
      if (!occursOn(e, day, sunday)) continue;
      const at = wallToMs(day, e.startMin ?? 0, tz) - r * 60000;
      if (!inRange(at)) continue;
      const parts = [`${relDay(day, localDay(at, tz))} ${timeLabel(e)}`];
      if (e.place) parts.push(e.place);
      out.push({ k: `e:${e.id}@${isoDay(day)}${suffix}`, at, t: e.title || '', b: parts.join('・') });
    }
    });
  }

  for (const t of tasks || []) {
    if (!t || t.done || !t.due || !t.id) continue;
    const d = dayOf(t.due);
    if (d == null) continue;
    remindersOf(t).forEach((r, ri) => {
    const suffix = ri === 0 ? '' : `~${r}`;
    const at = wallToMs(d, t.dueMin ?? 0, tz) - r * 60000;
    if (!inRange(at)) return;
    const when = relDay(d, localDay(at, tz));
    out.push({
      k: `t:${t.id}@${isoDay(d)}-${t.dueMin ?? 'null'}${suffix}`,
      at,
      t: t.title || '',
      b: `期限 ${when}${t.dueMin == null ? '' : ` ${fmtMin(t.dueMin)}`}`,
      task: t.id,
    });
    });
  }

  out.sort((a, b) => a.at - b.at || (a.k < b.k ? -1 : a.k > b.k ? 1 : 0));
  return out;
}

// ---- 朝のまとめ ----

/**
 * [day] の予定と締め切りのまとめ。何もなければ null。
 * 予定は日をまたぐものも含め、終日 → 時刻順。締め切りは完了していないものだけ
 */
export function digestFor(events, tasks, day, { sunday = true, maxLines = 6 } = {}) {
  const evs = [];
  for (const e of events || []) {
    if (!e || !e.id) continue;
    const span = e.endOffset || 0;
    for (let k = 0; k <= span; k++) {
      if (!occursOn(e, day - k, sunday)) continue;
      evs.push({ e, cont: k > 0 });
      break;
    }
  }
  evs.sort((a, b) => {
    const sa = a.cont || a.e.startMin == null ? -1 : a.e.startMin;
    const sb = b.cont || b.e.startMin == null ? -1 : b.e.startMin;
    return sa - sb || String(a.e.title).localeCompare(String(b.e.title));
  });
  const dues = (tasks || [])
    .filter((t) => t && !t.done && t.due && dayOf(t.due) === day)
    .sort((a, b) => (a.dueMin ?? 1440) - (b.dueMin ?? 1440));

  const lines = [
    ...evs.map(({ e, cont }) => `${cont ? '（続き）' : timeLabel(e)} ${e.title || ''}`),
    ...dues.map((t) => `締め切り ${t.dueMin == null ? '' : `${fmtMin(t.dueMin)} `}${t.title || ''}`),
  ];
  if (!lines.length) return null;
  const shown = lines.slice(0, maxLines);
  if (lines.length > maxLines) shown.push(`ほか ${lines.length - maxLines} 件`);
  const head = [evs.length ? `予定 ${evs.length}件` : '', dues.length ? `締め切り ${dues.length}件` : '']
    .filter(Boolean)
    .join('・');
  return { t: `今日の予定 ${fmtDate(day)}（${head}）`, b: shown.join('\n') };
}

/**
 * 朝のまとめを (from, now] に送るなら、その通知。設定 digest: { on: true, min: 420 }
 */
export function digestDue(settings, events, tasks, from, now, { tz = 'Asia/Tokyo', sunday = true } = {}) {
  const g = settings && settings.digest;
  if (!g || g.on !== true || typeof g.min !== 'number') return null;
  // 今日と昨日のどちらの朝が範囲に入るか（日付の変わり目をまたいだときのため）
  for (const day of [localDay(now, tz), localDay(now, tz) - 1]) {
    const at = wallToMs(day, g.min, tz);
    if (!(at > from && at <= now)) continue;
    const d = digestFor(events, tasks, day, { sunday });
    if (!d) return null;
    return { k: `d:${isoDay(day)}`, at, t: d.t, b: d.b, digest: true };
  }
  return null;
}
