// 予定・タスクの操作（アプリの lib/store.dart・lib/models.dart と同じ決まりで、保存する形を作る）。
// ここはネットワークを使わない。結果は UserData.commit に渡す「書き込みの一覧」で返す。
import { WEEKDAYS, dayOf, fmtDate, fmtMin, isoDay, occursOn, recurrenceOf, timeLabel, weekday } from './schedule.js';

export class InputError extends Error {}

const DAY_MIN = 24 * 60;

// ---- 形をそろえる ----

/** 'YYYY-MM-DD' → 日数 */
export function parseDay(s, what = '日付') {
  if (typeof s !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    throw new InputError(`${what}は YYYY-MM-DD の形で指定してください（例: 2026-12-24）`);
  }
  const n = dayOf(s);
  if (n == null || isoDay(n) !== s) throw new InputError(`${what}「${s}」は存在しない日付です`);
  return n;
}

/** 日数 → アプリが保存する形「2026-12-24T00:00:00.000」 */
export const dayIso = (n) => `${isoDay(n)}T00:00:00.000`;

/** 'H:MM' → 0:00 からの分（24:00 まで） */
export function parseTime(s, what = '時刻') {
  const m = typeof s === 'string' ? /^(\d{1,2}):(\d{2})$/.exec(s.trim()) : null;
  if (!m) throw new InputError(`${what}は H:MM の形で指定してください（例: 9:00、18:30）`);
  const v = Number(m[1]) * 60 + Number(m[2]);
  if (Number(m[2]) > 59 || v > DAY_MIN) throw new InputError(`${what}「${s}」は使えません`);
  return v;
}

const WEEKDAY_NAMES = { 月: 1, 火: 2, 水: 3, 木: 4, 金: 5, 土: 6, 日: 7, mon: 1, tue: 2, wed: 3, thu: 4, fri: 5, sat: 6, sun: 7 };

function parseWeekday(x) {
  if (typeof x === 'number' && x >= 1 && x <= 7) return Math.floor(x);
  const k = String(x).trim().toLowerCase().replace(/曜日?$/, '').slice(0, 3);
  const v = WEEKDAY_NAMES[k] ?? WEEKDAY_NAMES[k.slice(0, 1)];
  if (!v) throw new InputError(`曜日「${x}」が分かりません（1=月〜7=日、または「月」「火」…）`);
  return v;
}

/** 繰り返しの指定 → アプリの repeat の形 */
export function normalizeRepeat(r) {
  const freq = r.freq ?? 'weekly';
  if (!['daily', 'weekly', 'monthly'].includes(freq)) {
    throw new InputError('繰り返しの freq は daily / weekly / monthly のどれかです');
  }
  const interval = r.interval == null ? 1 : Math.floor(Number(r.interval));
  if (!(interval >= 1 && interval <= 52)) throw new InputError('繰り返しの interval は 1 以上の整数です');
  const weekdays = [...new Set((r.weekdays || []).map(parseWeekday))].sort((a, b) => a - b);
  const out = { freq, interval };
  if (weekdays.length) out.weekdays = weekdays;
  if (freq === 'monthly') out.monthlyBy = r.monthlyBy === 'weekday' ? 'weekday' : 'date';
  return out;
}

/** 通知の一覧 → reminder（1 つ目）と moreReminders（2 つ目以降） */
function setReminders(x, list) {
  const u = [];
  for (const v of list || []) {
    const n = Math.round(Number(v));
    if (!Number.isFinite(n)) throw new InputError('通知は「何分前か」の数で指定してください');
    if (!u.includes(n)) u.push(n);
  }
  delete x.reminder;
  delete x.moreReminders;
  if (u.length) x.reminder = u[0];
  if (u.length > 1) x.moreReminders = u.slice(1);
}

export function remindersOfItem(x) {
  if (typeof x.reminder !== 'number') return [];
  return [x.reminder, ...(x.moreReminders || []).filter((m) => m !== x.reminder)];
}

