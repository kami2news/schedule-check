// Claude に見せる道具（MCP のツール）。どれも本人のデータ（users/{uid}/...）だけを扱う。
import { z } from 'zod';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { dayOf, fmtMin, isoDay, localDay, safeZone } from './schedule.js';
import {
  InputError,
  compareTasks,
  createEvent,
  createTask,
  deleteEvent,
  deleteTask,
  eventView,
  occurrencesBetween,
  parseDay,
  taskView,
  updateEvent,
  updateTask,
} from './logic.js';

const MAX_DAYS = 366;

/** 設定（settings/main）から、計算に使う値を取り出す */
export function contextOf(settings, calendars) {
  const s = settings || {};
  const remind = s.remind && typeof s.remind === 'object' ? s.remind : {};
  return {
    calendars: calendars || [],
    sunday: s.weekStartsSunday !== false,
    tz: safeZone(s.tz),
    defaults: {
      timed: typeof remind.timed === 'number' ? remind.timed : null,
      allDay: typeof remind.allDay === 'number' ? remind.allDay : null,
      deadline: typeof remind.deadline === 'number' ? remind.deadline : null,
    },
    periods: Array.isArray(s.periods) ? s.periods : [],
  };
}

const ok = (data) => ({ content: [{ type: 'text', text: JSON.stringify(data, null, 1) }], structuredContent: data });
const fail = (message) => ({ content: [{ type: 'text', text: message }], isError: true });

// ---- 入力の形 ----

const dateStr = z.string().describe('日付 YYYY-MM-DD（例: 2026-12-24）');
const timeStr = z.string().describe('時刻 H:MM（24時間制。例: 9:00、18:30）');
const repeatSchema = z
  .object({
    freq: z.enum(['daily', 'weekly', 'monthly']).default('weekly').describe('daily=毎日、weekly=毎週、monthly=毎月'),
    interval: z.number().int().min(1).max(52).optional().describe('何日／週／か月ごとか（隔週なら 2）。省略時 1'),
    weekdays: z
      .array(z.union([z.number().int().min(1).max(7), z.string()]))
      .optional()
      .describe('曜日（1=月〜7=日、または「月」「火」…）。毎週で省略すると初回と同じ曜日'),
    monthlyBy: z.enum(['date', 'weekday']).optional().describe('毎月のとき: date=同じ日付、weekday=第n○曜日'),
  })
  .describe('繰り返し');
const remindersSchema = z
  .array(z.number().int())
  .describe(
    '通知（開始の何分前か。複数可）。終日の予定・時刻なしの締め切りは当日 0:00 から数える（例: 360 = 前日 18:00、-540 = 当日 9:00）。[] で通知なし。省略するとアプリの既定の通知が付く',
  );

const eventFields = {
  title: z.string().describe('タイトル'),
  date: dateStr.describe('日付（繰り返しなら初回）YYYY-MM-DD'),
  start: timeStr.nullable().describe('開始時刻 H:MM。省略または null で終日'),
  end: timeStr.nullable().describe('終了時刻 H:MM。開始以前の時刻なら翌日に終わる（夜勤など）'),
  endDate: dateStr.nullable().describe('何日も続く予定の終了日 YYYY-MM-DD（終日の連休・合宿など）'),
  allDay: z.boolean().describe('true で終日にする'),
  calendar: z.string().describe('カレンダーの名前か id（list_calendars で分かる。省略時「予定」）'),
  place: z.string().describe('場所'),
  note: z.string().describe('メモ'),
  url: z.string().describe('Zoom / Teams などのリンク'),
  showAs: z.enum(['free', 'tentative', 'busy', 'workingElsewhere', 'away']).describe('表示方法（既定 busy）'),
  repeat: repeatSchema.nullable().describe('繰り返し。null で繰り返しをやめる'),
  repeatUntil: dateStr.nullable().describe('繰り返しの最終日 YYYY-MM-DD'),
  reminders: remindersSchema,
};
const partial = (shape) => Object.fromEntries(Object.entries(shape).map(([k, v]) => [k, v.optional()]));

const scopeSchema = z
  .enum(['this', 'following', 'all'])
  .optional()
  .describe('繰り返しの予定のとき必須: this=この回のみ、following=この回以降、all=すべての回');