/**
 * 締め切りのそろえ方（lib/models.dart の normalizeDeadline）:
 * 0:00 締め切りは前日の終日、23:59・24:00 はその日の終日、それ以外の時刻はそのまま
 */
export function normalizeDeadline(day, min) {
  if (min == null) return [day, null];
  if (min <= 0) return [day - 1, null];
  if (min >= 23 * 60 + 59) return [day, null];
  return [day, min];
}

// ---- 新しい id（アプリの newId と同じく「マイクロ秒-連番」） ----

let seq = 0;
export function newId() {
  return `${Date.now() * 1000 + Math.floor(Math.random() * 1000)}-${seq++}`;
}

// ---- カレンダー ----

export function resolveCalendar(calendars, input) {
  if (input == null || input === '') return null;
  const s = String(input).trim();
  const hit =
    calendars.find((c) => c.id === s) ||
    calendars.find((c) => c.name === s) ||
    calendars.find((c) => (c.name || '').toLowerCase() === s.toLowerCase());
  if (hit) return hit.id;
  // まだカレンダーが同期されていないアカウントでも、既定の 3 つは使える
  const defaults = { other: '予定', shift: 'シフト', lecture: '授業' };
  for (const [id, name] of Object.entries(defaults)) if (s === id || s === name) return id;
  const names = calendars.map((c) => c.name).join('・') || '予定・シフト・授業';
  throw new InputError(`カレンダー「${s}」が見つかりません（あるもの: ${names}）`);
}

export function calendarName(calendars, id) {
  return calendars.find((c) => c.id === id)?.name ?? { other: '予定', shift: 'シフト', lecture: '授業' }[id] ?? id;
}

// ---- 予定の中身を変える ----

const SHOW_AS = ['free', 'tentative', 'busy', 'workingElsewhere', 'away'];

/**
 * 予定 [e]（保存する形）に、指定された項目だけを当てはめる。
 * [opts.defaults] は通知の既定（新しく作るときだけ。{ timed, allDay }）
 */
export function applyEventFields(e, f, { calendars = [], defaults = null, allowRepeat = true } = {}) {
  if (f.title !== undefined) {
    const t = String(f.title).trim();
    if (!t) throw new InputError('タイトルが空です');
    e.title = t;
  }
  if (f.calendar !== undefined) e.calendar = resolveCalendar(calendars, f.calendar) ?? 'other';
  if (f.date !== undefined) e.date = dayIso(parseDay(f.date));
  for (const k of ['place', 'note', 'url']) if (f[k] !== undefined) e[k] = String(f[k] ?? '');
  if (f.showAs !== undefined) {
    if (!SHOW_AS.includes(f.showAs)) throw new InputError(`showAs は ${SHOW_AS.join(' / ')} のどれかです`);
    e.showAs = f.showAs;
  }

  // 時刻
  const timeTouched = f.allDay !== undefined || f.start !== undefined || f.end !== undefined || f.endDate !== undefined;
  if (f.allDay === true) {
    e.startMin = null;
    e.endMin = null;
  }
  if (f.start !== undefined && f.allDay !== true) {
    if (f.start === null) {
      e.startMin = null;
      e.endMin = null;
    } else {
      const s = parseTime(f.start, '開始時刻');
      if (s >= DAY_MIN) throw new InputError('開始時刻は 23:59 までです');
      e.startMin = s;
    }
  }
  if (f.end !== undefined && f.allDay !== true) {
    if (f.end === null) e.endMin = null;
    else {
      if (e.startMin == null) throw new InputError('終了時刻を入れるときは開始時刻も入れてください');
      e.endMin = parseTime(f.end, '終了時刻') % DAY_MIN;
    }
  }
  if (timeTouched) {
    const start = dayOf(e.date);
    if (f.endDate != null) {
      const end = parseDay(f.endDate, '終了日');
      if (end < start) throw new InputError('終了日が開始日より前です');
      e.endOffset = end - start;
    } else if (e.startMin != null && e.endMin != null) {
      // 同じ日で開始以前の時刻に終わるなら翌日（夜勤など）。24:00 終わりも翌日の 0:00
      const endRaw = f.end != null ? parseTime(f.end, '終了時刻') : e.endMin;
      e.endOffset = endRaw === DAY_MIN || endRaw <= e.startMin ? 1 : 0;
    } else {
      e.endOffset = 0;
    }
    if (e.startMin != null && e.endMin != null && e.endOffset === 0 && e.endMin <= e.startMin) {
      throw new InputError('終了時刻が開始時刻より前です');
    }
  }
  if (!e.endOffset) delete e.endOffset;

  // 繰り返し
  if (allowRepeat && f.repeat !== undefined) {
    if (f.repeat === null) {
      delete e.repeat;
      e.weekly = false;
      e.repeatUntil = null;
      delete e.exdates;
    } else {
      e.repeat = normalizeRepeat(f.repeat);
      e.weekly = true;
    }
  }
  if (allowRepeat && f.repeatUntil !== undefined) {
    if (f.repeatUntil === null) e.repeatUntil = null;
    else {
      if (!e.repeat) throw new InputError('repeatUntil は繰り返しの予定にだけ指定できます');
      const u = parseDay(f.repeatUntil, '繰り返しの終わり');
      if (u < dayOf(e.date)) throw new InputError('繰り返しの終わりが初回より前です');
      e.repeatUntil = dayIso(u);
    }
  }

  // 通知
  if (f.reminders !== undefined) setReminders(e, f.reminders ?? []);
  else if (defaults) {
    const d = e.startMin == null ? defaults.allDay : defaults.timed;
    if (typeof d === 'number') setReminders(e, [d]);
  }
  return e;
}

/** アプリの Event.toJson と同じ項目をそろえる */
export function tidyEvent(e) {
  const out = {
    id: e.id,
    title: e.title,
    calendar: e.calendar ?? 'other',
    showAs: e.showAs ?? 'busy',
    date: e.date,
    startMin: e.startMin ?? null,
    endMin: e.startMin == null ? null : (e.endMin ?? null),
    weekly: !!e.repeat || e.weekly === true,
    repeatUntil: e.repeatUntil ?? null,
    place: e.place ?? '',
    note: e.note ?? '',
    url: e.url ?? '',
  };
  // アプリが知っている項目はそのまま残す（授業ごとの ToDo のひな形など）
  for (const [k, v] of Object.entries(e)) if (!(k in out)) out[k] = v;
  if (!out.weekly) delete out.repeat;
  if (Array.isArray(out.exdates)) {
    out.exdates = [...new Set(out.exdates.map((x) => dayIso(dayOf(x))))].sort();
    if (!out.exdates.length) delete out.exdates;
  }
  if (typeof out.reminder !== 'number') {
    delete out.reminder;
    delete out.moreReminders;
  } else if (!out.moreReminders?.length) delete out.moreReminders;
  if (!out.endOffset) delete out.endOffset;
  if (!out.seriesId) delete out.seriesId;
  if (!out.originalDate) delete out.originalDate;
  if (Array.isArray(out.todos) && !out.todos.length) delete out.todos;
  return out;
}

const clone = (x) => JSON.parse(JSON.stringify(x));

// ---- 予定の操作（lib/store.dart と同じ決まり） ----

/** 新しい予定 */
export function createEvent(f, ctx) {
  if (f.title == null || f.date == null) throw new InputError('title と date は必須です');
  const e = applyEventFields({ id: newId(), calendar: 'other', showAs: 'busy' }, f, {
    calendars: ctx.calendars,
    defaults: ctx.defaults,
  });
  const out = tidyEvent(e);
  return { event: out, writes: [{ put: ['events', out] }] };
}

function requireOccurrence(series, d, sunday) {
  if (!occursOn(series, d, sunday)) {
    throw new InputError(`${isoDay(d)} はこの繰り返しの予定の回ではありません`);
  }
}