const occurrenceSchema = dateStr.optional().describe('scope が this / following のときの、対象の回の日付 YYYY-MM-DD');

/**
 * 1 回のリクエスト用の MCP サーバーを作る。[data] は本人の UserData
 */
export function buildServer(data) {
  const server = new McpServer(
    { name: 'schedule-check', title: 'スケジュール確認', version: '1.0.0' },
    {
      instructions:
        '彩月さんの「スケジュール確認」アプリの予定（カレンダー）とタスク（締め切り・ToDo）を読み書きする。' +
        '日付は YYYY-MM-DD、時刻は H:MM（24時間制、アプリのタイムゾーン）。' +
        '繰り返しの予定を変える・消すときは scope（this=この回のみ / following=この回以降 / all=すべて）と occurrenceDate を指定する。' +
        '締め切りは 0:00 なら前日の終日、23:59 ならその日の終日として保存される。',
    },
  );

  const load = async (what) => {
    const [settings, calendars, events, tasks] = await Promise.all([
      data.get('settings', 'main'),
      data.list('calendars'),
      what.events ? data.list('events') : [],
      what.tasks ? data.list('tasks') : [],
    ]);
    calendars.sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
    return { ctx: contextOf(settings, calendars), events, tasks };
  };

  const run = (fn) => async (args) => {
    try {
      return ok(await fn(args || {}));
    } catch (e) {
      if (e instanceof InputError) return fail(e.message);
      console.error('ツールのエラー:', e.message);
      return fail(`保存先とのやりとりに失敗しました（${e.message}）。少し待ってもう一度試してください。`);
    }
  };

  const today = (ctx) => localDay(Date.now(), ctx.tz);

  // ---- 読む ----

  server.registerTool(
    'list_calendars',
    {
      title: 'カレンダーと設定を見る',
      description:
        'カレンダー（予定・シフト・授業など）の一覧と、今日の日付・タイムゾーン・授業の時限・既定の通知を返す。最初に呼ぶと便利。',
      inputSchema: {},
      annotations: { readOnlyHint: true },
    },
    run(async () => {
      const { ctx } = await load({});
      return {
        today: isoDay(today(ctx)),
        timeZone: ctx.tz,
        weekStartsOn: ctx.sunday ? '日曜' : '月曜',
        calendars: ctx.calendars.map((c) => ({ id: c.id, name: c.name })),
        periods: ctx.periods.map(([a, b], i) => ({ period: `${i + 1}限`, start: fmtMin(a % 1440), end: fmtMin(b % 1440) })),
        defaultReminders: ctx.defaults,
      };
    }),
  );

  server.registerTool(
    'list_events',
    {
      title: '予定を見る',
      description:
        '期間（from〜to、両端を含む）の予定を、繰り返しの予定は回ごとに展開して日付・時刻順に返す。query でタイトル・場所・メモを絞り込める。省略時は今日から 7 日間。',
      inputSchema: {
        from: dateStr.optional().describe('開始日 YYYY-MM-DD（省略時 今日）'),
        to: dateStr.optional().describe('終了日 YYYY-MM-DD（省略時 from の 6 日後。最長 366 日）'),
        query: z.string().optional().describe('タイトル・場所・メモに含まれる語'),
        calendar: z.string().optional().describe('このカレンダー（名前か id）の予定だけ'),
      },
      annotations: { readOnlyHint: true },
    },
    run(async ({ from, to, query, calendar }) => {
      const { ctx, events } = await load({ events: true });
      const f = from ? parseDay(from, 'from') : today(ctx);
      const t = to ? parseDay(to, 'to') : f + 6;
      if (t < f) throw new InputError('to が from より前です');
      if (t - f + 1 > MAX_DAYS) throw new InputError(`一度に見られるのは ${MAX_DAYS} 日までです`);
      let list = events;
      if (calendar) {
        const id = ctx.calendars.find((c) => c.id === calendar || c.name === calendar)?.id ?? calendar;
        list = list.filter((e) => (e.calendar ?? 'other') === id);
      }
      if (query) {
        const q = query.toLowerCase();
        list = list.filter((e) => [e.title, e.place, e.note].some((s) => String(s || '').toLowerCase().includes(q)));
      }
      const occ = occurrencesBetween(list, f, t, ctx.sunday);
      return {
        from: isoDay(f),
        to: isoDay(t),
        count: occ.length,
        events: occ.slice(0, 500).map(({ e, day }) => eventView(e, ctx.calendars, ctx.sunday, day)),
        ...(occ.length > 500 ? { truncated: true } : {}),
      };
    }),
  );

  server.registerTool(
    'get_event',
    {
      title: '予定の詳細を見る',
      description: '予定 1 件の詳細（メモ全文・繰り返しの決まり・休みの回・関連タスク）を返す。',
      inputSchema: { id: z.string().describe('予定の id（list_events で分かる）') },
      annotations: { readOnlyHint: true },
    },
    run(async ({ id }) => {
      const { ctx, events, tasks } = await load({ events: true, tasks: true });
      const e = events.find((x) => x.id === id);
      if (!e) throw new InputError(`予定 ${id} が見つかりません`);
      const v = eventView(e, ctx.calendars, ctx.sunday);
      v.note = e.note || undefined;
      if (e.exdates?.length) v.skippedDates = e.exdates.map((x) => isoDay(dayOf(x)));
      const changed = events.filter((x) => x.seriesId === e.id && x.originalDate);
      if (changed.length) v.changedOccurrences = changed.map((x) => ({ id: x.id, originalDate: isoDay(dayOf(x.originalDate)), date: isoDay(dayOf(x.date)), time: eventView(x, ctx.calendars, ctx.sunday).time }));
      const rel = tasks.filter((t) => t.eventId === e.id).sort(compareTasks);
      if (rel.length) v.tasks = rel.map((t) => taskView(t, events));
      return v;
    }),
  );

  server.registerTool(
    'list_tasks',
    {
      title: 'タスク（締め切り・ToDo）を見る',
      description: 'タスクを期限の早い順に返す。省略時はまだ済んでいないものだけ。期間で絞ると、その期間に期限があるものだけ。',
      inputSchema: {
        includeDone: z.boolean().optional().describe('済んだものも含める'),
        from: dateStr.optional().describe('期限がこの日以降'),
        to: dateStr.optional().describe('期限がこの日以前'),
        query: z.string().optional().describe('タイトル・メモに含まれる語'),
      },
      annotations: { readOnlyHint: true },
    },
    run(async ({ includeDone, from, to, query }) => {
      const { events, tasks } = await load({ events: true, tasks: true });
      const f = from ? parseDay(from, 'from') : null;
      const t = to ? parseDay(to, 'to') : null;
      const q = query?.toLowerCase();
      const list = tasks
        .filter((x) => includeDone || !x.done)
        .filter((x) => (f == null && t == null) || (x.due && (f == null || dayOf(x.due) >= f) && (t == null || dayOf(x.due) <= t)))
        .filter((x) => !q || [x.title, x.note].some((s) => String(s || '').toLowerCase().includes(q)))
        .sort(compareTasks);
      return { count: list.length, tasks: list.slice(0, 500).map((x) => taskView(x, events)) };
    }),
  );

  // ---- 書く ----

  const commitAnd = async (writes) => {
    await data.commit(writes);
    return writes.length;
  };

  server.registerTool(
    'create_event',
    {
      title: '予定を作る',
      description: '予定を 1 件作る。時刻を省けば終日。繰り返し（授業・シフトなど）も作れる。',
      inputSchema: { ...partial(eventFields), title: eventFields.title, date: eventFields.date },
      annotations: { readOnlyHint: false, destructiveHint: false },
    },
    run(async (args) => {
      const { ctx } = await load({});
      const { event, writes } = createEvent(args, ctx);
      await commitAnd(writes);
      return { created: eventView(event, ctx.calendars, ctx.sunday) };
    }),
  );

  server.registerTool(
    'update_event',
    {
      title: '予定を変える',
      description:
        '予定を変える（指定した項目だけ）。繰り返しの予定は scope が必須: this=その回だけ変える（その回は単発の予定として切り出される）、following=その回以降を変える、all=すべての回。',
      inputSchema: {
        id: z.string().describe('予定の id'),
        scope: scopeSchema,
        occurrenceDate: occurrenceSchema,
        ...partial(eventFields),
      },
      annotations: { readOnlyHint: false, destructiveHint: false },
    },
    run(async ({ id, scope, occurrenceDate, ...f }) => {
      const { ctx, events, tasks } = await load({ events: true, tasks: true });
      const r = updateEvent(events, tasks, id, f, scope, occurrenceDate, ctx);
      await commitAnd(r.writes);
      const out = { updated: eventView(r.event, ctx.calendars, ctx.sunday) };
      if (r.series) out.series = eventView(r.series, ctx.calendars, ctx.sunday);
      return out;
    }),
  );

  server.registerTool(
    'delete_event',
    {
      title: '予定を消す',
      description:
        '予定を消す（まだ済んでいない関連タスクもいっしょに消える）。繰り返しの予定は scope が必須: this=その回だけ（休講など）、following=その回以降、all=すべて。',
      inputSchema: { id: z.string().describe('予定の id'), scope: scopeSchema, occurrenceDate: occurrenceSchema },
      annotations: { readOnlyHint: false, destructiveHint: true },
    },
    run(async ({ id, scope, occurrenceDate }) => {
      const { ctx, events, tasks } = await load({ events: true, tasks: true });
      const e = events.find((x) => x.id === id);
      const r = deleteEvent(events, tasks, id, scope, occurrenceDate, ctx);
      await commitAnd(r.writes);
      return { deleted: { id, title: e?.title, scope: scope ?? 'single', occurrenceDate }, changes: r.writes.length };
    }),
  );

  const taskFields = {
    title: z.string().describe('タイトル'),
    due: dateStr.nullable().describe('期限の日付 YYYY-MM-DD。null で期限なし'),
    dueTime: timeStr.nullable().describe('期限の時刻 H:MM（0:00 締め切りは前日の終日、23:59 はその日の終日になる）'),
    important: z.boolean().describe('重要（星）'),
    note: z.string().describe('メモ'),
    url: z.string().describe('提出先などのリンク'),
    reminders: remindersSchema,
  };

  server.registerTool(
    'create_task',
    {
      title: 'タスク（締め切り）を作る',
      description: 'タスク（締め切り・ToDo）を作る。予定に結びつけるなら eventId（繰り返しの予定なら eventDate も）。',
      inputSchema: {
        ...partial(taskFields),
        title: taskFields.title,
        eventId: z.string().optional().describe('関連する予定の id'),
        eventDate: dateStr.optional().describe('関連する予定が繰り返しのとき、どの回か'),
      },
      annotations: { readOnlyHint: false, destructiveHint: false },
    },
    run(async (args) => {
      const { ctx, events } = await load({ events: !!args.eventId });
      const { task, writes } = createTask(args, { ...ctx, events });
      await commitAnd(writes);
      return { created: taskView(task, events) };
    }),
  );

  server.registerTool(
    'update_task',
    {
      title: 'タスクを変える・済みにする',
      description: 'タスクを変える（指定した項目だけ）。done: true で済みにする。',
      inputSchema: { id: z.string().describe('タスクの id'), done: z.boolean().optional().describe('済みにするか'), ...partial(taskFields) },
      annotations: { readOnlyHint: false, destructiveHint: false },
    },
    run(async ({ id, ...f }) => {
      const { events, tasks } = await load({ events: true, tasks: true });
      const { task, writes } = updateTask(tasks, id, f);
      await commitAnd(writes);
      return { updated: taskView(task, events) };
    }),
  );

  server.registerTool(
    'delete_task',
    {
      title: 'タスクを消す',
      description: 'タスクを 1 件消す。',
      inputSchema: { id: z.string().describe('タスクの id') },
      annotations: { readOnlyHint: false, destructiveHint: true },
    },
    run(async ({ id }) => {
      const { tasks } = await load({ tasks: true });
      const t = tasks.find((x) => x.id === id);
      const { writes } = deleteTask(tasks, id);
      await commitAnd(writes);
      return { deleted: { id, title: t?.title } };
    }),
  );

  return server;
}