/**
 * 予定を変える。繰り返しの予定は [scope] で
 * this（この回のみ）・following（この回以降）・all（すべて）を選ぶ（回は [occurrenceDate]）
 */
export function updateEvent(events, tasks, id, f, scope, occurrenceDate, ctx) {
  const orig = events.find((e) => e.id === id);
  if (!orig) throw new InputError(`予定 ${id} が見つかりません`);
  const series = clone(orig);
  const opts = { calendars: ctx.calendars };
  if (!recurrenceOf(series) || scope === 'all' || scope == null) {
    if (recurrenceOf(series) && scope == null) {
      throw new InputError('繰り返しの予定です。scope（this / following / all）を指定してください');
    }
    const out = tidyEvent(applyEventFields(series, f, opts));
    return { event: out, writes: [{ put: ['events', out] }, ...followEnd(out, tasks)] };
  }
  if (occurrenceDate == null) throw new InputError('scope が this / following のときは occurrenceDate が必要です');
  const d = parseDay(occurrenceDate, 'occurrenceDate');
  requireOccurrence(series, d, ctx.sunday);

  if (scope === 'this') {
    // changeOccurrence: 元の予定からその日を除き、その回を単発の予定として切り出す
    series.exdates = [...(series.exdates || []), dayIso(d)];
    const single = clone(orig);
    single.date = dayIso(d);
    applyEventFields(single, f, { ...opts, allowRepeat: false });
    single.id = newId();
    delete single.repeat;
    single.weekly = false;
    single.repeatUntil = null;
    delete single.exdates;
    single.seriesId = series.id;
    single.originalDate = dayIso(d);
    const s = tidyEvent(series);
    const one = tidyEvent(single);
    const writes = [{ put: ['events', s] }, { put: ['events', one] }];
    // その回に結びついたタスクを新しい予定へ付け替える
    for (const t of tasks) {
      if (t.eventId === series.id && t.eventDate && dayOf(t.eventDate) === d) {
        writes.push({ put: ['tasks', { ...t, eventId: one.id, eventDate: null }] });
      }
    }
    return { event: one, series: s, writes };
  }

  if (scope === 'following') {
    const first = dayOf(series.date);
    if (d <= first) {
      const out = tidyEvent(applyEventFields(series, f, opts));
      return { event: out, writes: [{ put: ['events', out] }] };
    }
    const oldUntil = series.repeatUntil ?? null;
    const ex = (series.exdates || []).map(dayOf);
    const later = ex.filter((x) => x >= d);
    series.repeatUntil = dayIso(d - 1);
    series.exdates = ex.filter((x) => x < d).map(dayIso);
    const next = clone(orig);
    next.date = dayIso(d);
    next.repeatUntil = oldUntil;
    delete next.exdates;
    applyEventFields(next, f, opts);
    if (!next.repeat) next.repeat = clone(orig.repeat ?? { freq: 'weekly', interval: 1 });
    next.weekly = true;
    // 曜日を変えた場合は、新しい曜日に合わせてずらした除外日だけ引き継ぐ
    const shift = dayOf(next.date) - d;
    next.exdates = later.map((x) => dayIso(x + shift));
    next.id = newId();
    next.seriesId = orig.seriesId || orig.id;
    delete next.originalDate;
    const s = tidyEvent(series);
    const n = tidyEvent(next);
    return { event: n, series: s, writes: [{ put: ['events', s] }, { put: ['events', n] }] };
  }
  throw new InputError('scope は this / following / all のどれかです');
}

/** 期限を予定の終了時刻に合わせているタスクを追従させる（単発の時刻つき予定のみ） */
function followEnd(e, tasks) {
  if (e.weekly || e.startMin == null) return [];
  const endDay = dayOf(e.date) + (e.endOffset || 0);
  const endMin = e.endMin ?? e.startMin;
  const out = [];
  for (const t of tasks) {
    if (t.eventId !== e.id || !t.followEnd) continue;
    if (t.due && dayOf(t.due) === endDay && t.dueMin === endMin) continue;
    out.push({ put: ['tasks', { ...t, due: dayIso(endDay), dueMin: endMin }] });
  }
  return out;
}

/** 予定を消すときの書き込み（まだ終わっていない関連タスクもいっしょに消す） */
function removeEventWrites(id, tasks) {
  return [
    { remove: ['events', id] },
    ...tasks.filter((t) => t.eventId === id && !t.done).map((t) => ({ remove: ['tasks', t.id] })),
  ];
}

/** 予定を消す。繰り返しの予定は [scope]（this / following / all）を選ぶ */
export function deleteEvent(events, tasks, id, scope, occurrenceDate, ctx) {
  const orig = events.find((e) => e.id === id);
  if (!orig) throw new InputError(`予定 ${id} が見つかりません`);
  const exceptions = (pred) =>
    events.filter((e) => e.seriesId === orig.id && e.originalDate && pred(dayOf(e.originalDate)));
  if (!recurrenceOf(orig)) return { writes: removeEventWrites(id, tasks), removed: [id] };
  if (scope == null) throw new InputError('繰り返しの予定です。scope（this / following / all）を指定してください');
  if (scope === 'all') {
    const ex = exceptions(() => true);
    return {
      writes: [...ex.flatMap((e) => removeEventWrites(e.id, tasks)), ...removeEventWrites(id, tasks)],
      removed: [id, ...ex.map((e) => e.id)],
    };
  }
  if (occurrenceDate == null) throw new InputError('scope が this / following のときは occurrenceDate が必要です');
  const d = parseDay(occurrenceDate, 'occurrenceDate');
  requireOccurrence(orig, d, ctx.sunday);
  const series = clone(orig);
  const dropTasks = (match) =>
    tasks
      .filter((t) => t.eventId === series.id && !t.done && t.eventDate && match(dayOf(t.eventDate)))
      .map((t) => ({ remove: ['tasks', t.id] }));
  if (scope === 'this') {
    series.exdates = [...(series.exdates || []), dayIso(d)];
    return { writes: [{ put: ['events', tidyEvent(series)] }, ...dropTasks((x) => x === d)], removed: [] };
  }
  if (scope === 'following') {
    if (d <= dayOf(series.date)) return deleteEvent(events, tasks, id, 'all', null, ctx);
    series.repeatUntil = dayIso(d - 1);
    series.exdates = (series.exdates || []).filter((x) => dayOf(x) < d);
    const ex = exceptions((x) => x >= d);
    return {
      writes: [{ put: ['events', tidyEvent(series)] }, ...dropTasks((x) => x >= d), ...ex.flatMap((e) => removeEventWrites(e.id, tasks))],
      removed: ex.map((e) => e.id),
    };
  }
  throw new InputError('scope は this / following / all のどれかです');
}

// ---- 予定を読む ----

/** 繰り返しの説明「毎週月・水曜」など（lib/models.dart の Recurrence.label） */
export function repeatLabel(e, sunday = true) {
  const r = recurrenceOf(e);
  if (!r) return null;
  const first = dayOf(e.date);
  const order = sunday ? [7, 1, 2, 3, 4, 5, 6] : [1, 2, 3, 4, 5, 6, 7];
  const wd = (ds) => order.filter((d) => ds.includes(d)).map((d) => WEEKDAYS[d - 1]).join('・');
  if (r.freq === 'daily') {
    if (r.weekdays.length === 5 && !r.weekdays.includes(6) && !r.weekdays.includes(7)) return '平日（月〜金）';
    if (r.weekdays.length) return `毎日（${wd(r.weekdays)}）`;
    return r.interval === 1 ? '毎日' : `${r.interval}日ごと`;
  }
  if (r.freq === 'weekly') {
    const days = r.weekdays.length ? r.weekdays : [weekday(first)];
    const head = r.interval === 1 ? '毎週' : r.interval === 2 ? '隔週' : `${r.interval}週ごと`;
    return `${head}${wd(days)}曜`;
  }
  const head = r.interval === 1 ? '毎月' : `${r.interval}か月ごと`;
  const day = Number(isoDay(first).slice(8));
  if (r.monthlyBy === 'date') return `${head}${day}日`;
  const nth = Math.floor((day - 1) / 7) + 1;
  const w = WEEKDAYS[weekday(first) - 1];
  return nth >= 5 ? `${head}最終${w}曜` : `${head}第${nth}${w}曜`;
}

/** Claude に見せる予定の形 */
export function eventView(e, calendars, sunday, occurrence = null) {
  const v = {
    id: e.id,
    title: e.title,
    calendar: calendarName(calendars, e.calendar),
    date: isoDay(occurrence ?? dayOf(e.date)),
    weekday: WEEKDAYS[weekday(occurrence ?? dayOf(e.date)) - 1],
    time: timeLabel(e),
  };
  if (e.startMin != null) v.start = fmtMin(e.startMin);
  if (e.endMin != null && e.startMin != null) v.end = fmtMin(e.endMin);
  if (e.endOffset) v.endDate = isoDay((occurrence ?? dayOf(e.date)) + e.endOffset);
  if (e.place) v.place = e.place;
  if (e.url) v.url = e.url;
  if (e.note) v.note = e.note.length > 400 ? e.note.slice(0, 400) + '…' : e.note;
  if (e.showAs && e.showAs !== 'busy') v.showAs = e.showAs;
  const rl = repeatLabel(e, sunday);
  if (rl) {
    v.repeat = rl;
    v.repeating = true;
    v.firstDate = isoDay(dayOf(e.date));
    if (e.repeatUntil) v.repeatUntil = isoDay(dayOf(e.repeatUntil));
  }
  if (e.seriesId && e.originalDate) {
    v.changedFromSeries = e.seriesId;
    v.originalDate = isoDay(dayOf(e.originalDate));
  }
  const rs = remindersOfItem(e);
  if (rs.length) v.reminders = rs;
  return v;
}

/** [from]〜[to]（日数、両端を含む）にかかる予定の回を、日付・時刻順に */
export function occurrencesBetween(events, from, to, sunday = true) {
  const out = [];
  for (const e of events) {
    if (!e || !e.id || !e.date) continue;
    const off = Math.max(0, Number(e.endOffset) || 0);
    for (let d = from - off; d <= to; d++) {
      if (occursOn(e, d, sunday)) out.push({ e, day: d });
    }
  }
  out.sort((a, b) => a.day - b.day || (a.e.startMin ?? -1) - (b.e.startMin ?? -1) || String(a.e.title).localeCompare(String(b.e.title)));
  return out;
}

// ---- タスク（締め切り・ToDo） ----

export function applyTaskFields(t, f, { defaults = null } = {}) {
  if (f.title !== undefined) {
    const s = String(f.title).trim();
    if (!s) throw new InputError('タイトルが空です');
    t.title = s;
  }
  for (const k of ['note', 'url']) if (f[k] !== undefined) t[k] = String(f[k] ?? '');
  if (f.important !== undefined) t.important = !!f.important;
  if (f.done !== undefined) t.done = !!f.done;
  if (f.due !== undefined || f.dueTime !== undefined) {
    if (f.due === null) {
      t.due = null;
      t.dueMin = null;
    } else {
      const day = f.due !== undefined ? parseDay(f.due, '期限') : t.due ? dayOf(t.due) : null;
      if (day == null) throw new InputError('期限の時刻を入れるときは期限の日付も入れてください');
      const min = f.dueTime === undefined ? (f.due !== undefined ? null : t.dueMin ?? null) : f.dueTime === null ? null : parseTime(f.dueTime, '期限の時刻');
      const [d2, m2] = normalizeDeadline(day, min);
      t.due = dayIso(d2);
      t.dueMin = m2;
    }
  }
  if (f.reminders !== undefined) setReminders(t, f.reminders ?? []);
  else if (defaults && t.due && t.dueMin == null && typeof defaults.deadline === 'number') {
    // 締め切りの既定の通知は、時刻なしの締め切りにだけ付ける（アプリと同じ）
    setReminders(t, [defaults.deadline]);
  }
  return t;
}

/** アプリの TaskItem.toJson と同じ項目をそろえる */
export function tidyTask(t) {
  const out = {
    id: t.id,
    title: t.title,
    due: t.due ?? null,
    dueMin: t.due ? (t.dueMin ?? null) : null,
    done: !!t.done,
    important: !!t.important,
    note: t.note ?? '',
    url: t.url ?? '',
  };
  for (const [k, v] of Object.entries(t)) if (!(k in out)) out[k] = v;
  if (!out.eventId) {
    delete out.eventId;
    delete out.eventDate;
  }
  if (!out.eventDate) delete out.eventDate;
  if (!out.followEnd) delete out.followEnd;
  if (typeof out.reminder !== 'number') {
    delete out.reminder;
    delete out.moreReminders;
  } else if (!out.moreReminders?.length) delete out.moreReminders;
  return out;
}

export function createTask(f, ctx) {
  if (f.title == null) throw new InputError('title は必須です');
  const t = { id: newId(), done: false, important: false, note: '', url: '' };
  applyTaskFields(t, f, { defaults: ctx.defaults });
  if (f.eventId) {
    const e = ctx.events?.find((x) => x.id === f.eventId);
    if (!e) throw new InputError(`予定 ${f.eventId} が見つかりません`);
    t.eventId = e.id;
    if (f.eventDate) {
      const d = parseDay(f.eventDate, 'eventDate');
      requireOccurrence(e, d, ctx.sunday);
      if (recurrenceOf(e)) t.eventDate = dayIso(d);
    }
  }
  const out = tidyTask(t);
  return { task: out, writes: [{ put: ['tasks', out] }] };
}

export function updateTask(tasks, id, f) {
  const orig = tasks.find((t) => t.id === id);
  if (!orig) throw new InputError(`タスク ${id} が見つかりません`);
  const t = applyTaskFields(clone(orig), f);
  // 期限を自分で変えたら、予定の終了時刻への追従はやめる
  if ((f.due !== undefined || f.dueTime !== undefined) && t.followEnd) t.followEnd = false;
  const out = tidyTask(t);
  return { task: out, writes: [{ put: ['tasks', out] }] };
}

export function deleteTask(tasks, id) {
  if (!tasks.find((t) => t.id === id)) throw new InputError(`タスク ${id} が見つかりません`);
  return { writes: [{ remove: ['tasks', id] }] };
}

/** 期限の早い順（期限なしは最後） */
export function compareTasks(a, b) {
  if (!a.due && !b.due) return String(a.title).localeCompare(String(b.title));
  if (!a.due) return 1;
  if (!b.due) return -1;
  return dayOf(a.due) - dayOf(b.due) || (a.dueMin ?? 1440) - (b.dueMin ?? 1440);
}

export function taskView(t, events = []) {
  const v = { id: t.id, title: t.title, done: !!t.done };
  if (t.due) {
    const d = dayOf(t.due);
    v.due = isoDay(d);
    v.dueLabel = `${fmtDate(d)}${t.dueMin != null ? ' ' + fmtMin(t.dueMin) : ''}`;
    if (t.dueMin != null) v.dueTime = fmtMin(t.dueMin);
  }
  if (t.important) v.important = true;
  if (t.note) v.note = t.note.length > 400 ? t.note.slice(0, 400) + '…' : t.note;
  if (t.url) v.url = t.url;
  if (t.eventId) {
    const e = events.find((x) => x.id === t.eventId);
    v.event = e ? e.title : t.eventId;
    v.eventId = t.eventId;
    if (t.eventDate) v.eventDate = isoDay(dayOf(t.eventDate));
  }
  const rs = remindersOfItem(t);
  if (rs.length) v.reminders = rs;
  return v;
}
